import 'dart:io';
import 'dart:ui' show BoxHeightStyle, ImageByteFormat;

import 'package:cookdex/cook_controller.dart';
import 'package:cookdex/cook_durations.dart';
import 'package:cookdex/kitchen_timers.dart';
import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/recipe_store.dart';
import 'package:cookdex/src/rust/api.dart';
import 'package:cookdex/ui/recipe_detail.dart';
import 'package:cookdex/ui/theme.dart';
import 'package:cookdex/ui/timer_step_hit_region.dart';
import 'package:cookdex/ui/timer_widgets.dart';
import 'package:cookdex/ui/window_size.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';

import 'recipe_store_test.dart' show FakeRepository;

const _threeLines = 'Heat for 3 minutes.\nStir gently.\nServe warm.';
const _recipeId = 'timer-line-fixture';
var _fontLoaded = false;

Recipe _recipe(List<String> steps) => Recipe(
  id: _recipeId,
  favorite: false,
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
  revision: 1,
  fields: RecipeFields(
    title: 'Vegetable broth',
    description: '',
    servings: '2',
    prepTime: '',
    cookTime: '',
    totalTime: '',
    source: '',
    tags: const [],
    notes: '',
    ingredients: const [
      Ingredient(
        amount: Amount.rational(numerator: 2, denominator: 1),
        unit: 'cups',
        name: 'vegetable stock',
        prepNote: '',
        optional: false,
        section: '',
      ),
    ],
    steps: steps,
  ),
);

class _Repository extends FakeRepository {
  _Repository(List<String> steps) : super([_recipe(steps)]);

  @override
  Future<List<String>> ingredientAmounts(List<Ingredient> ingredients) async =>
      List.filled(ingredients.length, '2');
}

// Shared with the focused, opt-in before/after screenshot harness.
class TimerChipLineRig {
  TimerChipLineRig(this.tester);
  final WidgetTester tester;
  late final RecipeStore store;
  late final LocalPreferences preferences;
  late final CookController cook;
  late final KitchenTimers timers;

  Future<void> mount({
    bool light = false,
    double systemScale = 1,
    double recipeScale = 1,
    double width = 390,
    double height = 844,
    Key? captureKey,
    bool showControls = false,
    bool stepTimers = true,
    List<CookDurationSpan> Function(String) durationParser = parseCookDurations,
    List<KitchenTimer> initialTimers = const [],
    List<String> steps = const [_threeLines, 'Finish the dish.'],
  }) async {
    if (!_fontLoaded) {
      await tester.runAsync(() async {
        final loader = FontLoader('TimerChipLineTest');
        loader.addFont(rootBundle.load('assets/fonts/NotoSans-Medium.ttf'));
        await loader.load();
      });
      _fontLoaded = true;
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    addTearDown(tester.view.reset);
    preferences = LocalPreferences.memory();
    preferences.setStepTimers(stepTimers);
    store = RecipeStore(_Repository(steps), preferences);
    cook = CookController(preferences: preferences, setWake: (_) async {});
    timers = KitchenTimers.memory(
      automatic: false,
      clock: () => DateTime.utc(2026, 1, 1, 12),
      initialTimers: initialTimers,
    );
    await store.initialize();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      cook.dispose();
      timers.dispose();
      store.dispose();
      preferences.dispose();
    });
    final theme = cookdexTheme(
      colors: light ? cookdexLightColors : cookdexColors,
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: captureKey,
        child: MaterialApp(
          theme: theme.copyWith(
            platform: TargetPlatform.android,
            textTheme: theme.textTheme.apply(fontFamily: 'TimerChipLineTest'),
          ),
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, height),
              textScaler: TextScaler.linear(systemScale),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: RecipeTextScale(
                factor: recipeScale,
                child: RecipeDetail(
                  store: store,
                  recipeId: _recipeId,
                  cook: cook,
                  timers: timers,
                  durationParser: durationParser,
                  showControls: showControls,
                  onBack: () {},
                  onActions: () {},
                  onEdit: () {},
                  onSource: (_) async {},
                  onAddToShopping: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder paragraph(String anchor) => find.byWidgetPredicate(
    (widget) =>
        widget is RichText && widget.text.toPlainText().contains(anchor),
  );

  Finder chip(String label) => find.byWidgetPredicate(
    (widget) => widget is TimerDurationChip && widget.label == label,
  );

  Finder target(String label) => find.descendant(
    of: chip(label),
    matching: find.byType(TimerChipHitTarget),
  );

  Finder visual(String label) =>
      find.descendant(of: chip(label), matching: find.byType(TimerChipVisual));

  // A chip keeps its line-sized layout slot when an adjoining painted edge is
  // inset. Capture and compare the actual paint, not merely RenderBox.size.
  Rect visualRect(String label) {
    final render = tester.renderObject<RenderTimerChipVisual>(visual(label));
    return MatrixUtils.transformRect(
      render.getTransformTo(null),
      render.visualBounds,
    );
  }

  Future<void> reveal(Finder finder) async {
    expect(finder, findsOneWidget);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  Future<void> enterCook() async {
    final button = find.byKey(const Key('cook-toggle'));
    expect(button.hitTestable(), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(cook.active, isTrue);
  }

  Future<void> closeSheet() async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TimersSheet), findsNothing);
  }
}

Rect _selection(
  RenderParagraph paragraph,
  String text, {
  BoxHeightStyle heightStyle = BoxHeightStyle.max,
}) {
  final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
  final start = plain.indexOf(text);
  expect(start, greaterThanOrEqualTo(0));
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: start + text.length),
    boxHeightStyle: heightStyle,
  );
  expect(
    boxes,
    hasLength(1),
    reason: 'The selected anchor must stay on one line.',
  );
  return boxes.single.toRect();
}

