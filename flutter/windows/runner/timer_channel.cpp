#include "timer_channel.h"

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>
#include <mmsystem.h>

#include <algorithm>
#include <chrono>
#include <optional>
#include <string>

#include "resource.h"

namespace {
using Value = flutter::EncodableValue;
constexpr UINT_PTR kRingTimer = 19002;
constexpr int64_t kMaximumRingMs = 120000;

std::optional<int64_t> RingDeadline(const Value* arguments) {
  if (!arguments) return std::nullopt;
  const auto* map = std::get_if<flutter::EncodableMap>(arguments);
  if (!map) return std::nullopt;
  const auto found = map->find(Value("untilMs"));
  if (found == map->end()) return std::nullopt;
  if (const auto* value = std::get_if<int64_t>(&found->second)) return *value;
  if (const auto* value = std::get_if<int32_t>(&found->second)) return *value;
  return std::nullopt;
}

int64_t NowMilliseconds() {
  return std::chrono::duration_cast<std::chrono::milliseconds>(
             std::chrono::system_clock::now().time_since_epoch())
      .count();
}
}  // namespace

struct TimerChannel::CloseState {
  explicit CloseState(HWND owner) : window(owner) {}
  HWND window;
  bool pending = false;
  bool permitted = false;
  bool heard_from_dart = false;
};

TimerChannel::TimerChannel(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window), close_state_(std::make_shared<CloseState>(window)) {
  channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      messenger, "com.sylph.cookdex.dev/timers",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() != "ring") {
      result->NotImplemented();
      return;
    }
    close_state_->heard_from_dart = true;
    const auto until = RingDeadline(call.arguments());
    if (!until) {
      result->Error("timer_arguments", "Expected an integer untilMs.");
    } else if (!Ring(*until)) {
      result->Error("timer_audio", "The timer sound could not be started.");
    } else {
      result->Success();
    }
  });
}

TimerChannel::~TimerChannel() {
  // Reply callbacks can outlive this host while the engine is shutting down.
  close_state_->window = nullptr;
  close_state_->pending = false;
  channel_->SetMethodCallHandler(nullptr);
  StopRinging();
}

bool TimerChannel::Ring(int64_t until_ms) {
  const int64_t now = NowMilliseconds();
  if (until_ms <= 0 || until_ms <= now) {
    StopRinging();
    return true;
  }
  const auto remaining = static_cast<UINT>(
      std::min<int64_t>(until_ms - now, kMaximumRingMs));
  const ULONGLONG tick = GetTickCount64();
  ULONGLONG deadline = tick + remaining;
  if (ringing_ && until_ms == ring_until_ms_) {
    // Repeated state updates or a wall-clock rollback cannot renew this alarm.
    deadline = std::min(deadline, stop_tick_);
  }
  if (deadline <= tick) {
    StopRinging();
    return true;
  }
  if (!SetTimer(window_, kRingTimer, static_cast<UINT>(deadline - tick),
                nullptr)) {
    StopRinging();
    return false;
  }
  stop_tick_ = deadline;
  ring_until_ms_ = until_ms;
  if (!ringing_) {
    if (!PlaySoundW(MAKEINTRESOURCEW(IDR_TIMER_CHIME), GetModuleHandleW(nullptr),
                    SND_RESOURCE | SND_ASYNC | SND_LOOP | SND_NODEFAULT)) {
      StopRinging();
      return false;
    }
    ringing_ = true;
    FLASHWINFO flash = {};
    flash.cbSize = sizeof(flash);
    flash.hwnd = window_;
    flash.dwFlags = FLASHW_TRAY | FLASHW_TIMERNOFG;
    FlashWindowEx(&flash);
  }
  return true;
}

void TimerChannel::StopRinging() {
  KillTimer(window_, kRingTimer);
  PlaySoundW(nullptr, nullptr, 0);
  FLASHWINFO flash = {};
  flash.cbSize = sizeof(flash);
  flash.hwnd = window_;
  flash.dwFlags = FLASHW_STOP;
  FlashWindowEx(&flash);
  ringing_ = false;
  ring_until_ms_ = 0;
  stop_tick_ = 0;
}

void TimerChannel::PermitClose(const std::shared_ptr<CloseState>& state) {
  state->pending = false;
  if (!state->window) return;
  state->permitted = true;
  // A posted close lets the method reply finish before runner destruction.
  if (!PostMessageW(state->window, WM_CLOSE, 0, 0)) {
    state->permitted = false;
  }
}

void TimerChannel::RequestClose() {
  if (close_state_->pending) return;
  close_state_->pending = true;
  const std::weak_ptr<CloseState> weak_state = close_state_;
  try {
    channel_->InvokeMethod(
        "closeRequested", nullptr,
        std::make_unique<flutter::MethodResultFunctions<Value>>(
            [weak_state](const Value* reply) {
              const auto state = weak_state.lock();
              if (!state || !state->window) return;
              state->pending = false;
              state->heard_from_dart = true;
              const auto* permitted = reply ? std::get_if<bool>(reply) : nullptr;
              if (permitted && *permitted) PermitClose(state);
            },
            [weak_state](const std::string&, const std::string&, const Value*) {
              const auto state = weak_state.lock();
              if (!state || !state->window) return;
              state->pending = false;
              state->heard_from_dart = true;
            },
            [weak_state]() {
              const auto state = weak_state.lock();
              if (!state || !state->window) return;
              state->pending = false;
              // No Dart handler during startup must not trap the window open.
              if (!state->heard_from_dart) PermitClose(state);
            }));
  } catch (...) {
    // Keep the window open on an invocation failure, but allow another try.
    close_state_->pending = false;
  }
}

bool TimerChannel::HandleMessage(UINT message, WPARAM wparam,
                                 LPARAM /*lparam*/, LRESULT* result) {
  if (message == WM_TIMER && wparam == kRingTimer) {
    if (ringing_) {
      const ULONGLONG now = GetTickCount64();
      if (now >= stop_tick_) {
        StopRinging();
      } else if (!SetTimer(window_, kRingTimer,
                           static_cast<UINT>(stop_tick_ - now), nullptr)) {
        StopRinging();
      }
    }
    if (result) *result = 0;
    return true;
  }
  if (message != WM_CLOSE) return false;
  if (close_state_->permitted) {
    close_state_->permitted = false;
    StopRinging();
    return false;
  }
  RequestClose();
  if (result) *result = 0;
  return true;
}
