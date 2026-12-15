import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'kitchen_timers.dart';

typedef TimerAudioSelection = ({String soundName, bool custom, double volume});

/// Android owns these preferences and applies the alarm-relative gain. This
/// client only sends requests on the channel whose event handler KitchenTimers owns.
class TimerAudioSettings extends ChangeNotifier {
  static const chimeName = 'cookdex chime';
  static const _channel = MethodChannel(KitchenTimers.channelName);

  TimerAudioSelection? _selection;
  TimerAudioSelection? get selection => _selection;
  bool _busy = false;
  bool get busy => _busy;
  bool _loadFailed = false;
  bool get loadFailed => _loadFailed;
  bool _mayBePreviewing = false;
  bool _disposed = false;

  Future<void> load() => _request('audioSettings');
  Future<void> chooseFromPhone() => _request('pickTimerSound');
  Future<void> useChime() => _request('resetTimerSound');

  /// Zero on the control is the native quiet endpoint. Full is one.
  Future<void> setVolume(double volume) =>
      _request('setTimerVolume', arguments: {'volume': volume});

  Future<void> _request(String method, {Map<String, double>? arguments}) async {
    if (_busy || _disposed) return;
    _busy = true;
    _loadFailed = false;
    if (method == 'setTimerVolume') _mayBePreviewing = true;
    notifyListeners();
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        method,
        arguments,
      );
      if (result == null && method == 'pickTimerSound') return;
      final name = result?['soundName'];
      final custom = result?['custom'];
      final volume = result?['volume'];
      if (name is! String ||
          name.isEmpty ||
          custom is! bool ||
          volume is! num ||
          !volume.isFinite ||
          volume < 0 ||
          volume > 1) {
        throw const FormatException('Invalid timer audio settings');
      }
      _selection = (soundName: name, custom: custom, volume: volume.toDouble());
    } catch (_) {
      if (method != 'audioSettings') rethrow;
      _selection = null;
      _loadFailed = true;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> stopPreview() async {
    if (!_mayBePreviewing) return;
    _mayBePreviewing = false;
    try {
      await _channel.invokeMethod<void>('stopTimerPreview');
    } on PlatformException {
      // Android also bounds previews and releases its player on host teardown.
    } on MissingPluginException {
      // The engine may already be detached.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(stopPreview());
    super.dispose();
  }
}
