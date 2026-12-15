import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum KitchenTimerState { running, paused, done }

/// Device state only. Never passed to the recipe repository or its serializers.
@immutable
class KitchenTimer {
  const KitchenTimer({
    required this.id,
    required this.label,
    required this.recipeId,
    required this.recipeName,
    required this.length,
    required this.state,
    Duration? sourceDuration,
    this.deadline,
    this.doneAt,
    this.ringUntil,
    this.pausedRemaining = Duration.zero,
    this.stepIndex,
    this.timeIndex,
    this.sourceText,
    this.rangeMaximum,
    this.nativeElapsedDeadline,
    this.nativeBoot,
  }) : sourceDuration = sourceDuration ?? length;

  final String id, label, recipeId, recipeName;
  final Duration length, sourceDuration, pausedRemaining;
  final KitchenTimerState state;
  final DateTime? deadline, doneAt, ringUntil;
  final int? stepIndex, timeIndex;
  final String? sourceText;
  final Duration? rangeMaximum;
  // Preserve monotonic Android deadlines through Cancel/Undo.
  final int? nativeElapsedDeadline, nativeBoot;

  Duration remaining(DateTime now) => switch (state) {
    KitchenTimerState.paused => pausedRemaining,
    KitchenTimerState.done => Duration.zero,
    KitchenTimerState.running => Duration(
      milliseconds: math.max(
        0,
        (deadline ?? now).difference(now).inMilliseconds,
      ),
    ),
  };

  double progress(DateTime now) => length.inMilliseconds <= 0
      ? 0
      : (remaining(now).inMilliseconds / length.inMilliseconds).clamp(0, 1);
  bool isRinging(DateTime now) =>
      state == KitchenTimerState.done && (ringUntil?.isAfter(now) ?? false);
  Duration? get rangeRemainder {
    final maximum = rangeMaximum;
    return maximum != null && maximum > sourceDuration
        ? maximum - sourceDuration
        : null;
  }

  KitchenTimer change({
    KitchenTimerState? state,
    Duration? length,
    Duration? pausedRemaining,
    DateTime? deadline,
    DateTime? doneAt,
    DateTime? ringUntil,
    bool clearDeadline = false,
    bool clearDone = false,
  }) => KitchenTimer(
    id: id,
    label: label,
    recipeId: recipeId,
    recipeName: recipeName,
    length: length ?? this.length,
    sourceDuration: sourceDuration,
    state: state ?? this.state,
    pausedRemaining: pausedRemaining ?? this.pausedRemaining,
    deadline: clearDeadline ? null : deadline ?? this.deadline,
    doneAt: clearDone ? null : doneAt ?? this.doneAt,
    ringUntil: clearDone ? null : ringUntil ?? this.ringUntil,
    stepIndex: stepIndex,
    timeIndex: timeIndex,
    sourceText: sourceText,
    rangeMaximum: rangeMaximum,
    nativeElapsedDeadline: nativeElapsedDeadline,
    nativeBoot: nativeBoot,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'recipeId': recipeId,
    'recipeName': recipeName,
    'lengthMs': length.inMilliseconds,
    'sourceDurationMs': sourceDuration.inMilliseconds,
    'state': state.name,
    'pausedMs': pausedRemaining.inMilliseconds,
    'deadlineMs': deadline?.millisecondsSinceEpoch,
    'doneAtMs': doneAt?.millisecondsSinceEpoch,
    'ringUntilMs': ringUntil?.millisecondsSinceEpoch,
    'stepIndex': stepIndex,
    'timeIndex': timeIndex,
    'sourceText': sourceText,
    'rangeMaximumMs': rangeMaximum?.inMilliseconds,
    'elapsedDeadlineMs': nativeElapsedDeadline,
    'boot': nativeBoot,
  };

