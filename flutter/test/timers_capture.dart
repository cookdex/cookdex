// Shared synthetic data and evidence writer for the opt-in timer UI checkpoint.
// Nothing here opens an application database or invokes a native timer service.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cookdex/kitchen_timers.dart';
import 'package:cookdex/ui/timer_widgets.dart';
import 'package:cookdex/ui/timer_step_hit_region.dart';
import 'package:cookdex/src/rust/api.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ingredient_section_screenshots_test.dart' show loadSectionCaptureFonts;
import 'recipe_store_test.dart' show FakeRepository;

const timerCaptureRecipeId = 'timer-supper';
const timerCaptureRecipeName = 'Lemon and herb rice';
const timerCaptureOtherId = 'timer-vegetables';
const timerCaptureOtherName = 'Roasted vegetables';
final timerCaptureNow = DateTime.utc(2026, 12, 3, 18);

const timerAndroidCoverage = <String>{
  'cook-chip-idle',
  'cook-chip-running',
  'cook-chip-done',
  'bar-zero',
  'bar-one',
  'bar-two',
  'bar-four-plus',
  'bar-paused',
  'bar-done',
  'sheet-running',
  'sheet-paused',
  'sheet-other-recipe',
  'notifications-off',
  'alarms-off',
  'new-timer-empty',
  'new-timer-five-minutes',
  'new-timer-over-24-hours',
  'done-plain',
  'done-range',
  'done-other-recipe',
  'reading-cook-countdown',
  'reading-cook-done',
  'menu-reading',
  'menu-cooking',
  'library-long-press-unchanged',
  'cancel-undo',
  'timer-cap-snackbar',
  'help-timers',
  'help-timer-controls',
  'help-timer-custom',
  'help-timer-android',
  'help-timer-windows',
  'help-timer-order',
};
const timerWindowsCoverage = <String>{
  'windows-sheet-footer',
  'windows-close-confirmation',
};

class TimerCaptureRepository extends FakeRepository {
  TimerCaptureRepository()
    : super([
        _recipe(timerCaptureRecipeId, timerCaptureRecipeName, const [
          'Soften the onion in olive oil for 3 minutes, stirring gently.',
          'Add the rice and stock. Cover and simmer for 15–20 minutes.',
          'Take off the heat and rest for 5 minutes. Fluff with a fork and serve.',
        ]),
        _recipe(timerCaptureOtherId, timerCaptureOtherName, const [
          'Toss the vegetables with olive oil and spread them on a tray.',
          'Roast for 25 minutes, turning halfway through.',
        ]),
      ]);

