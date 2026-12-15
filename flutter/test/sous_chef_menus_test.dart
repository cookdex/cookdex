import 'dart:ui' as ui;

import 'package:cookdex/import_service.dart';
import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/recipe_store.dart';
import 'package:cookdex/sous_chef_controller.dart';
import 'package:cookdex/sous_chef_protocol.dart';
import 'package:cookdex/ui/app.dart';
import 'package:cookdex/ui/components.dart';
import 'package:cookdex/ui/library_recipe_page.dart';
import 'package:cookdex/ui/recipe_detail.dart';
import 'package:cookdex/ui/sous_chef_screen.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'import_test.dart'
    show ImportFakePlatform, ImportFakeService, ShellPlatform;
import 'recipe_scaling_test.dart' show ScalingFake;

const _title = "Mom's Taco Meat";

enum _Entry { reading, cook, hold }

class _KeyPlatform extends ImportFakePlatform {
  bool fail = false;

  @override
  Future<SmartImportSettings> settings() async {
    if (fail) throw StateError('Synthetic key status failure');
    return super.settings();
  }
}

class _Service extends ImportFakeService {
  final _KeyPlatform _platform = _KeyPlatform();
  @override
  _KeyPlatform get platform => _platform;
}

class _Android extends ShellPlatform {
  @override
  bool get isAndroid => true;
}

class _Model implements SousChefModel {
  final requests = <SousChefChatRequest>[];

  @override
  Stream<SousChefEvent> chat(
    SousChefChatRequest request,
    SousChefCancel cancel,
  ) {
    requests.add(request);
    return Stream.fromIterable(const [
      SousChefDelta('Synthetic answer.'),
      SousChefCompleted(),
    ]);
  }

  @override
  Future<Map<String, dynamic>> build(
    SousChefBuildRequest request,
    SousChefCancel cancel,
  ) => throw StateError('Menu tests do not build recipes.');
}

class _App {
  _App(this.tester);
  final WidgetTester tester;
  final preferences = LocalPreferences.memory();
  final repository = ScalingFake();
  final service = _Service();
  final model = _Model();
  late final store = RecipeStore(repository, preferences);
  bool closed = false;

  SousChefSession get session =>
      tester.widget<SousChefScreen>(find.byType(SousChefScreen)).session;
  RecipeDetail get detail =>
      tester.widget<RecipeDetail>(find.byType(RecipeDetail));