  static KitchenTimer? fromJson(Object? value) {
    if (value is! Map) return null;
    final id = value['id'], label = value['label'];
    final length = value['lengthMs'], source = value['sourceDurationMs'];
    final state = KitchenTimerState.values
        .where((s) => s.name == value['state'])
        .firstOrNull;
    if (id is! String ||
        id.isEmpty ||
        label is! String ||
        label.isEmpty ||
        length is! int ||
        length <= 0 ||
        length > 31536000000 ||
        source is! int ||
        source <= 0 ||
        source > 86400000 ||
        state == null ||
        value['recipeId'] is! String ||
        value['recipeName'] is! String) {
      return null;
    }
    DateTime? date(String key) => value[key] is int
        ? DateTime.fromMillisecondsSinceEpoch(value[key] as int)
        : null;
    final deadline = date('deadlineMs');
    final paused = value['pausedMs'];
    if (state == KitchenTimerState.running && deadline == null) return null;
    if (paused is! int || paused < 0 || paused > 31536000000) return null;
    final maximum = value['rangeMaximumMs'];
    if (maximum != null &&
        (maximum is! int || maximum < source || maximum > 86400000)) {
      return null;
    }
    return KitchenTimer(
      id: id,
      label: label,
      recipeId: value['recipeId'] as String,
      recipeName: value['recipeName'] as String,
      length: Duration(milliseconds: length),
      sourceDuration: Duration(milliseconds: source),
      state: state,
      deadline: deadline,
      doneAt: date('doneAtMs'),
      ringUntil: date('ringUntilMs'),
      pausedRemaining: Duration(milliseconds: paused),
      stepIndex: value['stepIndex'] is int ? value['stepIndex'] as int : null,
      timeIndex: value['timeIndex'] is int ? value['timeIndex'] as int : null,
      sourceText: value['sourceText'] is String
          ? value['sourceText'] as String
          : null,
      rangeMaximum: maximum is int ? Duration(milliseconds: maximum) : null,
      nativeElapsedDeadline: value['elapsedDeadlineMs'] is int
          ? value['elapsedDeadlineMs'] as int
          : null,
      nativeBoot: value['boot'] is int ? value['boot'] as int : null,
    );
  }
}

String formatTimerCountdown(Duration value) {
  final seconds = (math.max(0, value.inMilliseconds) / 1000).ceil();
  final hours = seconds ~/ 3600, minutes = (seconds ~/ 60) % 60;
  final tail = (seconds % 60).toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${minutes.toString().padLeft(2, '0')}:$tail'
      : '$minutes:$tail';
}

String timerDurationWords(Duration value) {
  final seconds = (value.inMilliseconds / 1000).ceil();
  if (seconds % 3600 == 0) {
    final count = seconds ~/ 3600;
    return '$count ${count == 1 ? 'hour' : 'hours'}';
  }
  if (seconds % 60 == 0) {
    final count = seconds ~/ 60;
    return '$count ${count == 1 ? 'minute' : 'minutes'}';
  }
  return '$seconds ${seconds == 1 ? 'second' : 'seconds'}';
}

String timerSubtitle(KitchenTimer timer, {String? currentRecipeId}) {
  final detail = timer.stepIndex == null
      ? timerDurationWords(timer.sourceDuration)
      : 'Step ${timer.stepIndex! + 1} · ${timer.sourceText ?? timerDurationWords(timer.sourceDuration)}';
  return timer.recipeId != currentRecipeId && timer.recipeName.isNotEmpty
      ? '${timer.recipeName} · $detail'
      : detail;
}

/// Separate preference file; excluded from all recipe and Android backup paths.
class TimerPreferences {
  TimerPreferences.memory() : _path = null;
  TimerPreferences.file(String path) : _path = path;
  final String? _path;
  Map<String, Object?>? _memory;

