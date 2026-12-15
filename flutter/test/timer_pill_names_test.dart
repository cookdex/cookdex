import 'package:cookdex/kitchen_timers.dart';
import 'package:cookdex/ui/theme.dart';
import 'package:cookdex/ui/timer_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime.utc(2026, 1, 1, 12);
const _remaining = Duration(minutes: 2, seconds: 51);
const _longName = 'Bring the broth to a gentle simmer';
const _cappedName = 'Bring the bro…';
var _fontLoaded = false;

KitchenTimer _timer(
  String label, {
  String id = '0',
  KitchenTimerState state = KitchenTimerState.running,
}) => KitchenTimer(
  id: id,
  label: label,
  recipeId: 'supper',
  recipeName: 'Vegetable supper',
  length: const Duration(minutes: 3),
  state: state,
  deadline: state == KitchenTimerState.running ? _now.add(_remaining) : null,
  pausedRemaining: state == KitchenTimerState.paused
      ? _remaining
      : Duration.zero,
  doneAt: state == KitchenTimerState.done ? _now : null,
  ringUntil: state == KitchenTimerState.done
      ? _now.add(const Duration(minutes: 1))
      : null,
  stepIndex: 1,
  timeIndex: 0,
  sourceText: '3 to 4 minutes',
  rangeMaximum: const Duration(minutes: 4),
  nativeElapsedDeadline: 123456,
  nativeBoot: 7,
);

KitchenTimers _controller(WidgetTester tester, List<KitchenTimer> entries) {
  final timers = KitchenTimers.memory(
    clock: () => _now,
    automatic: false,
    initialTimers: entries,
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    timers.dispose();
  });
  return timers;
}