typedef _LineGeometry = ({
  double height,
  double baseline,
  double numberOffset,
  List<Rect> lines,
});

_LineGeometry _geometry(
  TimerChipLineRig rig, {
  List<String> anchors = const ['Heat for', 'Stir gently.', 'Serve warm.'],
}) {
  final finder = rig.paragraph(anchors.first);
  final paragraph = rig.tester.renderObject<RenderParagraph>(finder);
  final lines = [for (final anchor in anchors) _selection(paragraph, anchor)];
  final region = find.ancestor(
    of: finder,
    matching: find.byType(TimerStepHitRegion),
  );
  final number = find.descendant(of: region, matching: find.text('1'));
  final numberText = find.descendant(
    of: number,
    matching: find.byType(RichText),
  );
  final numberParagraph = rig.tester.renderObject<RenderParagraph>(numberText);
  final baseline = paragraph.getDryBaseline(
    paragraph.constraints,
    TextBaseline.alphabetic,
  )!;
  final numberBaseline = numberParagraph.getDryBaseline(
    numberParagraph.constraints,
    TextBaseline.alphabetic,
  )!;
  final numberOffset =
      numberParagraph.localToGlobal(Offset(0, numberBaseline)).dy -
      paragraph.localToGlobal(Offset(0, baseline)).dy;
  return (
    height: paragraph.size.height,
    baseline: baseline,
    numberOffset: numberOffset,
    lines: lines,
  );
}

void _expectSameGeometry(_LineGeometry cooking, _LineGeometry reading) {
  expect(cooking.height, closeTo(reading.height, .1));
  expect(cooking.baseline, closeTo(reading.baseline, .1));
  expect(cooking.numberOffset, closeTo(reading.numberOffset, .1));
  expect(cooking.lines, hasLength(reading.lines.length));
  for (var line = 0; line < reading.lines.length; line++) {
    expect(cooking.lines[line].top, closeTo(reading.lines[line].top, .1));
    expect(cooking.lines[line].bottom, closeTo(reading.lines[line].bottom, .1));
  }
}

Rect _inParagraph(RenderParagraph paragraph, Rect global) => Rect.fromPoints(
  paragraph.globalToLocal(global.topLeft),
  paragraph.globalToLocal(global.bottomRight),
);

void _expectInsideLine(Rect visual, Rect line) {
  expect(visual.top, greaterThanOrEqualTo(line.top - .1));
  expect(visual.bottom, lessThanOrEqualTo(line.bottom + .1));
}

void _expectClearOfPlainGlyphs(
  RenderParagraph paragraph,
  Rect visual,
  Iterable<String> anchors,
) {
  for (final anchor in anchors) {
    final glyphs = _selection(
      paragraph,
      anchor,
      heightStyle: BoxHeightStyle.tight,
    );
    expect(
      visual.overlaps(glyphs),
      isFalse,
      reason: 'The chip must not paint across the letters in "$anchor".',
    );
  }
}