  Future<List<KitchenTimer>> load(String boot, {bool clear = false}) async {
    Object? contents = _memory;
    if (_path != null) {
      try {
        final file = File(_path);
        if (await file.exists() && await file.length() <= 1024 * 1024) {
          contents = jsonDecode(await file.readAsString());
        }
      } catch (_) {
        contents = null;
      }
    }
    if (clear || contents is! Map || contents['boot'] != boot) {
      await save(boot, const []);
      return [];
    }
    final items = contents['timers'];
    if (items is! List) return [];
    final ids = <String>{};
    return [
      for (final raw in items.take(10))
        if (KitchenTimer.fromJson(raw) case final KitchenTimer timer)
          if (ids.add(timer.id)) timer,
    ];
  }

  Future<void> save(String boot, List<KitchenTimer> timers) async {
    final snapshot = <String, Object?>{
      'boot': boot,
      'timers': timers.map((timer) => timer.toJson()).toList(),
    };
    if (_path != null) {
      final file = File(_path);
      await file.parent.create(recursive: true);
      final temporary = File('$_path.tmp');
      await temporary.writeAsString(jsonEncode(snapshot), flush: true);
      await temporary.rename(_path);
    }
    _memory = snapshot;
  }
}

class _TimerClock extends ValueNotifier<DateTime> {
  _TimerClock(super.value);
  VoidCallback? changed;
  bool get observed => hasListeners;
  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    changed?.call();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    changed?.call();
  }
}

/// Only structural changes notify this controller. Countdown subscribers use
/// [ticks], which sleeps when there are no visible clocks or the app is hidden.
class KitchenTimers extends ChangeNotifier {
  KitchenTimers.memory({
    DateTime Function()? clock,
    this.isWindows = false,
    this.notificationsAllowed = true,
    this.alarmsAllowed = true,
    List<KitchenTimer> initialTimers = const [],
    this.automatic = true,
  }) : _clock = clock ?? DateTime.now,
       _items = List.of(initialTimers) {
    _ticks = _TimerClock(now)..changed = _scheduleTick;
    _scheduleDeadline();
  }

  final DateTime Function() _clock;
  final bool isWindows, automatic;
  bool notificationsAllowed, alarmsAllowed;
  late final _TimerClock _ticks;
  ValueNotifier<DateTime> get ticks => _ticks;
  DateTime get now => _clock();
  List<KitchenTimer> _items;
  Timer? _ticker, _deadlineTimer;
  bool _foreground = true, _disposed = false;
  int _id = 0, _revision = -1;
  Future<void> _operations = Future.value();
  TimerPreferences? _preferences;
  String _boot = '';
  MethodChannel? _channel;
  DateTime Function() _wallClock = DateTime.now;
  String? _pendingNotification;
  ValueChanged<String>? _notificationListener;
  String? alarmError;
  Future<bool> Function()? onCloseRequested;
  set onNotificationOpen(ValueChanged<String>? value) =>
      _notificationListener = value;

  void deliverPendingNotification() {
    final id = _pendingNotification;
    if (id == null || _notificationListener == null) return;
    _pendingNotification = null;
    if (byId(id) != null) _notificationListener!(id);
  }

  static const channelName = 'com.sylph.cookdex.dev/timers';
  static const capMessage = 'You can run up to 10 timers at once.';

  static Future<KitchenTimers> restore({
    required TimerPreferences preferences,
    required String boot,
    DateTime Function()? clock,
    bool isWindows = false,
    bool automatic = true,
  }) async {
    final items = await preferences.load(boot, clear: isWindows);
    final result = KitchenTimers.memory(
      clock: clock,
      isWindows: isWindows,
      initialTimers: items,
      automatic: automatic,
    );
    result._preferences = preferences;
    result._boot = boot;
    await result.refresh();
    return result;
  }

  static Future<KitchenTimers> native({required String preferencePath}) async {
    return connect(
      windows: Platform.isWindows,
      preferences: TimerPreferences.file(preferencePath),
      channel: const MethodChannel(channelName),
    );
  }

