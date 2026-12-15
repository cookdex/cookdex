#pragma once
#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <atomic>
#include <functional>
#include <map>
#include <memory>
#include <string>
#include <thread>
#include <vector>

class SousChefChannel {
 public:
  SousChefChannel(flutter::BinaryMessenger* messenger, HWND window);
  ~SousChefChannel();
  static constexpr UINT kReply = WM_APP + 94;
  static void Reply(LPARAM value);
 private:
  struct Operation {
    std::atomic<bool> cancelled{false};
    std::thread worker;
  };
  using V = flutter::EncodableValue;
  using M = flutter::EncodableMap;
  void Emit(const std::string& id, const std::shared_ptr<Operation>& operation,
            M event, bool terminal = false);
  void Run(const std::string& id, const std::shared_ptr<Operation>& operation,
           const std::vector<uint8_t>& body);
  std::unique_ptr<flutter::MethodChannel<V>> channel_;
  std::map<std::string, std::shared_ptr<Operation>> operations_;
  std::atomic<bool> closed_{false};
  HWND window_;
};
