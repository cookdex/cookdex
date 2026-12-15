import 'dart:convert';
import 'dart:io';

import 'package:cookdex/kitchen_timers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  var time = DateTime.utc(2026, 12, 3, 12);
  late KitchenTimers timers;
  setUp(() {
    time = DateTime.utc(2026, 12, 3, 12);
    timers = KitchenTimers.memory(clock: () => time, automatic: false);
  });
  tearDown(() => timers.dispose());
  Future<KitchenTimer> start({
    Duration length = const Duration(minutes: 5),
    String? label,
    int? stepIndex,
    int? timeIndex,
    Duration? maximum,
  }) async => (await timers.start(
    length: length,
    recipeId: 'synthetic-recipe',
    recipeName: 'Original recipe name',
    label: label,
    stepIndex: stepIndex,
    timeIndex: timeIndex,
    sourceText: '5 to 8 minutes',
    rangeMaximum: maximum,
  ))!;

  test(
    'pause freezes remaining time, add preserves pause, resume reanchors',
    () async {
      final timer = await start();
      time = time.add(const Duration(seconds: 50));
      await timers.pause(timer.id);
      time = time.add(const Duration(hours: 2));
      await timers.refresh();
      expect(
        timers.byId(timer.id)!.remaining(time),
        const Duration(minutes: 4, seconds: 10),
      );
      expect(timers.byId(timer.id)!.isRinging(time), false);
      await timers.addTime(timer.id, const Duration(minutes: 1));
      expect(timers.byId(timer.id)!.state, KitchenTimerState.paused);
      await timers.resume(timer.id);
      expect(
        timers.byId(timer.id)!.deadline,
        time.add(const Duration(minutes: 5, seconds: 10)),
      );
    },
  );

  test(
    'running extension, done range restart and minute restart silence',
    () async {
      final timer = await start(
        label: 'Simmer',
        stepIndex: 2,
        timeIndex: 1,
        maximum: const Duration(minutes: 8),
      );
      await timers.addTime(timer.id, const Duration(minutes: 1));
      time = time.add(const Duration(minutes: 6));
      await timers.refresh();
      final done = timers.byId(timer.id)!;
      expect(done.state, KitchenTimerState.done);
      expect(done.isRinging(time), true);
      expect(done.rangeRemainder, const Duration(minutes: 3));
      await timers.addTime(timer.id, done.rangeRemainder!);
      expect(
        timers.byId(timer.id)!.remaining(time),
        const Duration(minutes: 3),
      );
      expect(timers.byId(timer.id)!.isRinging(time), false);
      expect(timers.byId(timer.id)!.sourceDuration, const Duration(minutes: 5));
      time = time.add(const Duration(minutes: 3));
      await timers.refresh();
      await timers.addTime(timer.id, const Duration(minutes: 1));
      expect(
        timers.byId(timer.id)!.remaining(time),
        const Duration(minutes: 1),
      );
      expect(timers.byId(timer.id)!.recipeName, 'Original recipe name');
      expect(timers.byId(timer.id)!.timeIndex, 1);
    },
  );

  test('done stops sounding at two minutes and persists until Stop', () async {
    final timer = await start(length: const Duration(seconds: 1));
    time = time.add(const Duration(seconds: 1));
    await timers.refresh();
    time = time.add(const Duration(minutes: 2));
    expect(timers.byId(timer.id)!.isRinging(time), false);
    expect(timers.byId(timer.id)!.state, KitchenTimerState.done);
    await timers.stop(timer.id);
    expect(timers.timers, isEmpty);
  });

  test(
    'cancel and Undo preserve elapsed running time; overdue Undo is done',
    () async {
      final timer = await start(length: const Duration(seconds: 20));
      final snapshot = await timers.cancel(timer.id);
      expect(timers.timers, isEmpty);
      time = time.add(const Duration(seconds: 5));
      expect(await timers.undo(snapshot!), true);
      expect(
        timers.byId(timer.id)!.remaining(time),
        const Duration(seconds: 15),
      );
      final again = await timers.cancel(timer.id);
      time = time.add(const Duration(minutes: 1));
      expect(await timers.undo(again!), true);
      expect(timers.byId(timer.id)!.state, KitchenTimerState.done);
      expect(await timers.undo(again), false);
    },
  );

  test(
    'ten timers include paused and done, and Undo never exceeds the cap',
    () async {
      final first = await start();
      await timers.pause(first.id);
      for (var i = 1; i < 10; i++) {
        await start();
      }
      expect(
        await timers.start(
          length: const Duration(minutes: 1),
          recipeId: '',
          recipeName: '',
        ),
        isNull,
      );
      final canceled = await timers.cancel(first.id);
      await start();
      expect(await timers.undo(canceled!), false);
      expect(timers.timers, hasLength(10));
    },
  );

  test(
    'blank names choose the first free Timer number and typed names survive',
    () async {
      expect((await start()).label, 'Timer');
      expect((await start()).label, 'Timer 2');
      expect((await start(label: '  Eggs  ')).label, 'Eggs');
      expect((await start()).label, 'Timer 3');
    },
  );

  test('invalid initial lengths are rejected without adding a timer', () async {
    for (final length in [
      Duration.zero,
      const Duration(seconds: -1),
      const Duration(hours: 24, seconds: 1),
    ]) {
      await expectLater(start(length: length), throwsArgumentError);
    }
    expect(timers.timers, isEmpty);
    await start(length: const Duration(hours: 24));
    expect(timers.timers, hasLength(1));
  });

  test(
    'same-boot process restart preserves timers; a new phone boot clears',
    () async {
      final preferences = TimerPreferences.memory();
      final first = await KitchenTimers.restore(
        preferences: preferences,
        boot: 'boot-one',
        clock: () => time,
        automatic: false,
      );
      await first.start(
        length: const Duration(minutes: 5),
        recipeId: 'deleted-recipe',
        recipeName: 'Saved original title',
        label: 'Simmer',
        stepIndex: 1,
        timeIndex: 0,
        sourceText: '5 to 8 minutes',
        rangeMaximum: const Duration(minutes: 8),
      );
      first.dispose();
      time = time.add(const Duration(minutes: 2));
      final reopened = await KitchenTimers.restore(
        preferences: preferences,
        boot: 'boot-one',
        clock: () => time,
        automatic: false,
      );
      expect(
        reopened.timers.single.remaining(time),
        const Duration(minutes: 3),
      );
      expect(reopened.timers.single.recipeName, 'Saved original title');
      reopened.dispose();
      final rebooted = await KitchenTimers.restore(
        preferences: preferences,
        boot: 'boot-two',
        clock: () => time,
        automatic: false,
      );
      expect(rebooted.timers, isEmpty);
      rebooted.dispose();
    },
  );

  test(
    'Windows reopening clears closed-session timers and Close can be refused',
    () async {
      final preferences = TimerPreferences.memory();
      await preferences.save('windows-session', [(await start())]);
      final windows = await KitchenTimers.restore(
        preferences: preferences,
        boot: 'windows-session',
        isWindows: true,
        automatic: false,
      );
      expect(windows.timers, isEmpty);
      await windows.start(
        length: const Duration(minutes: 5),
        recipeId: '',
        recipeName: '',
      );
      windows.onCloseRequested = () async => false;
      expect(await windows.requestClose(), false);
      expect(windows.timers, hasLength(1));
      windows.onCloseRequested = () async => true;
      expect(await windows.requestClose(), true);
      expect(windows.timers, isEmpty);
      windows.dispose();
    },
  );

  test(
    'device preference persistence round-trips independently of recipe files',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'cookdex-timers-test-',
      );
      try {
        final path = '${folder.path}/timer-preferences.json';
        final prefs = TimerPreferences.file(path);
        final timer = await start();
        await prefs.save('synthetic-boot', [timer]);
        final map = jsonDecode(await File(path).readAsString()) as Map;
        expect(map.keys.toSet(), {'boot', 'timers'});
        expect(
          (await prefs.load('synthetic-boot')).single.toJson(),
          timer.toJson(),
        );
      } finally {
        await folder.delete(recursive: true);
      }
    },
  );

  test(
    'structural listeners stay quiet when only the countdown changes',
    () async {
      await start();
      var notifications = 0;
      timers.addListener(() => notifications++);
      time = time.add(const Duration(seconds: 1));
      await timers.refresh();
      expect(notifications, 0);
      expect(timers.ticks.value, time);
    },
  );

  test('countdown formats preserve hours and ceil a partial second', () {
    expect(formatTimerCountdown(const Duration(milliseconds: 1)), '0:01');
    expect(
      formatTimerCountdown(const Duration(minutes: 59, seconds: 59)),
      '59:59',
    );
    expect(
      formatTimerCountdown(const Duration(hours: 1, minutes: 5, seconds: 20)),
      '1:05:20',
    );
    expect(formatTimerCountdown(Duration.zero), '0:00');
  });

  testWidgets(
    'visible countdown ticks once a second and sleeps in the background',
    (tester) async {
      final live = KitchenTimers.memory(clock: () => time);
      addTearDown(live.dispose);
      await live.start(
        length: const Duration(minutes: 10),
        recipeId: '',
        recipeName: '',
      );
      var clockChanges = 0;
      var structureChanges = 0;
      live.ticks.addListener(() => clockChanges++);
      live.addListener(() => structureChanges++);
      time = time.add(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 999));
      expect(clockChanges, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(clockChanges, 1);
      time = time.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(clockChanges, 2);
      live.setForeground(false);
      time = time.add(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      expect(clockChanges, 2);
      expect(structureChanges, 0);
    },
  );
}