  Future<void> mount({
    bool key = true,
    bool show = true,
    bool failedKey = false,
  }) async {
    service.platform.hasKey = key;
    service.platform.fail = failedKey;
    preferences.setSousChef(preferences.sousChef.copyWith(show: show));
    // This fixture tests recipe actions and context, without timer parsing.
    preferences.stepTimers = false;
    preferences.estimateNutrition = false;
    await store.initialize();
    addTearDown(close);
    await tester.pumpWidget(
      CookdexApp(
        store: store,
        platform: _Android(),
        importService: service,
        sousChefModel: model,
        sousChefPrompts: Future.value(
          const SousChefPrompts(
            chat: 'Synthetic chat rules',
            build: 'Synthetic build rules',
          ),
        ),
        sousChefExporter: (_) async => 'Synthetic recipe text',
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close() async {
    if (closed) return;
    closed = true;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    store.dispose();
    preferences.dispose();
    await repository.close();
  }

  Future<void> tap(Finder target) async {
    expect(target, findsOneWidget);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> openDetail() async {
    await tap(find.text(_title).first);
    expect(find.byType(RecipeDetail), findsOneWidget);
    expect(detail.cook.canCook, isTrue);
  }

  Future<void> scale(int value) async {
    await tap(find.byKey(const Key('recipe-scale-toggle')));
    await tap(find.byKey(ValueKey('recipe-scale-$value')));
    expect(detail.cook.scale, value);
  }

  Future<void> cook({int step = 1}) async {
    await tap(find.byKey(const Key('cook-toggle')));
    expect(detail.cook.active, isTrue);
    detail.cook.selectStep(step);
    await tester.pumpAndSettle();
    expect(detail.cook.step, step);
  }

  Future<void> menu(_Entry entry) async {
    if (entry == _Entry.hold) {
      await tester.longPress(find.text(_title).first);
      await tester.pumpAndSettle();
    } else {
      await openDetail();
      if (entry == _Entry.cook) await cook();
      await recipeMenu();
    }
    expect(find.byType(BottomSheet), findsOneWidget);
  }

  Future<void> recipeMenu() => tap(find.byTooltip('Recipe actions'));
  Future<void> openChat() async {
    await tap(find.text('Ask Sous Chef'));
    expect(find.byType(SousChefScreen), findsOneWidget);
  }

  Future<String> send() async {
    await tester.enterText(
      find.byKey(const ValueKey('sous-chef-composer')),
      'Explain this recipe.',
    );
    await tap(find.byTooltip('Send'));
    expect(model.requests, isNotEmpty);
    expect(session.busy, isFalse);
    final request = model.requests.last;
    expect(request.recipe.id, 'scale');
    final input = request.body['input'] as List;
    final content = (input.first as Map)['content'] as List;
    return (content.first as Map)['text'] as String;
  }

  Future<Map<String, (String, String, int, String)>> ordinarySemantics({
    required bool timer,
    required bool chef,
  }) async {
    final sheet = find.byType(BottomSheet);
    final quick = tester.widgetList<FaceliftQuickAction>(
      find.descendant(of: sheet, matching: find.byType(FaceliftQuickAction)),
    );
    expect(quick.map((widget) => widget.label), [
      'Edit',
      'Share',
      'Add to list',
      'Favorite',
    ]);
    final rows = tester.widgetList<ListTile>(
      find.descendant(of: sheet, matching: find.byType(ListTile)),
    );
    expect(rows.map((widget) => (widget.title! as Text).data), [
      if (chef) 'Ask Sous Chef',
      if (timer) 'Add a timer',
      'Select',
      'Delete',
    ]);
    final signatures = <String, (String, String, int, String)>{};
    for (final label in [
      'Edit',
      'Share',
      'Add to list',
      'Favorite',
      if (timer) 'Add a timer',
      'Select',
      'Delete',
    ]) {
      final text = find.descendant(of: sheet, matching: find.text(label));
      await tester.ensureVisible(text);
      await tester.pumpAndSettle();
      expect(text.hitTestable(), findsOneWidget);
      final data = tester.getSemantics(text).getSemanticsData();
      expect(data.label, contains(label));
      expect(data.hasAction(ui.SemanticsAction.tap), isTrue, reason: label);
      signatures[label] = (
        data.label,
        data.tooltip,
        data.actions,
        data.flagsCollection.toStrings().join(','),
      );
    }
    return signatures;
  }
}

void _androidTest(String description, WidgetTesterCallback body) {
  testWidgets(description, (tester) async {
    final platform = debugDefaultTargetPlatformOverride;
    final semantics = tester.ensureSemantics();
    try {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await body(tester);
    } finally {
      semantics.dispose();
      debugDefaultTargetPlatformOverride = platform;
    }
  });
}

void main() {
  Future<void> surface(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  for (final entry in _Entry.values) {
    _androidTest(
      '${entry.name} menu gates Sous Chef and preserves ordinary row semantics',
      (tester) async {
        await surface(tester);
        Map<String, (String, String, int, String)>? baseline;
        for (final (key, show, failedKey) in [
          (false, true, false),
          (true, false, false),
          (false, false, false),
          (true, true, true),
          (true, true, false),
        ]) {
          final app = _App(tester);
          await app.mount(key: key, show: show, failedKey: failedKey);
          await app.menu(entry);
          final enabled = key && show && !failedKey;
          expect(
            find.text('Ask Sous Chef'),
            enabled ? findsOneWidget : findsNothing,
          );
          expect(find.text('Chat open'), findsNothing);
          final actual = await app.ordinarySemantics(
            timer: entry != _Entry.hold,
            chef: enabled,
          );
          baseline ??= actual;
          expect(
            actual,
            baseline,
            reason: '$entry key=$key show=$show failed=$failedKey',
          );
          expect(tester.takeException(), isNull);
          await app.close();
        }
      },
    );
  }

  _androidTest('reading menu sends its scale without a remembered Cook step', (
    tester,
  ) async {
    await surface(tester);
    final app = _App(tester);
    await app.mount();
    await app.openDetail();
    await app.scale(4);
    await app.cook();
    await app.tap(find.byKey(const Key('cook-toggle')));
    expect(app.detail.cook.active, isFalse);
    expect(app.detail.cook.step, 1);
    await app.recipeMenu();
    await app.openChat();
    expect(app.session.scaleHalfSteps, 4);
    expect(app.session.stepIndex, isNull);
    expect(find.text('$_title · 2×'), findsOneWidget);
    final context = await app.send();
    expect(context, contains('Viewing 2×'));
    expect(context, contains('Ingredients shown at 2×:\n- ⅔ cup cream [fresh]'));
    expect(context, isNot(contains('Current step')));
    expect(tester.takeException(), isNull);
  });

  _androidTest(
    'Cook menu sends current scale and step and reopens the same chat',
    (tester) async {
      await surface(tester);
      final app = _App(tester);
      await app.mount();
      await app.openDetail();
      await app.scale(6);
      await app.cook();
      await app.recipeMenu();
      await app.openChat();
      final original = app.session;
      expect(original.scaleHalfSteps, 6);
      expect(original.stepIndex, 1);
      expect(find.text('$_title · 3× · Step 2'), findsOneWidget);
      final context = await app.send();
      expect(context, contains('Viewing 3×'));
      expect(
        context,
        contains('Ingredients shown at 3×:\n- 1 cup cream [fresh]'),
      );
      expect(context, contains('Current step 2 of 2:\nBake'));
      await app.tap(find.byTooltip('Back'));
      await app.recipeMenu();
      expect(find.text('Chat open'), findsOneWidget);
      await app.openChat();
      expect(identical(app.session, original), isTrue);
      expect(find.text('Synthetic answer.'), findsOneWidget);
      expect(app.session.messages, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );

  _androidTest('press and hold reuses a chat at 1× with no stale Cook step', (
    tester,
  ) async {
    await surface(tester);
    final app = _App(tester);
    await app.mount();
    await app.openDetail();
    await app.scale(6);
    await app.cook();
    await app.recipeMenu();
    await app.openChat();
    final original = app.session;
    original.setComposerText('An unfinished question');
    await app.tap(find.byTooltip('Back'));
    await app.tap(find.byTooltip('Back to recipes'));
    await app.menu(_Entry.hold);
    expect(find.text('Chat open'), findsOneWidget);
    expect(find.text('Add a timer'), findsNothing);
    await app.openChat();
    expect(identical(app.session, original), isTrue);
    expect(app.session.scaleHalfSteps, 2);
    expect(app.session.stepIndex, isNull);
    expect(app.session.composerText, 'An unfinished question');
    expect(find.text('$_title · 1×'), findsOneWidget);
    final context = await app.send();
    expect(context, contains('Viewing 1×'));
    expect(context, isNot(contains('Ingredients shown at')));
    expect(context, isNot(contains('Current step')));
    expect(tester.takeException(), isNull);
  });

  _androidTest(
    'Library recipe page uses its own scale and Cook step instead of the retained shell',
    (tester) async {
      await surface(tester);
      final app = _App(tester);
      await app.mount();
      await app.openDetail();
      await app.scale(6);
      await app.cook(step: 0);
      await app.tap(find.text('Settings').last);
      await app.tap(find.text('Library'));
      await app.tap(
        find.byKey(const ValueKey(('library-name', false, 'cream [fresh]'))),
      );
      await app.tap(find.text(_title));
      expect(find.byType(LibraryRecipePage), findsOneWidget);
      await app.scale(4);
      await app.recipeMenu();
      await app.openChat();
      expect(app.session.scaleHalfSteps, 4);
      expect(app.session.stepIndex, isNull);
      final reading = await app.send();
      expect(reading, contains('Viewing 2×'));
      expect(
        reading,
        contains('Ingredients shown at 2×:\n- ⅔ cup cream [fresh]'),
      );
      expect(reading, isNot(contains('Current step')));
      await app.tap(find.byTooltip('Back'));
      await app.cook();
      await app.recipeMenu();
      expect(find.text('Chat open'), findsOneWidget);
      await app.openChat();
      expect(app.session.scaleHalfSteps, 4);
      expect(app.session.stepIndex, 1);
      final cooking = await app.send();
      expect(cooking, contains('Viewing 2×'));
      expect(
        cooking,
        contains('Ingredients shown at 2×:\n- ⅔ cup cream [fresh]'),
      );
      expect(cooking, contains('Current step 2 of 2:\nBake'));
      expect(tester.takeException(), isNull);
    },
  );

  _androidTest(
    'a retained chat is hidden immediately by either device visibility or key gate',
    (tester) async {
      await surface(tester);
      final app = _App(tester);
      await app.mount();
      await app.menu(_Entry.hold);
      await app.openChat();
      final original = app.session;
      await app.tap(find.byTooltip('Back'));
      for (final (key, show) in [(true, false), (false, true), (true, true)]) {
        app.service.platform.hasKey = key;
        app.preferences.setSousChef(
          app.preferences.sousChef.copyWith(show: show),
        );
        await tester.pumpAndSettle();
        await app.menu(_Entry.hold);
        final enabled = key && show;
        expect(
          find.text('Ask Sous Chef'),
          enabled ? findsOneWidget : findsNothing,
        );
        expect(find.text('Chat open'), enabled ? findsOneWidget : findsNothing);
        if (enabled) {
          await app.openChat();
          expect(identical(app.session, original), isTrue);
        } else {
          Navigator.of(tester.element(find.byType(BottomSheet))).pop();
          await tester.pumpAndSettle();
        }
      }
      expect(tester.takeException(), isNull);
    },
  );
}
