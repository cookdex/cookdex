import 'package:cookdex/kitchen_timers.dart';
import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/recipe_store.dart';
import 'package:cookdex/src/rust/api.dart';
import 'package:cookdex/ui/app.dart';
import 'package:cookdex/ui/recipe_detail.dart';
import 'package:cookdex/ui/settings_screen.dart';
import 'package:cookdex/ui/timer_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';

import 'import_test.dart' show ShellPlatform, ImportFakeService;
import 'recipe_store_test.dart' show FakeRepository;

const _recipeId = 'timer-integration-soup';
const _recipeName = 'Garden soup';
final _epoch = DateTime.utc(2026, 1, 1, 12);

Recipe _recipe({String time = '3 minutes', int revision = 1}) => Recipe(
  id: _recipeId,
  favorite: false,
  createdAt: '2026-01-01',
  updatedAt: '2026-01-0$revision',
  revision: revision,
  fields: RecipeFields(
    title: _recipeName,
    description: '',
    servings: '2',
    prepTime: '',
    cookTime: '',
    totalTime: '',
    source: '',
    notes: '',
    tags: const ['Soup'],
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
    steps: ['Simmer: Heat the stock for $time.', 'Rest: Leave for 1 minute.'],
  ),
);

class _Repository extends FakeRepository {
  _Repository() : super([_recipe()]);

  @override
  Future<List<String>> ingredientAmounts(List<Ingredient> ingredients) async =>
      List.filled(ingredients.length, '2');
}

KitchenTimer _running(String id, String label, int seconds) => KitchenTimer(
  id: id,
  label: label,
  recipeId: _recipeId,
  recipeName: _recipeName,
  length: Duration(seconds: seconds),
  state: KitchenTimerState.running,
  deadline: _epoch.add(Duration(seconds: seconds)),
);

class _App {
  _App(this.tester);
  final WidgetTester tester;
  final repository = _Repository();
  final preferences = LocalPreferences.memory();
  late final RecipeStore store;
  late final KitchenTimers timers;
  DateTime now = _epoch;