  /// Shared platform setup, also used with an isolated channel and clocks in
  /// host regression tests. Windows deadlines use elapsed time for this session.
  static Future<KitchenTimers> connect({
    required bool windows,
    required TimerPreferences preferences,
    required MethodChannel channel,
    DateTime Function()? wallClock,
    Duration Function()? elapsedClock,
    bool automatic = true,
  }) async {
    final wallNow = wallClock ?? DateTime.now;
    final anchor = wallNow();
    final stopwatch = Stopwatch()..start();
    final elapsedNow = elapsedClock ?? () => stopwatch.elapsed;
    final origin = elapsedNow();
    final result = windows
        ? await restore(
            preferences: preferences,
            boot: 'windows-session',
            isWindows: true,
            automatic: automatic,
            clock: () => anchor.add(elapsedNow() - origin),
          )
        : KitchenTimers.memory(clock: wallNow, automatic: automatic);
    result._wallClock = wallNow;
    result._channel = channel;
    result._channel!.setMethodCallHandler((call) async {
      if (call.method == 'changed') {
        result._acceptNative(call.arguments);
      } else if (call.method == 'closeRequested') {
        return result.requestClose();
      } else if (call.method == 'openTimer' && call.arguments is String) {
        result._pendingNotification = call.arguments as String;
        result.deliverPendingNotification();
      }
      return null;
    });
    if (!windows) {
      result._acceptNative(
        await result._channel!.invokeMethod<Object?>('snapshot'),
      );
    }
    return result;
  }

  List<KitchenTimer> get timers {
    final result = List<KitchenTimer>.of(_items);
    int rank(KitchenTimer t) => switch (t.state) {
      KitchenTimerState.done => 0,
      KitchenTimerState.running => 1,
      KitchenTimerState.paused => 2,
    };
    result.sort((a, b) {
      final state = rank(a).compareTo(rank(b));
      if (state != 0) return state;
      if (a.state == KitchenTimerState.done) {
        return (a.doneAt ?? DateTime(1970)).compareTo(
          b.doneAt ?? DateTime(1970),
        );
      }
      if (a.state == KitchenTimerState.running) {
        return a.deadline!.compareTo(b.deadline!);
      }
      return 0;
    });
    return List.unmodifiable(result);
  }

  KitchenTimer? byId(String id) => _items.where((t) => t.id == id).firstOrNull;
  List<KitchenTimer> forRecipe(String id) =>
      timers.where((t) => t.recipeId == id).toList();

