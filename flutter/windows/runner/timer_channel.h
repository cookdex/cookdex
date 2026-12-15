#ifndef RUNNER_TIMER_CHANNEL_H_
#define RUNNER_TIMER_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <cstdint>
#include <memory>

// Windows timers remain session-local and are scheduled by Dart. This host
// only bounds ringing and asks Dart before the owner window is closed.
class TimerChannel {
 public:
  TimerChannel(flutter::BinaryMessenger* messenger, HWND window);
  ~TimerChannel();

  TimerChannel(const TimerChannel&) = delete;
  TimerChannel& operator=(const TimerChannel&) = delete;

  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam,
                     LRESULT* result);

 private:
  struct CloseState;

  bool Ring(int64_t until_ms);
  void StopRinging();
  void RequestClose();
  static void PermitClose(const std::shared_ptr<CloseState>& state);

  HWND window_;
  bool ringing_ = false;
  int64_t ring_until_ms_ = 0;
  ULONGLONG stop_tick_ = 0;
  std::shared_ptr<CloseState> close_state_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_TIMER_CHANNEL_H_
