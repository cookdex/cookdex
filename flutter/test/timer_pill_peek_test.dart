import 'dart:math' as math;

import 'package:cookdex/kitchen_timers.dart';
import 'package:cookdex/ui/theme.dart';
import 'package:cookdex/ui/timer_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime.utc(2026, 1, 1, 12);
var _fontLoaded = false;
const _labels = ['Warm', 'Simmer', 'Roast', 'Eggs'];

KitchenTimer _timer(int index, {String? label, Duration? length}) =>
    KitchenTimer(
      id: '$index',
      label: label ?? _labels[index],
      recipeId: 'supper',
      recipeName: 'Vegetable supper',
      length: length ?? Duration(minutes: 3 + index),
      state: KitchenTimerState.running,
      deadline: _now.add(Duration(minutes: 2 + index, seconds: 51)),
    );

Future<KitchenTimers> _mount(
  WidgetTester tester, {
  required double screenWidth,
  required double rowWidth,
  int count = 4,
  List<KitchenTimer>? entries,
  double scale = 1,
  ValueChanged<String>? onOpen,
  VoidCallback? onAdd,
}) async {
  // Real bundled glyph metrics also check that the overflow cue does not make
  // short labels or ordinary countdowns unreadable in the narrower pills.
  if (!_fontLoaded) {
    await tester.runAsync(() async {
      final loader = FontLoader('TimerPeekTest');
      loader.addFont(rootBundle.load('assets/fonts/NotoSans-Medium.ttf'));
      await loader.load();
    });
    _fontLoaded = true;
  }
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(screenWidth, 844);
  addTearDown(tester.view.reset);
  final timers = KitchenTimers.memory(
    clock: () => _now,
    automatic: false,
    initialTimers:
        entries ?? [for (var index = 0; index < count; index++) _timer(index)],
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    timers.dispose();
  });
  final theme = cookdexTheme();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: 'TimerPeekTest'),
      ),
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            size: Size(screenWidth, 844),
            textScaler: TextScaler.linear(scale),
          ),
          child: Center(
            child: SizedBox(
              width: rowWidth,
              child: TimerPillRow(
                timers: timers,
                onOpen: onOpen ?? (_) {},
                onAdd: onAdd ?? () {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return timers;
}

Finder _pill(int index) => find.byKey(Key('timer-pill-$index'));
Finder get _scroll => find.byKey(const Key('timer-pill-scroll'));
Finder get _add => find.byKey(const Key('timer-bar-add'));

bool _fullyVisible(Rect pill, Rect viewport) =>
    pill.left >= viewport.left - .1 && pill.right <= viewport.right + .1;

double _textWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

double _naturalWidth(WidgetTester tester, int index, {String clock = '88:88'}) {
  final caption = find
      .descendant(of: _pill(index), matching: find.byType(Text))
      .first;
  final context = tester.element(caption);
  final text = tester.widget<Text>(caption);
  final captionWidth = _textWidth(context, text.data!, text.style!);
  final clockWidth = _textWidth(
    context,
    clock,
    Theme.of(context).textTheme.titleMedium!.copyWith(
      height: 1.15,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
  // Running pills contain the 20-dp ring, 8-dp gap and 12-dp side padding.
  // Measure both text lines with the bundled font, not an old fixed minimum.
  return 20 + 8 + 24 + math.max(captionWidth, clockWidth);
}

void _expectReadable(WidgetTester tester, int index) {
  final pill = _pill(index);
  final box = tester.getRect(pill);
  expect(box.width, greaterThanOrEqualTo(48));
  expect(box.height, greaterThanOrEqualTo(48));
  final texts = find.descendant(of: pill, matching: find.byType(Text));
  expect(texts, findsNWidgets(2));
  for (var line = 0; line < 2; line++) {
    final finder = texts.at(line);
    final widget = tester.widget<Text>(finder);
    final context = tester.element(finder);
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    expect(
      _textWidth(context, widget.data!, style),
      lessThanOrEqualTo(tester.getSize(finder).width + .1),
      reason: '${widget.data} must fit inside the fully visible pill.',
    );
    if (line == 1) {
      expect(
        widget.style!.fontSize,
        greaterThanOrEqualTo(16),
        reason: 'The peek must not shrink the countdown text.',
      );
    }
  }
}

void main() {
  for (final profile in [
    (name: '320 phone', screen: 320.0, row: 288.0, scale: 1.0),
    (name: '390 phone', screen: 390.0, row: 356.0, scale: 1.0),
    (name: 'tablet', screen: 1280.0, row: 444.0, scale: 1.0),
    (name: '390 large text', screen: 390.0, row: 356.0, scale: 1.5),
    (name: '320 large text', screen: 320.0, row: 288.0, scale: 1.5),
  ]) {
    testWidgets('four timers show a partial next pill at ${profile.name}', (
      tester,
    ) async {
      String? opened;
      var adds = 0;
      await _mount(
        tester,
        screenWidth: profile.screen,
        rowWidth: profile.row,
        scale: profile.scale,
        onOpen: (id) => opened = id,
        onAdd: () => adds++,
      );
      final viewport = tester.getRect(_scroll);
      final addBefore = tester.getRect(_add);
      final pills = [
        for (var index = 0; index < 4; index++) tester.getRect(_pill(index)),
      ];
      final fullyVisible = pills
          .where((pill) => _fullyVisible(pill, viewport))
          .length;
      expect(fullyVisible, inInclusiveRange(1, 3));
      final peek = pills[fullyVisible];
      expect(peek.left, greaterThan(viewport.left));
      expect(peek.left, lessThan(viewport.right));
      expect(peek.right, greaterThan(viewport.right));
      expect(viewport.right - peek.left, greaterThanOrEqualTo(16 - .1));
      for (var index = 0; index < pills.length; index++) {
        expect(
          pills[index].width,
          lessThanOrEqualTo(_naturalWidth(tester, index) + .1),
          reason: 'Overflow must not widen a natural pill to force a peek.',
        );
      }
      expect(addBefore.left - viewport.right, greaterThanOrEqualTo(8));
      expect(addBefore.width, greaterThanOrEqualTo(48));
      expect(addBefore.height, greaterThanOrEqualTo(48));
      for (var index = 0; index < fullyVisible; index++) {
        _expectReadable(tester, index);
      }
      await tester.tap(_pill(0));
      expect(opened, '0');
      await tester.drag(_scroll, const Offset(-2000, 0));
      await tester.pumpAndSettle();
      expect(_fullyVisible(tester.getRect(_pill(3)), viewport), isTrue);
      expect(tester.getRect(_add), addBefore);
      expect(_pill(3).hitTestable(), findsOneWidget);
      await tester.tap(_pill(3));
      expect(opened, '3');
      await tester.tap(_add);
      expect(adds, 1);
      expect(tester.takeException(), isNull);
    });
  }

  for (final fixture in [
    (name: 'one phone timer', screen: 390.0, row: 356.0, count: 1),
    (name: 'two timers at 320 dp', screen: 320.0, row: 288.0, count: 2),
    (name: 'two phone timers', screen: 390.0, row: 356.0, count: 2),
    (name: 'three tablet timers', screen: 1280.0, row: 444.0, count: 3),
    (name: 'four timers in a wider row', screen: 1280.0, row: 600.0, count: 4),
  ]) {
    testWidgets(
      'fitting ${fixture.name} share all available width without scrolling',
      (tester) async {
        await _mount(
          tester,
          screenWidth: fixture.screen,
          rowWidth: fixture.row,
          count: fixture.count,
        );
        final viewport = tester.getRect(_scroll);
        final naturalTotal =
            [
              for (var index = 0; index < fixture.count; index++)
                _naturalWidth(tester, index),
            ].reduce((sum, width) => sum + width) +
            (fixture.count - 1) * 8;
        expect(naturalTotal, lessThanOrEqualTo(viewport.width));
        final equalWidth =
            (viewport.width - (fixture.count - 1) * 8) / fixture.count;
        for (var index = 0; index < fixture.count; index++) {
          final pill = tester.getRect(_pill(index));
          expect(pill.width, closeTo(equalWidth, .1));
          expect(_fullyVisible(pill, viewport), isTrue);
          _expectReadable(tester, index);
        }
        final last = tester.getRect(_pill(fixture.count - 1));
        expect(last.right, closeTo(viewport.right, .1));
        final firstBefore = tester.getRect(_pill(0));
        await tester.drag(_scroll, const Offset(-200, 0));
        await tester.pumpAndSettle();
        expect(tester.getRect(_pill(0)), firstBefore);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('unequal natural widths that fit still share the row equally', (
    tester,
  ) async {
    final entries = [_timer(0), _timer(1, label: 'Simmer gently')];
    await _mount(tester, screenWidth: 390, rowWidth: 356, entries: entries);
    final natural = [_naturalWidth(tester, 0), _naturalWidth(tester, 1)];
    expect(natural[1], greaterThan(natural[0]));
    final available = natural[0] + natural[1] + 10;
    final controlsWidth =
        tester.getSize(find.byKey(const Key('timer-pill-row'))).width -
        tester.getSize(_scroll).width;
    await _mount(
      tester,
      screenWidth: 390,
      rowWidth: available + controlsWidth,
      entries: entries,
    );
    final viewport = tester.getRect(_scroll);
    final first = tester.getRect(_pill(0));
    final second = tester.getRect(_pill(1));
    expect(first.width, closeTo(second.width, .1));
    expect(first.width, closeTo((viewport.width - 8) / 2, .1));
    expect(_fullyVisible(first, viewport), isTrue);
    expect(_fullyVisible(second, viewport), isTrue);
    expect(second.right, closeTo(viewport.right, .1));
    await tester.drag(_scroll, const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(tester.getRect(_pill(0)), first);
    expect(tester.getRect(_pill(1)), second);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'overflow follows each capped label and countdown natural width',
    (tester) async {
      await _mount(
        tester,
        screenWidth: 390,
        rowWidth: 356,
        entries: [
          _timer(0),
          _timer(1, label: 'Simmer gently'),
          _timer(2, label: 'Roast until the vegetables are golden'),
          _timer(3, length: const Duration(hours: 12)),
        ],
      );
      final viewport = tester.getRect(_scroll);
      final widths = [
        for (var index = 0; index < 4; index++)
          _naturalWidth(
            tester,
            index,
            clock: index == 3 ? '88:88:88' : '88:88',
          ),
      ];
      expect(widths[1], greaterThan(widths[0]));
      expect(widths[2], greaterThan(widths[0]));
      expect(widths[3], greaterThan(widths[0]));
      final naturalThirdLeft = widths[0] + widths[1] + 16;
      expect(viewport.width - naturalThirdLeft, greaterThanOrEqualTo(16));
      for (var index = 0; index < 4; index++) {
        expect(tester.getSize(_pill(index)).width, closeTo(widths[index], .1));
      }
      expect(
        find.descendant(of: _pill(2), matching: find.text('Roast until t…')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final naturalPeek in [-4.0, 0.0, 4.0, 12.0, 16.0, 40.0]) {
    testWidgets(
      'natural $naturalPeek dp next glimpse only narrows when needed',
      (tester) async {
        final entries = [
          _timer(0, label: 'Warming broth'),
          _timer(1, label: 'Simmer gently'),
          _timer(2, label: 'Roast slowly'),
          _timer(3),
        ];
        await _mount(tester, screenWidth: 800, rowWidth: 600, entries: entries);
        final natural = [
          for (var index = 0; index < 4; index++) _naturalWidth(tester, index),
        ];
        final controlsWidth =
            tester.getSize(find.byKey(const Key('timer-pill-row'))).width -
            tester.getSize(_scroll).width;
        final available = natural[0] + natural[1] + 16 + naturalPeek;
        await _mount(
          tester,
          screenWidth: 800,
          rowWidth: available + controlsWidth,
          entries: entries,
        );
        final viewport = tester.getRect(_scroll);
        final first = tester.getRect(_pill(0));
        final second = tester.getRect(_pill(1));
        final third = tester.getRect(_pill(2));
        expect(_fullyVisible(first, viewport), isTrue);
        expect(_fullyVisible(second, viewport), isTrue);
        expect(third.right, greaterThan(viewport.right));
        expect(viewport.right - third.left, greaterThanOrEqualTo(16 - .1));
        var totalNarrowing = 0.0;
        for (var index = 0; index < 4; index++) {
          final width = tester.getSize(_pill(index)).width;
          expect(width, lessThanOrEqualTo(natural[index] + .1));
          expect(width, greaterThanOrEqualTo(48));
          totalNarrowing += natural[index] - width;
          if (naturalPeek >= 16 || index >= 2) {
            expect(width, closeTo(natural[index], .1));
          }
        }
        if (naturalPeek < 16) {
          expect(totalNarrowing, closeTo(16 - naturalPeek, .1));
          expect(totalNarrowing, lessThanOrEqualTo(24));
        } else {
          expect(totalNarrowing, closeTo(0, .1));
          _expectReadable(tester, 0);
          _expectReadable(tester, 1);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'removing timers while scrolled restores fitting pills and then the empty row',
    (tester) async {
      final timers = await _mount(tester, screenWidth: 390, rowWidth: 356);
      final addBefore = tester.getRect(_add);
      await tester.drag(_scroll, const Offset(-2000, 0));
      await tester.pumpAndSettle();
      await timers.cancel('3');
      await timers.cancel('2');
      await tester.pumpAndSettle();
      final viewport = tester.getRect(_scroll);
      expect(_fullyVisible(tester.getRect(_pill(0)), viewport), isTrue);
      expect(_fullyVisible(tester.getRect(_pill(1)), viewport), isTrue);
      expect(tester.getSize(_pill(0)).width, tester.getSize(_pill(1)).width);
      expect(tester.getRect(_add), addBefore);
      await timers.cancel('1');
      await tester.pumpAndSettle();
      expect(tester.getRect(_pill(0)), viewport);
      await timers.cancel('0');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('timer-pill-row')), findsNothing);
      expect(_scroll, findsNothing);
      expect(_add, findsNothing);
      expect(tester.getSize(find.byType(TimerPillRow)).height, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