Future<void> _mount(
  WidgetTester tester,
  KitchenTimers timers, {
  double screenWidth = 390,
  double rowWidth = 356,
  double scale = 1,
  bool openSheet = false,
}) async {
  if (!_fontLoaded) {
    await tester.runAsync(() async {
      final loader = FontLoader('TimerNameTest');
      loader.addFont(rootBundle.load('assets/fonts/NotoSans-Medium.ttf'));
      await loader.load();
    });
    _fontLoaded = true;
  }
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(screenWidth, 844);
  addTearDown(tester.view.reset);
  final theme = cookdexTheme();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: 'TimerNameTest'),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: rowWidth,
            child: Builder(
              builder: (context) => TimerPillRow(
                timers: timers,
                onOpen: (id) {
                  if (openSheet) {
                    showTimersSheet(
                      context,
                      timers,
                      currentRecipeId: 'supper',
                      focusTimerId: id,
                    );
                  }
                },
                onAdd: () {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Finder _pill(String id) => find.byKey(ValueKey('timer-pill-$id'));

Finder _pillText(String id, String text) =>
    find.descendant(of: _pill(id), matching: find.text(text));

void main() {
  for (final fixture in [
    (name: 'short step name', label: 'Step 2', display: 'Step 2'),
    (name: '13 characters', label: '1234567890123', display: '1234567890123'),
    (
      name: 'exactly 14 characters',
      label: '12345678901234',
      display: '12345678901234',
    ),
    (
      name: '15 characters',
      label: '123456789012345',
      display: '1234567890123…',
    ),
    (name: 'long bold lead-in', label: _longName, display: _cappedName),
    (
      name: 'accented bold lead-in',
      label: 'Sauté the vegetables until softened',
      display: 'Sauté the veg…',
    ),
    (
      name: 'combining mark at the unchanged 14-cluster boundary',
      label: '123456789012e\u0301X',
      display: '123456789012e\u0301X',
    ),
    (
      name: 'combining mark at the 13-cluster cut',
      label: '123456789012e\u0301XY',
      display: '123456789012e\u0301…',
    ),
    (
      name: 'emoji at the unchanged 14-cluster boundary',
      label: '123456789012👩🏽‍🍳X',
      display: '123456789012👩🏽‍🍳X',
    ),
    (
      name: 'skin tone and joined emoji at the 13-cluster cut',
      label: '123456789012👩🏽‍🍳XY',
      display: '123456789012👩🏽‍🍳…',
    ),
    (
      name: 'flag emoji at the 13-cluster cut',
      label: '123456789012🇲🇽XY',
      display: '123456789012🇲🇽…',
    ),
  ]) {
    testWidgets('pill name cap preserves ${fixture.name}', (tester) async {
      final timers = _controller(tester, [_timer(fixture.label)]);
      await _mount(tester, timers);
      final display = _pillText('0', fixture.display);
      expect(display, findsOneWidget);
      final text = tester.widget<Text>(display);
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
      if (fixture.label != fixture.display) {
        expect(_pillText('0', fixture.label), findsNothing);
      }
      expect(timers.byId('0')!.label, fixture.label);
      expect(tester.takeException(), isNull);
    });
  }

  for (final state in KitchenTimerState.values) {
    testWidgets(
      '${state.name} pill caps only its display and keeps full names elsewhere',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final timer = _timer(_longName, state: state);
        final snapshot = timer.toJson();
        final timers = _controller(tester, [timer]);
        await _mount(tester, timers, openSheet: true);
        final display = state == KitchenTimerState.paused
            ? '$_cappedName · Paused'
            : _cappedName;
        expect(_pillText('0', display), findsOneWidget);
        final semanticLabel = state == KitchenTimerState.done
            ? '$_longName timer is done. Show it'
            : '$_longName timer${state == KitchenTimerState.paused ? ', paused' : ''}, 2 minutes 51 seconds left. Show all timers';
        expect(find.bySemanticsLabel(semanticLabel), findsOneWidget);
        expect(find.bySemanticsLabel(display), findsNothing);

        // Both native snapshots and timer-only preferences use this full-name
        // representation; shortening a pill must never alter its source.
        expect(timers.byId('0')!.toJson(), snapshot);
        expect(KitchenTimer.fromJson(snapshot)!.toJson(), snapshot);
        final preferences = TimerPreferences.memory();
        await preferences.save('test-boot', timers.timers);
        final restored = await preferences.load('test-boot');
        expect(restored.single.toJson(), snapshot);

        await tester.tap(_pill('0'));
        await tester.pumpAndSettle();
        final card = find.byKey(const ValueKey('timer-card-0'));
        expect(card, findsOneWidget);
        expect(
          find.descendant(of: card, matching: find.text(_longName)),
          findsOneWidget,
        );
        expect(find.text('Step 2 · 3 to 4 minutes'), findsOneWidget);
        expect(timers.byId('0')!.toJson(), snapshot);
        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );
  }

  testWidgets('paused suffix follows an unchanged 14-character name', (
    tester,
  ) async {
    final timers = _controller(tester, [
      _timer('12345678901234', state: KitchenTimerState.paused),
    ]);
    await _mount(tester, timers);
    expect(_pillText('0', '12345678901234 · Paused'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final profile in [
    (name: 'normal phone', screen: 390.0, row: 356.0, scale: 1.0),
    (name: 'small phone large text', screen: 320.0, row: 288.0, scale: 1.5),
  ]) {
    testWidgets(
      'long names use content widths and preserve Add and overflow cue on ${profile.name}',
      (tester) async {
        const states = [
          KitchenTimerState.done,
          KitchenTimerState.running,
          KitchenTimerState.running,
          KitchenTimerState.paused,
        ];
        Future<void> mountNames(List<String> names) => _mount(
          tester,
          _controller(tester, [
            for (var index = 0; index < names.length; index++)
              _timer(names[index], id: '$index', state: states[index]),
          ]),
          screenWidth: profile.screen,
          rowWidth: profile.row,
          scale: profile.scale,
        );
        List<Rect> geometry() => [
          tester.getRect(find.byKey(const Key('timer-pill-row'))),
          tester.getRect(find.byKey(const Key('timer-pill-scroll'))),
          tester.getRect(find.byKey(const Key('timer-bar-add'))),
          for (var index = 0; index < states.length; index++)
            tester.getRect(_pill('$index')),
        ];

        await mountNames(['Warm', 'Simmer', 'Roast', 'Eggs']);
        final shortGeometry = geometry();
        await mountNames([
          _longName,
          'Sauté the vegetables until softened',
          'Roast until the vegetables are golden',
          'Rest the dough until doubled in size',
        ]);
        final longGeometry = geometry();
        expect(longGeometry.take(3), shortGeometry.take(3));
        expect(longGeometry[3].width, greaterThan(shortGeometry[3].width));
        final viewport = longGeometry[1];
        final peeking = longGeometry
            .skip(3)
            .where(
              (pill) =>
                  pill.left > viewport.left &&
                  pill.left < viewport.right &&
                  pill.right > viewport.right,
            );
        expect(peeking, hasLength(1));
        expect(
          viewport.right - peeking.single.left,
          greaterThanOrEqualTo(16 - .1),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