  Future<T> _serial<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _operations = _operations.then((_) async {
      if (_disposed) {
        completer.completeError(StateError('Timers are closed.'));
        return;
      }
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  bool get _androidNative => _channel != null && !isWindows;
  Future<Object?> _nativeCommand(
    String action, [
    Map<String, Object?> args = const {},
  ]) async {
    final response = await _channel!.invokeMethod<Object?>(action, args);
    _acceptNative(response);
    return response;
  }

  void _acceptNative(Object? response) {
    if (_disposed || response is! Map) return;
    final revision = response['revision'];
    if (revision is int && revision < _revision) return;
    if (revision is int) _revision = revision;
    final old = jsonEncode(_items.map((t) => t.toJson()).toList());
    final notification = response['notificationsAllowed'] != false;
    final alarms = response['alarmsAllowed'] != false;
    final changedPermission =
        notification != notificationsAllowed || alarms != alarmsAllowed;
    notificationsAllowed = notification;
    alarmsAllowed = alarms;
    if (response['timers'] case final List items) {
      _items = [
        for (final item in items.take(10))
          if (KitchenTimer.fromJson(item) case final KitchenTimer timer) timer,
      ];
    }
    if (response['openTimer'] case final String id) {
      _pendingNotification = id;
      deliverPendingNotification();
    }
    _ticks.value = now;
    _scheduleTick();
    if (changedPermission ||
        old != jsonEncode(_items.map((t) => t.toJson()).toList())) {
      notifyListeners();
    }
  }

  Future<KitchenTimer?> start({
    required Duration length,
    required String recipeId,
    required String recipeName,
    String? label,
    int? stepIndex,
    int? timeIndex,
    String? sourceText,
    Duration? rangeMaximum,
  }) => _serial(() async {
    if (length <= Duration.zero || length > const Duration(hours: 24)) {
      throw ArgumentError('Timers must be between zero and 24 hours.');
    }
    if (_items.length >= 10) return null;
    final trimmed = label?.trim() ?? '';
    var name = trimmed;
    if (name.isEmpty) {
      var number = 1;
      name = 'Timer';
      while (_items.any((timer) => timer.label == name)) {
        number++;
        name = 'Timer $number';
      }
    }
    final id = '${now.microsecondsSinceEpoch}-${++_id}';
    final timer = KitchenTimer(
      id: id,
      label: name,
      recipeId: recipeId,
      recipeName: recipeName,
      length: length,
      state: KitchenTimerState.running,
      deadline: now.add(length),
      stepIndex: stepIndex,
      timeIndex: timeIndex,
      sourceText: sourceText,
      rangeMaximum: rangeMaximum,
    );
    if (_androidNative) {
      await _nativeCommand('start', timer.toJson());
      return byId(id);
    }
    await _commit([..._items, timer]);
    return timer;
  });

  Future<void> pause(String id) => _serial(() async {
    if (_androidNative) {
      await _nativeCommand('pause', {'id': id});
      return;
    }
    await _refreshLocal();
    final timer = byId(id);
    if (timer == null || timer.state != KitchenTimerState.running) return;
    await _replace(
      timer.change(
        state: KitchenTimerState.paused,
        pausedRemaining: timer.remaining(now),
        clearDeadline: true,
        clearDone: true,
      ),
    );
  });
  Future<void> resume(String id) => _serial(() async {
    if (_androidNative) {
      await _nativeCommand('resume', {'id': id});
      return;
    }
    final timer = byId(id);
    if (timer == null || timer.state != KitchenTimerState.paused) return;
    await _replace(
      timer.change(
        state: KitchenTimerState.running,
        deadline: now.add(timer.pausedRemaining),
        clearDone: true,
      ),
    );
  });
  Future<void> addTime(String id, Duration value) => _serial(() async {
    if (value <= Duration.zero || value > const Duration(hours: 24)) return;
    if (_androidNative) {
      await _nativeCommand('add', {
        'id': id,
        'milliseconds': value.inMilliseconds,
      });
      return;
    }
    await _refreshLocal();
    final timer = byId(id);
    if (timer == null) return;
    if (timer.state == KitchenTimerState.done) {
      await _replace(
        timer.change(
          state: KitchenTimerState.running,
          length: value,
          deadline: now.add(value),
          clearDone: true,
        ),
      );
    } else if (timer.state == KitchenTimerState.paused) {
      await _replace(
        timer.change(
          length: timer.length + value,
          pausedRemaining: timer.pausedRemaining + value,
        ),
      );
    } else {
      await _replace(
        timer.change(
          length: timer.length + value,
          deadline: timer.deadline!.add(value),
        ),
      );
    }
  });
  Future<KitchenTimer?> cancel(String id) => _serial(() async {
    final timer = byId(id);
    if (_androidNative) {
      await _nativeCommand('cancel', {'id': id});
    } else {
      await _commit(_items.where((t) => t.id != id).toList());
    }
    return timer;
  });
  Future<void> stop(String id) async {
    await cancel(id);
  }

  Future<bool> undo(KitchenTimer timer) => _serial(() async {
    if (_items.length >= 10 || byId(timer.id) != null) return false;
    if (_androidNative) {
      await _nativeCommand('undo', timer.toJson());
      return byId(timer.id) != null;
    }
    await _commit([..._items, timer]);
    await _refreshLocal();
    return true;
  });
  Future<void> refresh() => _serial(() async {
    if (_androidNative) {
      await _nativeCommand('snapshot');
    } else {
      await _refreshLocal();
    }
    _ticks.value = now;
  });

  Future<void> _refreshLocal() async {
    final time = now;
    var changed = false;
    final next = [
      for (final timer in _items)
        if (timer.state == KitchenTimerState.running &&
            !timer.deadline!.isAfter(time))
          (() {
            changed = true;
            return timer.change(
              state: KitchenTimerState.done,
              doneAt: timer.deadline,
              clearDeadline: true,
              ringUntil: time.add(const Duration(minutes: 2)),
            );
          })()
        else
          timer,
    ];
    if (changed) {
      await _commit(next);
    } else {
      _scheduleDeadline();
    }
  }

  Future<void> _replace(KitchenTimer timer) => _commit([
    for (final item in _items)
      if (item.id == timer.id) timer else item,
  ]);
  Future<void> _commit(List<KitchenTimer> items) async {
    await _preferences?.save(_boot, items);
    _items = items;
    _ticks.value = now;
    _scheduleDeadline();
    _scheduleTick();
    if (isWindows && _channel != null) {
      final ringing = items.where((t) => t.isRinging(now)).toList();
      final remaining = ringing.fold<int>(
        0,
        (value, t) =>
            math.max(value, t.ringUntil!.difference(now).inMilliseconds),
      );
      // Native audio receives a fresh wall deadline; the countdown itself uses
      // the session's monotonic clock, even after a Windows clock adjustment.
      final end = remaining == 0
          ? 0
          : _wallClock().millisecondsSinceEpoch + remaining;
      try {
        await _channel!.invokeMethod<void>('ring', {'untilMs': end});
        alarmError = null;
      } catch (_) {
        // Completion remains visible if audio is unavailable. Do not throw
        // from the automatic deadline callback or lose the Done notification.
        alarmError = 'The timer finished, but its sound could not play.';
      }
    }
    notifyListeners();
  }

  void setForeground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    _scheduleTick();
    if (_androidNative) {
      unawaited(
        _serial(() async {
          await _nativeCommand('foreground', {'active': value});
        }),
      );
    } else if (value) {
      unawaited(refresh());
    }
    _scheduleDeadline();
  }

  void _scheduleTick() {
    _ticker?.cancel();
    _ticker = null;
    if (_disposed ||
        !automatic ||
        !_foreground ||
        !_ticks.observed ||
        !_items.any((t) => t.state == KitchenTimerState.running)) {
      return;
    }
    _ticker = Timer(const Duration(seconds: 1), () {
      if (_disposed) return;
      _ticks.value = now;
      _scheduleTick();
    });
  }

  void _scheduleDeadline() {
    _deadlineTimer?.cancel();
    _deadlineTimer = null;
    if (_disposed ||
        !automatic ||
        _androidNative ||
        (!isWindows && !_foreground)) {
      return;
    }
    final running = _items
        .where((t) => t.state == KitchenTimerState.running)
        .toList();
    if (running.isEmpty) return;
    running.sort((a, b) => a.deadline!.compareTo(b.deadline!));
    final delay = running.first.deadline!.difference(now);
    _deadlineTimer = Timer(
      delay.isNegative ? Duration.zero : delay,
      () => unawaited(refresh()),
    );
  }

  Future<void> openNotificationSettings() async {
    await _channel?.invokeMethod<void>('notificationSettings');
  }

  Future<void> openAlarmSettings() async {
    await _channel?.invokeMethod<void>('alarmSettings');
  }

  Future<bool> requestClose() async {
    final allowed = await onCloseRequested?.call() ?? true;
    if (allowed) await _serial(() => _commit([]));
    return allowed;
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _deadlineTimer?.cancel();
    _channel?.setMethodCallHandler(null);
    _ticks.changed = null;
    _ticks.dispose();
    super.dispose();
  }
}
