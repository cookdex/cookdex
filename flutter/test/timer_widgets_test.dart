import 'dart:ui' show SemanticsAction;

import 'package:cookdex/kitchen_timers.dart';
import 'package:cookdex/ui/theme.dart';
import 'package:cookdex/ui/timer_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _epoch = DateTime(2026, 1, 1, 12);

KitchenTimer _timer({
  String id = 'warm',
  String label = 'Warm',
  String recipeId = 'rice',
  String recipeName = 'Rice and beans',
  Duration length = const Duration(minutes: 3),
  Duration remaining = const Duration(minutes: 2, seconds: 51),
  KitchenTimerState state = KitchenTimerState.running,
  String? sourceText = '3 to 4 minutes',
  int? stepIndex = 1,
  Duration? rangeMaximum,
}) => KitchenTimer(
  id: id,
  label: label,
  recipeId: recipeId,
  recipeName: recipeName,
  length: length,
  state: state,
  deadline: state == KitchenTimerState.running ? _epoch.add(remaining) : null,
  pausedRemaining: state == KitchenTimerState.paused
      ? remaining
      : Duration.zero,
  doneAt: state == KitchenTimerState.done ? _epoch : null,
  ringUntil: state == KitchenTimerState.done
      ? _epoch.add(const Duration(minutes: 1))
      : null,
  stepIndex: stepIndex,
  timeIndex: stepIndex == null ? null : 0,
  sourceText: sourceText,
  rangeMaximum: rangeMaximum,
);

Future<void> _mount(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  double height = 844,
  double scale = 1,
  bool light = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: cookdexTheme(colors: light ? cookdexLightColors : cookdexColors),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(alignment: Alignment.bottomCenter, child: child),
      ),
    ),
  );
  await tester.pump();
}

KitchenTimers _controller(
  List<KitchenTimer> timers, {
  DateTime Function()? clock,
  bool isWindows = false,
  bool notificationsAllowed = true,
  bool alarmsAllowed = true,
}) {
  final result = KitchenTimers.memory(
    initialTimers: timers,
    automatic: false,
    clock: clock ?? () => _epoch,
    isWindows: isWindows,
    notificationsAllowed: notificationsAllowed,
    alarmsAllowed: alarmsAllowed,
  );
  addTearDown(result.dispose);
  return result;
}

Widget _newTimerLauncher(KitchenTimers timers) => Builder(
  builder: (context) => TextButton(
    onPressed: () => showNewTimer(
      context,
      timers,
      recipeId: 'rice',
      recipeName: 'Rice and beans',
    ),
    child: const Text('Open timer'),
  ),
);