  static Recipe _recipe(String id, String title, List<String> steps) => Recipe(
    id: id,
    favorite: false,
    createdAt: '2026-01-01',
    updatedAt: '2026-01-01',
    revision: 1,
    fields: RecipeFields(
      title: title,
      description:
          'A simple supper with fresh herbs and a bright lemon finish.',
      servings: '4',
      prepTime: '10 min',
      cookTime: '25 min',
      totalTime: '35 min',
      source: '',
      notes: '',
      tags: const ['Dinner', 'Vegetarian'],
      ingredients: const [
        Ingredient(
          amount: Amount.rational(numerator: 1, denominator: 1),
          unit: '',
          name: 'onion',
          prepNote: 'finely chopped',
          optional: false,
          section: '',
        ),
        Ingredient(
          amount: Amount.rational(numerator: 1, denominator: 1),
          unit: 'tbsp',
          name: 'olive oil',
          prepNote: '',
          optional: false,
          section: '',
        ),
        Ingredient(
          amount: Amount.rational(numerator: 1, denominator: 1),
          unit: 'cup',
          name: 'rice',
          prepNote: '',
          optional: false,
          section: '',
        ),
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

  @override
  Future<List<String>> ingredientAmounts(List<Ingredient> ingredients) async =>
      ingredients
          .map((ingredient) => ingredient.name == 'vegetable stock' ? '2' : '1')
          .toList();
}

KitchenTimer timerCaptureItem({
  String id = 'onion',
  String label = 'Step 1',
  bool otherRecipe = false,
  KitchenTimerState state = KitchenTimerState.running,
  Duration length = const Duration(minutes: 3),
  Duration remaining = const Duration(minutes: 2, seconds: 51),
  int? stepIndex = 0,
  int? timeIndex = 0,
  String? sourceText = '3 minutes',
  Duration? rangeMaximum,
}) => KitchenTimer(
  id: id,
  label: label,
  recipeId: otherRecipe ? timerCaptureOtherId : timerCaptureRecipeId,
  recipeName: otherRecipe ? timerCaptureOtherName : timerCaptureRecipeName,
  length: length,
  sourceDuration: length,
  state: state,
  deadline: state == KitchenTimerState.running
      ? timerCaptureNow.add(remaining)
      : null,
  doneAt: state == KitchenTimerState.done
      ? timerCaptureNow.subtract(const Duration(seconds: 9))
      : null,
  // Completed fixtures are quiet: done dialogs are deliberately opened by the
  // fixture, rather than depending on the application's automatic alert queue.
  ringUntil: null,
  pausedRemaining: state == KitchenTimerState.paused
      ? remaining
      : Duration.zero,
  stepIndex: stepIndex,
  timeIndex: timeIndex,
  sourceText: sourceText,
  rangeMaximum: rangeMaximum,
);

Future<void> loadTimerCaptureFonts(
  WidgetTester tester, {
  required bool windows,
}) async {
  await loadSectionCaptureFonts(tester);
  await tester.runAsync(() async {
    final amounts = FontLoader('CookdexAmounts');
    amounts.addFont(rootBundle.load('assets/fonts/NotoSans-Medium.ttf'));
    await amounts.load();
    if (windows) {
      final font = FontLoader('Segoe UI');
      for (final file in ['segoeui.ttf', 'seguisb.ttf', 'segoeuib.ttf']) {
        font.addFont(
          File('${Platform.environment['WINDIR']}/Fonts/$file')
              .readAsBytes()
              .then(ByteData.sublistView),
        );
      }
      await font.load();
    }
  });
}

class TimerCaptureEvidence {
  TimerCaptureEvidence({
    required this.tester,
    required this.output,
    required this.profile,
    required this.size,
    required this.scale,
    required this.windows,
    required this.dark,
  });

  final WidgetTester tester;
  final String output, profile;
  final Size size;
  final double scale;
  final bool windows, dark;
  final frame = GlobalKey();
  final _records = <Map<String, Object?>>[];
  final _states = <String>{};
  final _coverage = <String>{};
  bool _started = false;

  String get prefix => '${dark ? 'dark' : 'light'}-$profile';
  File get _manifest => File('$output/$prefix-manifest.json');

  Future<void> begin() async {
    await tester.runAsync(() async {
      await Directory(output).create(recursive: true);
      expect(
        await _manifest.exists(),
        isFalse,
        reason:
            'Use a fresh timer output folder; retain every earlier attempt.',
      );
      expect(
        await Directory(output).list().any(
          (entity) => entity.uri.pathSegments.last.startsWith('$prefix-'),
        ),
        isFalse,
        reason: 'Prior captures for this profile must not be overwritten.',
      );
    });
    _started = true;
    await _writeManifest(complete: false);
  }

  static Map<String, double> _rect(Rect value) => {
    'left': value.left,
    'top': value.top,
    'width': value.width,
    'height': value.height,
  };

  Future<void> shot(
    String state, {
    required Iterable<String> covers,
    Iterable<Finder> visible = const [],
    Iterable<Finder> targets = const [],
    String? note,
  }) async {
    expect(_started, isTrue);
    await tester.pump();
    expect(tester.takeException(), isNull, reason: '$prefix-$state');
    expect(_states.add(state), isTrue, reason: 'Duplicate capture $state');
    final focuses = <Map<String, Object>>[];
    for (final finder in visible) {
      expect(finder, findsOneWidget, reason: '$state visible subject');
      final rect = tester.getRect(finder);
      expect(rect.left, greaterThanOrEqualTo(-.5), reason: '$state left');
      expect(rect.top, greaterThanOrEqualTo(-.5), reason: '$state top');
      expect(
        rect.right,
        lessThanOrEqualTo(size.width + .5),
        reason: '$state right',
      );
      expect(
        rect.bottom,
        lessThanOrEqualTo(size.height + .5),
        reason: '$state bottom',
      );
      expect(
        finder.hitTestable(),
        findsOneWidget,
        reason: '$state in viewport',
      );
      focuses.add({'finder': finder.toString(), ..._rect(rect)});
    }
    final checkedTargets = <Map<String, Object>>[];
    for (final finder in targets) {
      final hitTarget = finder.evaluate().single.widget is TimerDurationChip
          ? find.descendant(
              of: finder,
              matching: find.byType(TimerChipHitTarget),
            )
          : finder;
      expect(
        hitTarget.hitTestable(),
        findsOneWidget,
        reason: '$state timer action',
      );
      final rect = Rect.fromPoints(
        tester.getTopLeft(hitTarget),
        tester.getBottomRight(hitTarget),
      );
      expect(
        rect.width,
        greaterThanOrEqualTo(47.99),
        reason: '$state target width',
      );
      expect(
        rect.height,
        greaterThanOrEqualTo(47.99),
        reason: '$state target height',
      );
      checkedTargets.add({'finder': finder.toString(), ..._rect(rect)});
    }
    final visibleControls = <Map<String, Object>>[];
    for (final element
        in find
            .byWidgetPredicate(
              (widget) =>
                  widget is ButtonStyleButton ||
                  widget is IconButton ||
                  widget is TextField ||
                  widget is PopupMenuItem,
            )
            .hitTestable()
            .evaluate()) {
      final finder = find.byElementPredicate(
        (candidate) => identical(candidate, element),
      );
      visibleControls.add({
        'type': element.widget.runtimeType.toString(),
        'key': ?element.widget.key?.toString(),
        ..._rect(tester.getRect(finder)),
      });
    }
    final labels = <String>{};
    for (final element in find.byType(Text).hitTestable().evaluate()) {
      final text = element.widget as Text;
      final label = text.data ?? text.textSpan?.toPlainText() ?? '';
      if (label.isNotEmpty) labels.add(label);
    }
    final geometry = <Map<String, Object>>[];
    for (final key in ['recipe-toolbar', 'cook-controls-card', 'cook-toggle']) {
      final finder = find.byKey(Key(key));
      if (finder.evaluate().length == 1) {
        geometry.add({'key': key, ..._rect(tester.getRect(finder))});
      }
    }
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(frame),
    );
    expect(boundary.size, size);
    final filename = '$prefix-$state.png';
    await tester.runAsync(() async {
      final file = File('$output/$filename');
      expect(
        await file.exists(),
        isFalse,
        reason: 'Keep existing images and select a fresh output folder.',
      );
      final image = await boundary.toImage();
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
      } finally {
        image.dispose();
      }
    });
    final covered = covers.toList();
    _coverage.addAll(covered);
    _records.add({
      'state': state,
      'file': filename,
      'covers': covered,
      'visibleLabels': labels.toList(),
      'focus': focuses,
      'checkedTargets': checkedTargets,
      'controls': visibleControls,
      'geometry': geometry,
      'note': ?note,
    });
    // Preserve an explicit partial manifest if a later capture fails.
    await _writeManifest(complete: false);
  }

  Future<void> finish() async {
    final expected = windows ? timerWindowsCoverage : timerAndroidCoverage;
    expect(_coverage, expected, reason: '$prefix requested coverage');
    await _writeManifest(complete: true);
  }

  Future<void> _writeManifest({required bool complete}) async {
    await tester.runAsync(
      () => _manifest.writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'profile': prefix,
          'platform': windows ? 'windows' : 'android',
          'theme': dark ? 'dark' : 'light',
          'width': size.width,
          'height': size.height,
          'systemTextScale': scale,
          'recipeTextSize': scale > 1 ? 'large' : 'normal',
          'syntheticOnly': true,
          'nativeBridgeRequired': false,
          'clock': timerCaptureNow.toIso8601String(),
          'complete': complete,
          'requiredCoverage':
              (windows ? timerWindowsCoverage : timerAndroidCoverage).toList(),
          'captures': _records,
        }),
        flush: true,
      ),
    );
  }
}