KitchenTimer _fixtureTimer({required int minutes, required bool done}) =>
    KitchenTimer(
      id: 'fixture-$minutes',
      label: 'Step 1',
      recipeId: _recipeId,
      recipeName: 'Vegetable broth',
      length: Duration(minutes: minutes),
      sourceDuration: Duration(minutes: minutes),
      state: done ? KitchenTimerState.done : KitchenTimerState.running,
      deadline: done
          ? null
          : DateTime.utc(2026, 1, 1, 12).add(Duration(minutes: minutes)),
      doneAt: done ? DateTime.utc(2026, 1, 1, 11, 59, 51) : null,
      ringUntil: null,
      stepIndex: 0,
      timeIndex: minutes == 3 ? 0 : 1,
      sourceText: '$minutes minutes',
    );

void main() {
  for (final light in [false, true]) {
    testWidgets(
      'Step timers off uses reading text without parsing ${light ? 'light' : 'dark'}',
      (tester) async {
        var parserCalls = 0;
        final rig = TimerChipLineRig(tester);
        await rig.mount(
          light: light,
          stepTimers: false,
          durationParser: (text) {
            parserCalls++;
            return parseCookDurations(text);
          },
        );
        await rig.reveal(rig.paragraph('Heat for'));
        final reading = tester.widget<RichText>(rig.paragraph('Heat for')).text;
        final readingSize = tester.getSize(rig.paragraph('Heat for'));
        expect(parserCalls, 0);
        await rig.enterCook();
        await rig.reveal(rig.paragraph('Heat for'));
        expect(
          tester
              .widget<RichText>(rig.paragraph('Heat for'))
              .text
              .compareTo(reading),
          RenderComparison.identical,
        );
        expect(tester.getSize(rig.paragraph('Heat for')), readingSize);
        expect(find.byType(TimerDurationChip), findsNothing);
        expect(find.byType(TimerChipHitTarget), findsNothing);
        expect(parserCalls, 0);
        await tester.tap(rig.paragraph('Heat for'));
        await tester.pumpAndSettle();
        expect(rig.timers.timers, isEmpty);
        expect(parserCalls, 0);

        rig.preferences.setStepTimers(true);
        await tester.pumpAndSettle();
        expect(parserCalls, greaterThan(0));
        await rig.reveal(rig.chip('3 minutes'));
        await tester.tap(rig.chip('3 minutes'));
        await tester.pumpAndSettle();
        final timer = rig.timers.timers.single;
        final callsBeforeDisabling = parserCalls;
        rig.preferences.setStepTimers(false);
        await tester.pumpAndSettle();
        rig.cook.next();
        await tester.pumpAndSettle();
        expect(find.byType(TimerDurationChip), findsNothing);
        expect(find.byType(TimerChipHitTarget), findsNothing);
        expect(parserCalls, callsBeforeDisabling);
        expect(rig.timers.byId(timer.id), same(timer));
        expect(timer.state, KitchenTimerState.running);
        expect(tester.takeException(), isNull);
      },
    );
  }
  for (final light in [false, true]) {
    for (final profile in [
      (name: 'default', system: 1.0, recipe: 1.0, width: 390.0),
      (name: '150% and Large', system: 1.5, recipe: 1.15, width: 390.0),
      // A wider compact viewport keeps the prescribed explicit lines fixed at
      // maximum scale, isolating line height from legitimate horizontal wraps.
      (name: '200% and Large', system: 2.0, recipe: 1.15, width: 520.0),
    ]) {
      testWidgets(
        'inline time preserves plain line and number geometry ${profile.name} ${light ? 'light' : 'dark'}',
        (tester) async {
          final rig = TimerChipLineRig(tester);
          await rig.mount(
            light: light,
            systemScale: profile.system,
            recipeScale: profile.recipe,
            width: profile.width,
          );
          await rig.reveal(rig.paragraph('Heat for'));
          expect(find.byType(TimerDurationChip), findsNothing);
          final reading = _geometry(rig);
          await rig.enterCook();
          await rig.reveal(rig.paragraph('Heat for'));
          final cooking = _geometry(rig);
          _expectSameGeometry(cooking, reading);
          final paragraph = tester.renderObject<RenderParagraph>(
            rig.paragraph('Heat for'),
          );
          final visual = rig.visualRect('3 minutes');
          final localVisual = _inParagraph(paragraph, visual);
          _expectInsideLine(localVisual, reading.lines.first);
          expect(localVisual.height, closeTo(reading.lines.first.height, .1));
          _expectClearOfPlainGlyphs(paragraph, localVisual, [
            'Stir gently.',
            'Serve warm.',
          ]);
          final scale = profile.system * profile.recipe;
          final icon = tester.getRect(
            find.descendant(
              of: rig.visual('3 minutes'),
              matching: find.byType(Icon),
            ),
          );
          final label = tester.getRect(
            find.descendant(
              of: rig.visual('3 minutes'),
              matching: find.text('3 minutes'),
            ),
          );
          expect(icon.left - visual.left, closeTo(8 * scale, .1));
          expect(visual.right - label.right, closeTo(8 * scale, .1));
          expect(label.center.dy, closeTo(visual.center.dy, .1));
          final target = tester.getRect(rig.target('3 minutes'));
          expect(target.width, greaterThanOrEqualTo(48));
          expect(target.height, greaterThanOrEqualTo(48));
          expect(tester.takeException(), isNull);
        },
      );

      // The owner stopped additional large-text stress scenarios. Keep the
      // pre-existing baseline/accessibility cases above, and target new cases
      // at ordinary phone sizes.
      if (profile.system != 1) continue;

      testWidgets(
        'adjoining chip paint stays in its lines and clears surrounding glyphs ${profile.name} ${light ? 'light' : 'dark'}',
        (tester) async {
          const anchors = [
            'Gently whisk.',
            'Heat',
            'Rest',
            'Cool',
            'Whisk lightly.',
          ];
          final rig = TimerChipLineRig(tester);
          await rig.mount(
            light: light,
            systemScale: profile.system,
            recipeScale: profile.recipe,
            width: profile.width,
            initialTimers: [
              _fixtureTimer(minutes: 3, done: false),
              _fixtureTimer(minutes: 5, done: true),
            ],
            steps: const [
              'Gently whisk.\nHeat 3 minutes.\nRest 5 minutes.\nCool 7 minutes.\nWhisk lightly.',
              'Finish the dish.',
            ],
          );
          await rig.reveal(rig.paragraph(anchors.first));
          final reading = _geometry(rig, anchors: anchors);
          await rig.enterCook();
          await rig.reveal(rig.paragraph(anchors.first));
          _expectSameGeometry(_geometry(rig, anchors: anchors), reading);
          final paragraph = tester.renderObject<RenderParagraph>(
            rig.paragraph(anchors.first),
          );
          final labels = ['3 minutes', '5 minutes', '7 minutes'];
          final slots = [
            for (final label in labels) tester.getRect(rig.visual(label)),
          ];
          final visuals = [for (final label in labels) rig.visualRect(label)];
          expect(
            tester.widget<TimerDurationChip>(rig.chip(labels[0])).timer?.state,
            KitchenTimerState.running,
          );
          expect(
            tester.widget<TimerDurationChip>(rig.chip(labels[1])).timer?.state,
            KitchenTimerState.done,
          );
          expect(
            tester.widget<TimerDurationChip>(rig.chip(labels[2])).timer,
            isNull,
          );
          final scale = profile.system * profile.recipe;
          for (var index = 0; index < labels.length; index++) {
            final local = _inParagraph(paragraph, visuals[index]);
            _expectInsideLine(local, reading.lines[index + 1]);
            _expectClearOfPlainGlyphs(paragraph, local, anchors);
            final target = tester.getRect(rig.target(labels[index]));
            expect(target.width, greaterThanOrEqualTo(48));
            expect(target.height, greaterThanOrEqualTo(48));
            final text = tester.getRect(
              find.descendant(
                of: rig.visual(labels[index]),
                matching: find.text(labels[index]),
              ),
            );
            expect(text.center.dy, closeTo(visuals[index].center.dy, .1));
            expect(text.top, greaterThanOrEqualTo(visuals[index].top - .1));
            expect(text.bottom, lessThanOrEqualTo(visuals[index].bottom + .1));
          }
          // The two outer edges have no adjoining chip and stay untrimmed.
          expect(visuals.first.top, closeTo(slots.first.top, .1));
          expect(visuals.last.bottom, closeTo(slots.last.bottom, .1));
          for (var index = 0; index < labels.length - 1; index++) {
            final upper = slots[index];
            final lower = slots[index + 1];
            expect(upper.right, greaterThan(lower.left));
            expect(lower.right, greaterThan(upper.left));
            final originalGap = lower.top - upper.bottom;
            final paintedGap = visuals[index + 1].top - visuals[index].bottom;
            if (originalGap.abs() < .01) {
              expect(paintedGap, closeTo(2 * scale, .1));
              expect(upper.bottom - visuals[index].bottom, closeTo(scale, .1));
              expect(visuals[index + 1].top - lower.top, closeTo(scale, .1));
            } else {
              expect(originalGap, greaterThan(0));
              expect(paintedGap, closeTo(originalGap, .1));
              expect(upper.bottom, closeTo(visuals[index].bottom, .1));
              expect(lower.top, closeTo(visuals[index + 1].top, .1));
            }
          }
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'adjacent lines with horizontally separate chips keep full paint height ${profile.name} ${light ? 'light' : 'dark'}',
        (tester) async {
          const anchors = ['then go.', 'Whisk well'];
          final rig = TimerChipLineRig(tester);
          await rig.mount(
            light: light,
            systemScale: profile.system,
            recipeScale: profile.recipe,
            width: profile.width,
            steps: const [
              '1 min, then go.\nWhisk well 2 min.',
              'Finish the dish.',
            ],
          );
          await rig.reveal(rig.paragraph(anchors.first));
          final reading = _geometry(rig, anchors: anchors);
          await rig.enterCook();
          await rig.reveal(rig.paragraph(anchors.first));
          _expectSameGeometry(_geometry(rig, anchors: anchors), reading);
          final paragraph = tester.renderObject<RenderParagraph>(
            rig.paragraph(anchors.first),
          );
          final first = rig.visualRect('1 min');
          final second = rig.visualRect('2 min');
          expect(first.right, lessThan(second.left));
          for (final (index, label) in ['1 min', '2 min'].indexed) {
            final visual = rig.visualRect(label);
            final slot = tester.getRect(rig.visual(label));
            expect(visual.top, closeTo(slot.top, .1));
            expect(visual.bottom, closeTo(slot.bottom, .1));
            final local = _inParagraph(paragraph, visual);
            _expectInsideLine(local, reading.lines[index]);
            expect(local.height, closeTo(reading.lines[index].height, .1));
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'a wrapping duration keeps its comma and accessible source words',
    (tester) async {
      const source =
          'Soften the onion in olive oil for 3 minutes, stirring gently.';
      final rig = TimerChipLineRig(tester);
      await rig.mount(steps: const [source, 'Finish the dish.']);
      await rig.enterCook();
      await rig.reveal(rig.chip('3 minutes'));
      final paragraph = tester.renderObject<RenderParagraph>(
        rig.paragraph('Soften'),
      );
      final comma = tester.getRect(
        find.byKey(const ValueKey('timer-punctuation-0-0')),
      );
      final chip = rig.visualRect('3 minutes');
      expect(comma.center.dy, closeTo(chip.center.dy, .1));
      expect(comma.left, greaterThanOrEqualTo(chip.right - .1));
      final accessible = paragraph.text.toPlainText(
        includeSemanticsLabels: true,
      );
      expect(accessible.replaceFirst('\uFFFC', '3 minutes,'), source);
      expect(find.text(','), findsOneWidget);
      expect(accessible, isNot(contains('\u2060')));
      rig.cook.selectStep(1);
      await tester.pumpAndSettle();
      final punctuation = find.byKey(const ValueKey('timer-punctuation-0-0'));
      expect(
        tester.widget<Text>(punctuation).style!.color,
        Theme.of(tester.element(punctuation)).colorScheme.onSurfaceVariant,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final profile in [
    (name: 'default', scale: 1.0, recipe: 1.0, width: 320.0, file: '1'),
  ]) {
    testWidgets('long duration retains every word on one line ${profile.name}', (
      tester,
    ) async {
      const label = 'one hour and half a minute';
      final output = Platform.environment['TIMERS_LONG_OUTPUT'];
      final frame = GlobalKey();
      final rig = TimerChipLineRig(tester);
      await rig.mount(
        systemScale: profile.scale,
        recipeScale: profile.recipe,
        width: profile.width,
        captureKey: frame,
        steps: const ['Wait one hour and half a minute.', 'Finish the dish.'],
      );
      await rig.enterCook();
      await rig.reveal(rig.chip(label));

      // Preserve the visible failing state before any geometry assertion. Main
      // owns the opt-in before/after runs and chooses a fresh output directory.
      if (output != null) {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(frame),
        );
        await tester.runAsync(() async {
          await Directory(output).create(recursive: true);
          final file = File('$output/dark-scale-${profile.file}.png');
          expect(
            await file.exists(),
            isFalse,
            reason: 'Keep every capture attempt.',
          );
          final image = await boundary.toImage();
          try {
            final data = await image.toByteData(format: ImageByteFormat.png);
            await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);
          } finally {
            image.dispose();
          }
        });
      }

      final textFinder = find.descendant(
        of: rig.visual(label),
        matching: find.text(label),
      );
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(of: textFinder, matching: find.byType(RichText)),
      );
      final lastWord = text.getBoxesForSelection(
        TextSelection(
          baseOffset: label.lastIndexOf('minute'),
          extentOffset: label.length,
        ),
        boxHeightStyle: BoxHeightStyle.max,
      );
      expect(lastWord, hasLength(1));
      final last = lastWord.single.toRect();
      expect(last.left, greaterThanOrEqualTo(-.1));
      expect(last.top, greaterThanOrEqualTo(-.1));
      expect(last.right, lessThanOrEqualTo(text.size.width + .2));
      expect(
        last.bottom,
        lessThanOrEqualTo(text.size.height + .1),
        reason: 'The final word must be inside the laid-out text, not below a clipped line.',
      );
      final fullSelection = TextSelection(
        baseOffset: 0,
        extentOffset: label.length,
      );
      final lines = text.getBoxesForSelection(
        fullSelection,
        boxHeightStyle: BoxHeightStyle.max,
      );
      expect(
        lines,
        hasLength(1),
        reason: 'Every duration word must share one line.',
      );
      final visual = rig.visualRect(label);
      final period = tester.getRect(
        find.byKey(const ValueKey('timer-punctuation-0-0')),
      );
      expect(period.center.dy, closeTo(visual.center.dy, .1));
      expect(period.left, greaterThanOrEqualTo(visual.right - .1));
      // Tight glyph bounds catch ink escaping even when the layout line fits.
      for (final box in text.getBoxesForSelection(
        fullSelection,
        boxHeightStyle: BoxHeightStyle.tight,
      )) {
        final glyphs = MatrixUtils.transformRect(
          text.getTransformTo(null),
          box.toRect(),
        );
        expect(glyphs.left, greaterThanOrEqualTo(visual.left - .1));
        expect(glyphs.top, greaterThanOrEqualTo(visual.top - .1));
        expect(glyphs.right, lessThanOrEqualTo(visual.right + .1));
        expect(glyphs.bottom, lessThanOrEqualTo(visual.bottom + .1));
      }
      expect(visual.height, closeTo(20 * profile.scale * profile.recipe, .1));
      final target = tester.getRect(rig.target(label));
      expect(target.width, greaterThanOrEqualTo(48));
      expect(target.height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'reflow clears and restores trims on the same chip render objects',
    (tester) async {
      final rig = TimerChipLineRig(tester);
      await rig.mount();
      final width = ValueNotifier<double>(125);
      addTearDown(width.dispose);
      const style = TextStyle(
        fontFamily: 'TimerChipLineTest',
        fontSize: 14,
        height: 20 / 14,
      );
      // Wrap gives exact 20 dp rows, isolating trim invalidation from glyph
      // leading. Real recipe paragraph metrics are covered above.
      final paragraph = TimerStepHitRegion(
        child: Wrap(
          children: [
            for (final minutes in [3, 5])
              TimerDurationChip(
                label: '$minutes minutes',
                timers: rig.timers,
                duration: Duration(minutes: minutes),
                onTap: () {},
                style: style,
                inlineHeight: 20,
                inlineBaseline: 15,
              ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: cookdexTheme(),
          home: Scaffold(
            body: Center(
              child: ValueListenableBuilder<double>(
                valueListenable: width,
                child: paragraph,
                builder: (_, value, child) =>
                    SizedBox(width: value, child: child),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final firstRender = tester.renderObject<RenderTimerChipVisual>(
        rig.visual('3 minutes'),
      );
      final secondRender = tester.renderObject<RenderTimerChipVisual>(
        rig.visual('5 minutes'),
      );
      void expectTouchingTrims() {
        final firstSlot = tester.getRect(rig.visual('3 minutes'));
        final secondSlot = tester.getRect(rig.visual('5 minutes'));
        expect(
          secondSlot.top - firstSlot.bottom,
          closeTo(0, .001),
          reason: 'The reflow fixture must make the untrimmed edges touch.',
        );
        expect(firstSlot.right, greaterThan(secondSlot.left));
        expect(
          firstSlot.bottom - rig.visualRect('3 minutes').bottom,
          closeTo(1, .1),
        );
        expect(
          rig.visualRect('5 minutes').top - secondSlot.top,
          closeTo(1, .1),
        );
        expect(
          rig.visualRect('5 minutes').top - rig.visualRect('3 minutes').bottom,
          closeTo(2, .1),
        );
      }

      expectTouchingTrims();
      width.value = 280;
      await tester.pumpAndSettle();
      expect(
        tester.renderObject<RenderTimerChipVisual>(rig.visual('3 minutes')),
        same(firstRender),
      );
      expect(
        tester.renderObject<RenderTimerChipVisual>(rig.visual('5 minutes')),
        same(secondRender),
      );
      expect(
        tester.getRect(rig.visual('3 minutes')).center.dy,
        closeTo(tester.getRect(rig.visual('5 minutes')).center.dy, .1),
      );
      for (final label in ['3 minutes', '5 minutes']) {
        final slot = tester.getRect(rig.visual(label));
        final paint = rig.visualRect(label);
        expect(paint.top, closeTo(slot.top, .1));
        expect(paint.bottom, closeTo(slot.bottom, .1));
      }
      width.value = 125;
      await tester.pumpAndSettle();
      expectTouchingTrims();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Cook off and on removes stale targets and routes to fresh chips',
    (tester) async {
      final rig = TimerChipLineRig(tester);
      await rig.mount(
        steps: const [
          'Heat for 3 minutes.\nHeat for 5 minutes.\nServe warm.',
          'Finish the dish.',
        ],
      );
      await rig.enterCook();
      await rig.reveal(rig.chip('3 minutes'));
      final oldTarget = tester.renderObject(rig.target('3 minutes'));
      final oldBounds = tester.getRect(rig.target('3 minutes'));
      rig.cook.toggle();
      await tester.pumpAndSettle();
      expect(rig.cook.active, isFalse);
      expect(find.byType(TimerDurationChip), findsNothing);
      expect(find.byType(TimerChipHitTarget), findsNothing);
      final plain = tester.renderObject<RenderParagraph>(
        rig.paragraph('Heat for'),
      );
      final point = plain.localToGlobal(_selection(plain, '3 minutes').center);
      expect(oldBounds.contains(point), isTrue);
      await tester.tapAt(point);
      await tester.pumpAndSettle();
      expect(rig.timers.timers, isEmpty);
      expect(find.byType(TimersSheet), findsNothing);
      expect(tester.takeException(), isNull);

      rig.cook.toggle();
      await tester.pumpAndSettle();
      await rig.reveal(rig.chip('5 minutes'));
      expect(
        tester.renderObject(rig.target('3 minutes')),
        isNot(same(oldTarget)),
      );
      final visual = rig.visualRect('5 minutes');
      final freshTarget = tester.getRect(rig.target('5 minutes'));
      final outsidePaint = visual.center + const Offset(0, 23);
      expect(freshTarget.contains(outsidePaint), isTrue);
      expect(visual.contains(outsidePaint), isFalse);
      await tester.tapAt(outsidePaint);
      await tester.pumpAndSettle();
      expect(rig.timers.timers, hasLength(1));
      expect(
        rig.timers.timers.single.sourceDuration,
        const Duration(minutes: 5),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an active inline timer responds 23dp above and below its visual center',
    (tester) async {
      final rig = TimerChipLineRig(tester);
      await rig.mount();
      await rig.enterCook();
      await rig.reveal(rig.chip('3 minutes'));
      await tester.tap(rig.chip('3 minutes'));
      await tester.pumpAndSettle();
      final timerId = rig.timers.timers.single.id;
      for (final offset in [-23.0, 23.0]) {
        await rig.reveal(rig.chip('3 minutes'));
        final visual = rig.visualRect('3 minutes');
        final target = tester.getRect(rig.target('3 minutes'));
        final point = visual.center + Offset(0, offset);
        expect(target.height, greaterThanOrEqualTo(48));
        expect(target.contains(point), isTrue);
        expect(visual.contains(point), isFalse);
        await tester.tapAt(point);
        await tester.pumpAndSettle();
        expect(find.byType(TimersSheet), findsOneWidget);
        expect(
          find.byKey(Key('timer-card-$timerId')).hitTestable(),
          findsOneWidget,
        );
        expect(rig.timers.timers, hasLength(1));
        await rig.closeSheet();
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'plain step text outside the inline target still selects that step',
    (tester) async {
      final rig = TimerChipLineRig(tester);
      await rig.mount();
      await rig.enterCook();
      rig.cook.selectStep(1);
      await tester.pumpAndSettle();
      await rig.reveal(rig.paragraph('Heat for'));
      final paragraph = tester.renderObject<RenderParagraph>(
        rig.paragraph('Heat for'),
      );
      final point = paragraph.localToGlobal(
        _selection(paragraph, 'Heat for').center,
      );
      expect(tester.getRect(rig.target('3 minutes')).contains(point), isFalse);
      await tester.tapAt(point);
      await tester.pumpAndSettle();
      expect(rig.cook.step, 0);
      expect(rig.timers.timers, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'overlapping targets on adjacent lines choose the nearer duration',
    (tester) async {
      final rig = TimerChipLineRig(tester);
      await rig.mount(
        steps: const [
          'Heat for 3 minutes.\nHeat for 5 minutes.\nServe warm.',
          'Finish the dish.',
        ],
      );
      await rig.enterCook();
      await rig.reveal(rig.chip('3 minutes'));
      final first = tester.getRect(rig.target('3 minutes'));
      final second = tester.getRect(rig.target('5 minutes'));
      final overlap = first.intersect(second);
      expect(overlap.height, greaterThan(4));
      final above = overlap.center - const Offset(0, 1);
      final below = overlap.center + const Offset(0, 1);
      expect(
        (above - first.center).distance,
        lessThan((above - second.center).distance),
      );
      expect(
        (below - second.center).distance,
        lessThan((below - first.center).distance),
      );
      await tester.tapAt(above);
      await tester.pumpAndSettle();
      expect(
        rig.timers.timers.single.sourceDuration,
        const Duration(minutes: 3),
      );
      await rig.timers.stop(rig.timers.timers.single.id);
      await tester.pumpAndSettle();
      await tester.tapAt(below);
      await tester.pumpAndSettle();
      expect(
        rig.timers.timers.single.sourceDuration,
        const Duration(minutes: 5),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final fixture in [
    (text: 'Heat for 3 minutes.\nStir gently.', label: 'Step 2'),
    (text: 'Simmer: Heat for 3 minutes.\nStir gently.', label: 'Simmer'),
    (
      text: 'Wait 3 minutes, then stir: Continue gently.',
      label: 'Wait 3 minutes, then stir',
    ),
  ]) {
    testWidgets('a tapped recipe time uses its own ${fixture.label} label', (
      tester,
    ) async {
      final rig = TimerChipLineRig(tester);
      await rig.mount(steps: ['Gather the bowls.', fixture.text]);
      await rig.enterCook();
      rig.cook.selectStep(1);
      await tester.pumpAndSettle();
      await rig.reveal(rig.chip('3 minutes'));
      expect(rig.chip('3 minutes').hitTestable(), findsOneWidget);
      await tester.tap(rig.chip('3 minutes'));
      await tester.pumpAndSettle();
      expect(rig.timers.timers.single.label, fixture.label);
      expect(rig.timers.timers.single.stepIndex, 1);
      expect(rig.timers.timers.single.sourceText, '3 minutes');
      if (fixture.label == 'Wait 3 minutes, then stir') {
        final punctuation = tester.widget<Text>(
          find.byKey(const ValueKey('timer-punctuation-1-0')),
        );
        expect(punctuation.data, ',');
        expect(punctuation.style!.fontWeight, FontWeight.w700);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
