#include "sous_chef_channel.h"
#include "smart_channel.h"
#include "http_request.h"
#include <flutter/standard_method_codec.h>
#include <winhttp.h>
#include <algorithm>
#include <stdexcept>

namespace {
using V = flutter::EncodableValue;
using M = flutter::EncodableMap;
const V* Field(const M* values, const char* name) {
  if (!values) return nullptr;
  const auto found = values->find(V(name));
  return found == values->end() ? nullptr : &found->second;
}
struct Secret {
  std::string key;
  std::wstring headers;
  ~Secret() {
    SecureZeroMemory(key.data(), key.size());
    SecureZeroMemory(headers.data(), headers.size() * sizeof(wchar_t));
  }
};
}

SousChefChannel::SousChefChannel(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  channel_ = std::make_unique<flutter::MethodChannel<V>>(messenger,
      "com.sylph.cookdex.dev/sous-chef", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto* args = call.arguments() ? std::get_if<M>(call.arguments()) : nullptr;
    const auto* id_value = Field(args, "id");
    const auto* id = id_value ? std::get_if<std::string>(id_value) : nullptr;
    if (!id || id->empty() || id->size() > 128) {
      result->Error("other", "Invalid request."); return;
    }
    if (call.method_name() == "cancel") {
      const auto found = operations_.find(*id);
      if (found != operations_.end()) found->second->cancelled = true;
      result->Success(); return;
    }
    if (call.method_name() != "start") { result->NotImplemented(); return; }
    const auto* body_value = Field(args, "body");
    const auto* body = body_value ? std::get_if<std::vector<uint8_t>>(body_value) : nullptr;
    if (closed_ || !body || body->empty() || body->size() >= 16 * 1024 * 1024 ||
        operations_.contains(*id)) {
      result->Error("other", "Could not start request."); return;
    }
    auto operation = std::make_shared<Operation>();
    operations_.emplace(*id, operation);
    try {
      operation->worker = std::thread([this, id = *id, operation, body = *body] {
        Run(id, operation, body);
      });
      result->Success();
    } catch (...) {
      operations_.erase(*id);
      result->Error("other", "Could not start request.");
    }
  });
}

void SousChefChannel::Emit(const std::string& id,
    const std::shared_ptr<Operation>& operation, M event, bool terminal) {
  if (closed_) return;
  event.emplace(V("id"), V(id));
  auto callback = new std::function<void()>([this, id, operation,
      event = std::move(event), terminal] {
    if (!closed_ && !operation->cancelled) {
      channel_->InvokeMethod("event", std::make_unique<V>(event));
    }
    if (terminal) {
      if (operation->worker.joinable()) operation->worker.join();
      const auto found = operations_.find(id);
      if (found != operations_.end() && found->second == operation) operations_.erase(found);
    }
  });
  if (!PostMessageW(window_, kReply, 0, reinterpret_cast<LPARAM>(callback))) delete callback;
}

void SousChefChannel::Run(const std::string& id,
    const std::shared_ptr<Operation>& operation, const std::vector<uint8_t>& body) {
  std::string cause = "other";
  try {
    if (operation->cancelled || closed_) throw std::runtime_error("Cancelled");
    Secret secret;
    cause = "key";
    secret.key = ReadGeminiKeyForSousChef();
    if (secret.key.empty()) throw std::runtime_error("Missing key");
    secret.headers = L"Content-Type: application/json\r\nAccept: text/event-stream, application/json\r\nx-goog-api-key: " +
        std::wstring(secret.key.begin(), secret.key.end());
    cause = "offline";
    std::string pending;
    const auto send = [&](size_t count) {
      if (!count) return;
      Emit(id, operation, M{{V("type"), V("data")},
          {V("bytes"), V(std::vector<uint8_t>(pending.begin(), pending.begin() + count))}});
      pending.erase(0, count);
    };
    HttpRequest(L"generativelanguage.googleapis.com", INTERNET_DEFAULT_HTTPS_PORT,
        true, L"/v1beta/interactions", secret.headers, body,
        [&] { return closed_ || operation->cancelled; }, std::chrono::seconds(180),
        [&](unsigned status) {
          Emit(id, operation, M{{V("type"), V("headers")}, {V("status"), V(static_cast<int>(status))}});
        }, [&](const char* bytes, size_t count) {
          pending.append(bytes, count);
          // Fail closed on an exact credential echo without rewriting opaque
          // thought signatures. The tail also covers arbitrary chunk splits.
          if (pending.find(secret.key) != std::string::npos) {
            cause = "other"; throw std::runtime_error("Invalid response");
          }
          send(pending.size() > secret.key.size() - 1 ? pending.size() - secret.key.size() + 1 : 0);
        });
    send(pending.size());
    Emit(id, operation, M{{V("type"), V("end")}}, true);
    return;
  } catch (const std::exception& error) {
    // Only stable causes cross the channel; native messages and headers never do.
    const std::string reason = error.what();
    if (reason.find("exceeds") != std::string::npos || reason.find("invalid length") != std::string::npos)
      cause = "other";
  } catch (...) { cause = "other"; }
  Emit(id, operation, M{{V("type"), V("error")}, {V("cause"), V(cause)}}, true);
}

void SousChefChannel::Reply(LPARAM value) {
  std::unique_ptr<std::function<void()>> callback(reinterpret_cast<std::function<void()>*>(value));
  (*callback)();
}

SousChefChannel::~SousChefChannel() {
  closed_ = true;
  channel_->SetMethodCallHandler(nullptr);
  for (const auto& [id, operation] : operations_) operation->cancelled = true;
  for (const auto& [id, operation] : operations_)
    if (operation->worker.joinable()) operation->worker.join();
  operations_.clear();
  MSG message{};
  while (PeekMessageW(&message, window_, kReply, kReply, PM_REMOVE))
    delete reinterpret_cast<std::function<void()>*>(message.lParam);
}