  Future<void> mount({List<KitchenTimer> initialTimers = const []}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    store = RecipeStore(repository, preferences);
    await store.initialize();
    timers = KitchenTimers.memory(
      initialTimers: initialTimers,
      clock: () => now,
      automatic: false,
    );
    addTearDown(() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      timers.dispose();
      store.dispose();
      preferences.dispose();
    });
    await tester.pumpWidget(
      CookdexApp(
        store: store,
        platform: ShellPlatform(),
        importService: ImportFakeService(),
        timers: timers,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(Finder finder) async {
    expect(finder, findsOneWidget);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> advance(Duration elapsed) async {
    now = now.add(elapsed);
    await timers.refresh();
    await tester.pumpAndSettle();
  }

  Future<void> openRecipe() async {
    await tap(find.text(_recipeName).first);
    expect(find.byType(RecipeDetail), findsOneWidget);
  }

  Future<void> toggleCook() => tap(find.byKey(const Key('cook-toggle')));

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Finder chip(String text) => find.byWidgetPredicate(
    (widget) => widget is TimerDurationChip && widget.label == text,
  );

  TimerDurationChip chipWidget(String text) => tester.widget(chip(text));

  void expectActions({required bool timer}) {
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Add to list'), findsOneWidget);
    expect(find.text('Favorite'), findsOneWidget);
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(find.text('Add a timer'), timer ? findsOneWidget : findsNothing);
    if (timer) {
      expect(
        tester.getTopLeft(find.text('Add a timer')).dy,
        lessThan(tester.getTopLeft(find.text('Select')).dy),
      );
    }
    expect(
      tester.getTopLeft(find.text('Select')).dy,
      lessThan(tester.getTopLeft(find.text('Delete')).dy),
    );
  }
}

void main() {
  testWidgets(
    'Step timers setting leaves manual timers and their bar running',
    (tester) async {
      final app = _App(tester);
      await app.mount(
        initialTimers: [_running('existing', 'Already cooking', 180)],
      );
      await app.tap(find.text('Settings').last);
      final toggle = find.widgetWithText(SwitchListTile, 'Step timers');
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      await app.tap(toggle);
      expect(app.preferences.stepTimers, isFalse);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      await app.tap(find.text('Recipes').last);
      await app.openRecipe();
      await app.toggleCook();
      expect(find.byType(TimerDurationChip), findsNothing);
      expect(find.byKey(const Key('timer-pill-row')), findsOneWidget);
      await app.advance(const Duration(seconds: 10));
      expect(
        app.timers.byId('existing')!.remaining(app.now),
        const Duration(seconds: 170),
      );
      await app.tap(find.byKey(const Key('timer-bar-add')));
      expect(find.byType(NewTimerSheet), findsOneWidget);
      await app.tap(find.byKey(const Key('timer-preset-5')));
      await app.tap(find.byKey(const Key('new-timer-start')));
      expect(app.timers.timers, hasLength(2));
      await app.tap(find.byTooltip('Recipe actions'));
      app.expectActions(timer: true);
      await app.tap(find.text('Add a timer'));
      expect(find.byType(NewTimerSheet), findsOneWidget);
      await app.tap(find.byKey(const Key('timer-preset-5')));
      await app.tap(find.byKey(const Key('new-timer-start')));
      expect(app.timers.timers, hasLength(3));
      expect(app.timers.byId('existing')!.state, KitchenTimerState.running);
      expect(find.byType(TimerDurationChip), findsNothing);
      expect(find.byKey(const Key('timer-pill-row')), findsOneWidget);
    },
  );
  testWidgets(
    'the global done queue presents oldest first above Settings and advances on Stop',
    (tester) async {
      final app = _App(tester);
      // Deliberately insert them in reverse deadline order.
      await app.mount(
        initialTimers: [
          _running('second', 'Second timer', 4),
          _running('first', 'First timer', 2),
        ],
      );
      await app.tap(find.text('Settings').last);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await app.advance(const Duration(seconds: 5));
      expect(find.byType(TimerDoneDialog), findsOneWidget);
      expect(find.text('First timer is done'), findsOneWidget);
      expect(find.text('Second timer is done'), findsNothing);
      await app.tap(find.byKey(const Key('timer-done-stop')));
      expect(app.timers.byId('first'), isNull);
      expect(find.byType(TimerDoneDialog), findsOneWidget);
      expect(find.text('Second timer is done'), findsOneWidget);
      await app.tap(find.byKey(const Key('timer-done-stop')));
      expect(app.timers.timers, isEmpty);
      expect(find.byType(TimerDoneDialog), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
    },
  );

  testWidgets(
    'a controller Stop like a notification action closes the exact alert route',
    (tester) async {
      final app = _App(tester);
      await app.mount(initialTimers: [_running('one', 'Rest', 2)]);
      await app.openRecipe();
      await app.advance(const Duration(seconds: 3));
      expect(find.text('Rest is done'), findsOneWidget);
      await app.timers.stop('one');
      await tester.pumpAndSettle();
      expect(find.byType(TimerDoneDialog), findsNothing);
      expect(find.byType(RecipeDetail), findsOneWidget);
      expect(
        find.byKey(const Key('cook-toggle')).hitTestable(),
        findsOneWidget,
      );
      expect(app.timers.timers, isEmpty);
    },
  );

  testWidgets(
    'done plus one minute restarts and allows the next completion alert',
    (tester) async {
      final app = _App(tester);
      await app.mount(initialTimers: [_running('one', 'Rest', 2)]);
      await app.advance(const Duration(seconds: 3));
      await app.tap(find.byKey(const Key('timer-done-add-60')));
      expect(find.byType(TimerDoneDialog), findsNothing);
      expect(app.timers.byId('one')!.state, KitchenTimerState.running);
      expect(
        app.timers.byId('one')!.remaining(app.now),
        const Duration(minutes: 1),
      );
      await app.advance(const Duration(minutes: 1));
      expect(find.text('Rest is done'), findsOneWidget);
      await app.tap(find.byKey(const Key('timer-done-stop')));
      expect(find.byType(TimerDoneDialog), findsNothing);
    },
  );

  testWidgets(
    'a timer that finishes in the background alerts on returning to the foreground',
    (tester) async {
      final app = _App(tester);
      await app.mount(initialTimers: [_running('one', 'Rest', 2)]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      app.now = app.now.add(const Duration(seconds: 3));
      await app.timers.refresh();
      await tester.pump();
      expect(app.timers.byId('one')!.isRinging(app.now), isTrue);
      expect(find.byType(TimerDoneDialog), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Rest is done'), findsOneWidget);
      await app.tap(find.byKey(const Key('timer-done-stop')));
      expect(find.byType(TimerDoneDialog), findsNothing);
    },
  );

  testWidgets(
    'duration chips exist only in Cook and an active chip opens its existing timer',
    (tester) async {
      final app = _App(tester);
      await app.mount();
      await app.openRecipe();
      expect(find.byType(TimerDurationChip), findsNothing);
      expect(find.byKey(const Key('timer-pill-row')), findsNothing);
      await app.toggleCook();
      expect(find.byType(TimerDurationChip), findsNWidgets(2));
      await app.tap(app.chip('3 minutes'));
      final created = app.timers.timers.single;
      expect(created.recipeId, _recipeId);
      expect(created.label, 'Simmer');
      expect(created.stepIndex, 0);
      expect(created.timeIndex, 0);
      expect(created.sourceText, '3 minutes');
      expect(created.sourceDuration, const Duration(minutes: 3));
      expect(app.chipWidget('3 minutes').timer!.id, created.id);
      expect(find.byKey(const Key('timer-pill-row')), findsOneWidget);
      await app.tap(app.chip('3 minutes'));
      expect(find.byType(TimersSheet), findsOneWidget);
      expect(app.timers.timers, hasLength(1));
      expect(
        find.byKey(Key('timer-card-${created.id}')).hitTestable(),
        findsOneWidget,
      );
      await app.back();
      await app.toggleCook();
      expect(find.byType(TimerDurationChip), findsNothing);
      expect(find.byKey(const Key('timer-pill-row')), findsNothing);
      expect(find.text('Cook · 3:00'), findsOneWidget);
      expect(app.timers.byId(created.id)!.state, KitchenTimerState.running);
    },
  );

  testWidgets(
    'editing a step time disconnects its old timer without stopping that timer',
    (tester) async {
      final app = _App(tester);
      await app.mount();
      await app.openRecipe();
      await app.toggleCook();
      await app.tap(app.chip('3 minutes'));
      final original = app.timers.timers.single;
      app.repository.changed(_recipe(time: '4 minutes', revision: 2));
      await app.store.refresh();
      // Refresh invalidates detail; let its dependent amount load finish before
      // settling the recipe's newly scheduled layout frame.
      await app.store.ingredientAmounts(_recipeId);
      await tester.pumpAndSettle();
      expect(app.store.cachedDetail(_recipeId)?.revision, 2);
      expect(app.chip('3 minutes'), findsNothing);
      expect(app.chip('4 minutes'), findsOneWidget);
      expect(app.chipWidget('4 minutes').timer, isNull);
      expect(app.timers.byId(original.id)!.state, KitchenTimerState.running);
      expect(
        app.timers.byId(original.id)!.sourceDuration,
        const Duration(minutes: 3),
      );
      await app.tap(app.chip('4 minutes'));
      expect(app.timers.timers, hasLength(2));
      expect(app.chipWidget('4 minutes').timer!.id, isNot(original.id));
      expect(
        app.chipWidget('4 minutes').timer!.sourceDuration,
        const Duration(minutes: 4),
      );
    },
  );

  testWidgets(
    'inline duration text follows system and recipe size exactly once',
    (tester) async {
      // Ahem's oversized fixed advances trigger the long-label fitter. Use
      // bundled real glyphs to test the ordinary uncompressed scaling path.
      await tester.runAsync(() async {
        final font = FontLoader('Roboto')
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Medium.ttf'));
        await font.load();
      });
      final app = _App(tester);
      await app.mount();
      await app.openRecipe();
      await app.toggleCook();
      final label = find.descendant(
        of: app.chip('3 minutes'),
        matching: find.text('3 minutes'),
      );
      double paintedWidth() =>
          (tester.getBottomRight(label) - tester.getTopLeft(label)).dx;
      final normal = paintedWidth();
      app.preferences.setRecipeTextSize(RecipeTextSize.large);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(
        paintedWidth(),
        closeTo(normal * 1.5 * RecipeTextSize.large.factor, .1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('only recipe reading and Cook action sheets expose Add a timer', (
    tester,
  ) async {
    final app = _App(tester);
    await app.mount();
    final recipe = find.text(_recipeName).first;
    expect(recipe.hitTestable(), findsOneWidget);
    await tester.longPress(recipe);
    await tester.pumpAndSettle();
    app.expectActions(timer: false);
    await app.back();
    await app.openRecipe();
    await app.tap(find.byTooltip('Recipe actions'));
    app.expectActions(timer: true);
    await app.tap(find.text('Add a timer'));
    expect(find.byType(NewTimerSheet), findsOneWidget);
    await app.tap(find.byKey(const Key('timer-preset-5')));
    await app.tap(find.byKey(const Key('new-timer-start')));
    expect(app.timers.timers.single.recipeId, _recipeId);
    expect(app.timers.timers.single.recipeName, _recipeName);
    expect(find.byType(NewTimerSheet), findsNothing);
    await app.toggleCook();
    await app.tap(find.byTooltip('Recipe actions'));
    app.expectActions(timer: true);
    await app.tap(find.text('Add a timer'));
    expect(find.byType(NewTimerSheet), findsOneWidget);
    await app.back();
    expect(find.byKey(const Key('cook-controls-card')), findsOneWidget);
    expect(app.timers.timers, hasLength(1));
  });
}