void main() {
  testWidgets(
    'pills keep plus fixed, pass selected timer id and retain controls on ticks',
    (tester) async {
      var now = _epoch;
      final timers = _controller([
        _timer(),
        _timer(
          id: 'simmer',
          label: 'Simmer',
          length: const Duration(minutes: 25),
          remaining: const Duration(minutes: 18, seconds: 42),
        ),
      ], clock: () => now);
      String? opened;
      var adds = 0;
      await _mount(
        tester,
        Padding(
          padding: const EdgeInsets.all(16),
          child: TimerPillRow(
            timers: timers,
            onOpen: (id) => opened = id,
            onAdd: () => adds++,
          ),
        ),
      );
      expect(find.text('2:51'), findsOneWidget);
      final label = tester.widget(find.text('Warm'));
      final add = tester.widget(find.byKey(const Key('timer-bar-add')));
      final addRect = tester.getRect(find.byKey(const Key('timer-bar-add')));
      now = now.add(const Duration(seconds: 1));
      await timers.refresh();
      await tester.pump();
      expect(find.text('2:50'), findsOneWidget);
      expect(identical(tester.widget(find.text('Warm')), label), isTrue);
      expect(
        identical(tester.widget(find.byKey(const Key('timer-bar-add'))), add),
        isTrue,
      );
      expect(tester.getRect(find.byKey(const Key('timer-bar-add'))), addRect);
      await tester.tap(find.text('Warm'));
      expect(opened, 'warm');
      await tester.tap(find.byKey(const Key('timer-bar-add')));
      expect(adds, 1);
      expect(addRect.width, greaterThanOrEqualTo(48));
      expect(addRect.height, greaterThanOrEqualTo(48));
    },
  );

  for (final control in ['pill', 'cook', 'chip', 'card']) {
    testWidgets(
      '$control countdown is silent and refreshes on accessibility focus',
      (tester) async {
        final semantics = tester.ensureSemantics();
        var now = _epoch;
        final timer = _timer();
        final timers = _controller([timer], clock: () => now);
        var taps = 0;
        final widget = switch (control) {
          'pill' => TimerPillRow(
            timers: timers,
            onOpen: (_) => taps++,
            onAdd: () {},
          ),
          'cook' => CookTimerButton(
            timers: timers,
            recipeId: 'rice',
            onPressed: () => taps++,
          ),
          'chip' => TimerDurationChip(
            label: '3 minutes',
            timers: timers,
            timer: timer,
            duration: const Duration(minutes: 3),
            onTap: () => taps++,
          ),
          _ => TimersSheet(timers: timers, currentRecipeId: 'rice'),
        };
        String label(String remaining) => switch (control) {
          'pill' => 'Warm timer, $remaining left. Show all timers',
          'cook' => 'Cook. Warm timer, $remaining left',
          'chip' => 'Warm timer, $remaining left. Show timers',
          _ => 'Warm timer, $remaining left',
        };
        await _mount(tester, widget);
        final unchanged = switch (control) {
          'pill' => find.byKey(const Key('timer-bar-add')),
          'cook' => find.byKey(const Key('cook-timer-button')),
          'chip' => find.text('3 minutes'),
          _ => find.byKey(const Key('timer-pause-warm')),
        };
        final originalWidget = tester.widget(unchanged);
        final originalRect = tester.getRect(unchanged);
        final initialLabel = label('2 minutes 51 seconds');
        final node = tester.getSemantics(find.bySemanticsLabel(initialLabel));
        expect(
          node.getSemanticsData().hasAction(SemanticsAction.tap),
          control != 'card',
        );
        expect(
          node.getSemanticsData().hasAction(
            SemanticsAction.didGainAccessibilityFocus,
          ),
          isTrue,
        );
        expect(node.getSemanticsData().flagsCollection.isLiveRegion, isFalse);
        node.owner!.performAction(
          node.id,
          SemanticsAction.didGainAccessibilityFocus,
        );
        await tester.pump();

        now = now.add(const Duration(seconds: 1));
        await timers.refresh();
        await tester.pump();
        expect(find.bySemanticsLabel(initialLabel), findsOneWidget);
        expect(find.bySemanticsLabel('2:50'), findsNothing);

        // Focus reads the clock itself, even before the next visual tick.
        node.owner!.performAction(
          node.id,
          SemanticsAction.didLoseAccessibilityFocus,
        );
        now = now.add(const Duration(seconds: 9));
        node.owner!.performAction(
          node.id,
          SemanticsAction.didGainAccessibilityFocus,
        );
        await tester.pump();
        final refreshed = label('2 minutes 41 seconds');
        expect(find.bySemanticsLabel(initialLabel), findsNothing);
        expect(find.bySemanticsLabel(refreshed), findsOneWidget);
        final refreshedNode = tester.getSemantics(
          find.bySemanticsLabel(refreshed),
        );
        expect(refreshedNode.id, node.id);
        expect(
          refreshedNode.getSemanticsData().flagsCollection.isLiveRegion,
          isFalse,
        );
        expect(identical(tester.widget(unchanged), originalWidget), isTrue);
        expect(tester.getRect(unchanged), originalRect);

        now = now.add(const Duration(seconds: 1));
        await timers.refresh();
        await tester.pump();
        expect(find.bySemanticsLabel(refreshed), findsOneWidget);
        expect(find.bySemanticsLabel('2:40'), findsNothing);
        expect(identical(tester.widget(unchanged), originalWidget), isTrue);
        if (control != 'card') {
          refreshedNode.owner!.performAction(
            refreshedNode.id,
            SemanticsAction.tap,
          );
          await tester.pump();
          expect(taps, 1);
        } else {
          await tester.tap(find.byKey(const Key('timer-pause-warm')));
          await tester.pump();
          expect(timers.byId('warm')!.state, KitchenTimerState.paused);
        }
        semantics.dispose();
      },
    );
  }

  testWidgets(
    'duration chips retain original words and their full tap action',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final timers = _controller([]);
      var taps = 0;
      await _mount(
        tester,
        TimerDurationChip(
          label: '25–30 minutes',
          timers: timers,
          onTap: () => taps++,
          duration: const Duration(minutes: 25),
          maximum: const Duration(minutes: 30),
        ),
      );
      final chip = find.byType(TimerDurationChip);
      expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
      final node = tester.getSemantics(
        find.bySemanticsLabel(
          'Start a 25 minute timer. The step says 25 to 30 minutes.',
        ),
      );
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pump();
      expect(taps, 1);
      expect(find.text('25–30 minutes'), findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets(
    'Cook button selects the current recipe and keeps entering Cook',
    (tester) async {
      final timers = _controller([
        _timer(),
        _timer(
          id: 'foreign',
          label: 'Roast',
          recipeId: 'chicken',
          state: KitchenTimerState.done,
        ),
      ]);
      var cooks = 0;
      await _mount(
        tester,
        CookTimerButton(
          timers: timers,
          recipeId: 'rice',
          onPressed: () => cooks++,
        ),
      );
      expect(find.text('Cook · 2:51'), findsOneWidget);
      await tester.tap(find.byKey(const Key('cook-timer-button')));
      expect(cooks, 1);
      await timers.stop('warm');
      await tester.pump();
      expect(find.byKey(const Key('cook-timer-button')), findsNothing);
    },
  );

  testWidgets('sheet actions pause, resume, extend, cancel and undo', (
    tester,
  ) async {
    final timers = _controller([_timer()]);
    await _mount(tester, TimersSheet(timers: timers, currentRecipeId: 'rice'));
    expect(find.text('Step 2 · 3 to 4 minutes'), findsOneWidget);
    await tester.tap(find.byKey(const Key('timer-pause-warm')));
    await tester.pump();
    expect(timers.byId('warm')!.state, KitchenTimerState.paused);
    expect(find.byTooltip('Resume'), findsOneWidget);
    await tester.tap(find.byKey(const Key('timer-pause-warm')));
    await tester.pump();
    expect(timers.byId('warm')!.state, KitchenTimerState.running);
    await tester.tap(find.byKey(const Key('timer-add-minute-warm')));
    await tester.pump();
    expect(find.text('3:51'), findsOneWidget);
    await tester.tap(find.byKey(const Key('timer-cancel-warm')));
    await tester.pumpAndSettle();
    expect(timers.timers, isEmpty);
    expect(find.text('Warm canceled'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(
      timers.byId('warm')!.remaining(_epoch),
      const Duration(minutes: 3, seconds: 51),
    );
  });

  testWidgets('Cancel Undo is tappable above the real modal sheet', (
    tester,
  ) async {
    final timers = _controller([_timer()]);
    await _mount(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              showTimersSheet(context, timers, currentRecipeId: 'rice'),
          child: const Text('Open timers'),
        ),
      ),
    );
    await tester.tap(find.text('Open timers'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('timer-cancel-warm')));
    await tester.pumpAndSettle();
    expect(timers.timers, isEmpty);
    expect(find.text('Timers'), findsOneWidget);
    expect(find.text('Undo').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(timers.byId('warm'), isNotNull);
    expect(find.byKey(const Key('timer-card-warm')), findsOneWidget);
  });

  testWidgets('both independent permissions show their approved banners', (
    tester,
  ) async {
    final timers = _controller(
      [_timer()],
      notificationsAllowed: false,
      alarmsAllowed: false,
    );
    await _mount(tester, TimersSheet(timers: timers, currentRecipeId: 'rice'));
    expect(
      find.text(
        'Notifications are off for cookdex, so timers only ring while cookdex is open.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Alarms are off for cookdex, so timers only ring while cookdex is open.',
      ),
      findsOneWidget,
    );
    expect(find.text('Turn on notifications'), findsOneWidget);
    expect(find.text('Turn on alarms'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('timer-notifications-banner'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const Key('timer-alarms-banner'))).dy,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('sheet opens scrolled to the requested timer', (tester) async {
    final timers = _controller([
      for (var i = 0; i < 10; i++)
        _timer(
          id: 'timer-$i',
          label: 'Timer $i',
          remaining: Duration(minutes: 2 + i),
        ),
    ]);
    await _mount(tester, TimersSheet(timers: timers, focusTimerId: 'timer-9'));
    await tester.pumpAndSettle();
    final target = tester.getRect(find.byKey(const Key('timer-card-timer-9')));
    final viewport = tester.getRect(
      find.byKey(const Key('timers-sheet-scroll')),
    );
    expect(target.bottom, lessThanOrEqualTo(viewport.bottom + 1));
    expect(target.top, greaterThanOrEqualTo(viewport.top - 1));
  });

  testWidgets(
    'keypad rolls 90 minutes over only when starting and keeps the name',
    (tester) async {
      final timers = _controller([]);
      await _mount(tester, _newTimerLauncher(timers));
      await tester.tap(find.text('Open timer'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('new-timer-start')))
            .onPressed,
        isNull,
      );
      for (final key in ['9', '0', '00']) {
        await tester.tap(find.byKey(Key('timer-key-$key')));
        await tester.pump();
      }
      await tester.enterText(find.byKey(const Key('new-timer-name')), 'Rest');
      await tester.tap(find.byKey(const Key('new-timer-start')));
      await tester.pumpAndSettle();
      expect(timers.timers.single.length, const Duration(minutes: 90));
      expect(timers.timers.single.label, 'Rest');
      expect(find.text('New timer'), findsNothing);
    },
  );

  testWidgets(
    'quick picks fill rather than start and backspace removes one digit',
    (tester) async {
      final timers = _controller([]);
      await _mount(
        tester,
        NewTimerSheet(timers: timers, recipeId: 'rice', recipeName: 'Rice'),
      );
      await tester.tap(find.byKey(const Key('timer-preset-5')));
      await tester.pump();
      expect(timers.timers, isEmpty);
      expect(
        tester
            .widget<Semantics>(find.byKey(const Key('new-timer-display')))
            .properties
            .label,
        '0 hours, 5 minutes, 0 seconds',
      );
      await tester.tap(find.byKey(const Key('timer-key-backspace')));
      await tester.pump();
      expect(
        tester
            .widget<Semantics>(find.byKey(const Key('new-timer-display')))
            .properties
            .label,
        '0 hours, 0 minutes, 50 seconds',
      );
    },
  );

  testWidgets('24 hours is valid and anything longer disables Start', (
    tester,
  ) async {
    final timers = _controller([]);
    await _mount(
      tester,
      NewTimerSheet(
        key: const Key('over'),
        timers: timers,
        recipeId: 'rice',
        recipeName: 'Rice',
        initialDigits: '240001',
      ),
    );
    expect(find.text('Up to 24 hours'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('new-timer-start')))
          .onPressed,
      isNull,
    );
    await _mount(
      tester,
      NewTimerSheet(
        key: const Key('exact'),
        timers: timers,
        recipeId: 'rice',
        recipeName: 'Rice',
        initialDigits: '240000',
      ),
    );
    expect(find.text('Up to 24 hours'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('new-timer-start')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets(
    'the eleventh timer stays on the sheet with the approved message',
    (tester) async {
      final timers = _controller([
        for (var i = 0; i < 10; i++) _timer(id: '$i'),
      ]);
      await _mount(tester, _newTimerLauncher(timers));
      await tester.tap(find.text('Open timer'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('timer-preset-5')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('new-timer-start')));
      await tester.pump();
      expect(find.text('You can run up to 10 timers at once.'), findsOneWidget);
      expect(find.text('New timer'), findsOneWidget);
      expect(timers.timers, hasLength(10));
    },
  );

  testWidgets(
    'Start remains at the sheet bottom when the name keyboard appears',
    (tester) async {
      final timers = _controller([]);
      await _mount(tester, _newTimerLauncher(timers));
      await tester.tap(find.text('Open timer'));
      await tester.pumpAndSettle();
      final original = tester.getRect(find.byKey(const Key('new-timer-start')));
      await tester.tap(find.byKey(const Key('new-timer-name')));
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(const Key('new-timer-start'))).bottom,
        original.bottom,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'done dialog uses the original range remainder and leaves route ownership outside',
    (tester) async {
      final timer = _timer(
        state: KitchenTimerState.done,
        length: const Duration(minutes: 25),
        rangeMaximum: const Duration(minutes: 30),
        sourceText: '25–30 minutes',
        stepIndex: 0,
      );
      final timers = _controller([timer]);
      var handled = 0;
      await _mount(
        tester,
        TimerDoneDialog(
          timers: timers,
          timer: timer,
          currentRecipeId: 'rice',
          onHandled: () => handled++,
        ),
      );
      expect(find.text('Warm is done'), findsOneWidget);
      expect(find.text('Step 1 · 25–30 minutes'), findsOneWidget);
      expect(find.text('+1 min'), findsOneWidget);
      expect(find.text('+5 min'), findsOneWidget);
      await tester.tap(find.text('+5 min'));
      await tester.pump();
      expect(
        timers.byId('warm')!.remaining(_epoch),
        const Duration(minutes: 5),
      );
      expect(handled, 1);
      expect(find.byKey(const Key('timer-done-dialog')), findsOneWidget);
    },
  );

  testWidgets('a one-minute range has only one extension button', (
    tester,
  ) async {
    final timer = _timer(
      state: KitchenTimerState.done,
      rangeMaximum: const Duration(minutes: 4),
    );
    final timers = _controller([timer]);
    await _mount(tester, TimerDoneDialog(timers: timers, timer: timer));
    expect(find.text('+1 min'), findsOneWidget);
  });

  testWidgets(
    'an hour countdown keeps all its digits visible at maximum text',
    (tester) async {
      final timers = _controller([
        _timer(
          length: const Duration(hours: 2),
          remaining: const Duration(hours: 1, minutes: 5, seconds: 20),
        ),
      ]);
      await _mount(tester, TimersSheet(timers: timers), width: 320, scale: 2);
      final finder = find.text('1:05:20');
      final text = tester.widget<Text>(finder);
      final painter = TextPainter(
        text: TextSpan(text: text.data, style: text.style),
        textDirection: TextDirection.ltr,
        textScaler: const TextScaler.linear(2),
      )..layout();
      expect(
        painter.width,
        lessThanOrEqualTo(tester.getSize(finder).width + .1),
      );
      painter.dispose();
    },
  );

  testWidgets('Windows footer and close confirmation are platform specific', (
    tester,
  ) async {
    final timers = _controller(
      [_timer()],
      isWindows: true,
      notificationsAllowed: false,
      alarmsAllowed: false,
    );
    await _mount(tester, TimersSheet(timers: timers));
    expect(
      find.text(
        'Timers keep going when you leave Cook mode. They stop when cookdex closes.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('timer-notifications-banner')), findsNothing);
    bool? close;
    await _mount(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              close = await showWindowsTimerCloseDialog(context, 2),
          child: const Text('Request close'),
        ),
      ),
    );
    await tester.tap(find.text('Request close'));
    await tester.pumpAndSettle();
    expect(find.text('2 timers are running and will stop.'), findsOneWidget);
    await tester.tap(find.text('Keep open'));
    await tester.pumpAndSettle();
    expect(close, isFalse);
    await tester.tap(find.text('Request close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(close, isTrue);
  });

  for (final light in [false, true]) {
    for (final profile in [
      (name: 'small', width: 320.0, height: 740.0, scale: 1.0),
      (name: 'phone', width: 390.0, height: 844.0, scale: 1.0),
      (name: 'large text', width: 390.0, height: 844.0, scale: 1.5),
      (name: 'tablet', width: 1280.0, height: 800.0, scale: 1.0),
      (name: 'maximum text', width: 320.0, height: 740.0, scale: 2.0),
    ]) {
      testWidgets(
        'timer layouts fit ${profile.name} ${light ? 'light' : 'dark'}',
        (tester) async {
          final done = _timer(
            id: 'done',
            label: 'Simmer the vegetable broth',
            state: KitchenTimerState.done,
            length: const Duration(minutes: 25),
            rangeMaximum: const Duration(minutes: 30),
          );
          final timers = _controller(
            [
              done,
              _timer(),
              _timer(
                id: 'long',
                label: 'Slow roast',
                recipeId: 'other',
                recipeName: 'A long recipe name from another recipe',
                length: const Duration(hours: 2),
                remaining: const Duration(hours: 1, minutes: 5, seconds: 20),
              ),
              _timer(
                id: 'paused',
                label: 'Eggs',
                state: KitchenTimerState.paused,
              ),
            ],
            notificationsAllowed: false,
            alarmsAllowed: false,
          );
          Future<void> mount(Widget child) => _mount(
            tester,
            child,
            width: profile.width,
            height: profile.height,
            scale: profile.scale,
            light: light,
          );
          await mount(
            SizedBox(
              width: mathWidth(profile.width),
              child: TimerPillRow(timers: timers, onOpen: (_) {}, onAdd: () {}),
            ),
          );
          expect(tester.takeException(), isNull);
          await mount(TimersSheet(timers: timers, currentRecipeId: 'rice'));
          expect(tester.takeException(), isNull);
          await tester.drag(
            find.byKey(const Key('timers-sheet-scroll')),
            const Offset(0, -700),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await mount(
            NewTimerSheet(
              timers: timers,
              recipeId: 'rice',
              recipeName: 'Rice',
              initialDigits: '500',
            ),
          );
          expect(tester.takeException(), isNull);
          await mount(
            TimerDoneDialog(
              timers: timers,
              timer: done,
              currentRecipeId: 'rice',
            ),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

double mathWidth(double width) => width > 460 ? 460 : width - 32;
