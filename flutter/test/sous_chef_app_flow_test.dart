// Real navigation/build/review/save flows with an in-memory repository and
// gated fake providers. The host bridge only validates synthetic recipe data.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cookdex/editor_model.dart' show recipeToJson;
import 'package:cookdex/import_platform.dart';
import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/recipe_store.dart';
import 'package:cookdex/sous_chef_build.dart';
import 'package:cookdex/sous_chef_controller.dart';
import 'package:cookdex/sous_chef_protocol.dart';
import 'package:cookdex/src/rust/api.dart' as core;
import 'package:cookdex/src/rust/frb_generated.dart';
import 'package:cookdex/ui/app.dart';
import 'package:cookdex/ui/nutrition_editor.dart';
import 'package:cookdex/ui/recipe_detail.dart';
import 'package:cookdex/ui/recipe_editor.dart';
import 'package:cookdex/ui/sous_chef_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:flutter_test/flutter_test.dart';

import 'editor_test.dart' show EditorFake;
import 'helpers/sous_chef_fake.dart';
import 'import_test.dart'
    show ImportFakePlatform, ImportFakeService, ShellPlatform;

const _title = 'Cinnamon Rolls';
const _id = 'synthetic-rolls';
const _question = 'Can you adjust the milk for a firmer dough?';
const _answer = 'Use **½ cup milk** and leave the flour as written.';
const _draftMessage = 'Keep the cream cheese frosting.';

core.RecipeFields _fields({core.Nutrition? nutrition}) => core.RecipeFields(
  title: _title,
  description: 'A synthetic recipe for app-flow checks.',
  servings: '12',
  prepTime: '30 min',
  cookTime: '25 min',
  totalTime: '2 hr 45 min',
  source: 'Family recipe',
  tags: const ['Baking', 'Breakfast'],
  notes: 'Keep this original note exactly.',
  nutrition: nutrition,
  ingredients: const [
    core.Ingredient(
      amount: core.Amount.rational(numerator: 1, denominator: 1),
      unit: 'cup',
      name: 'whole milk',
      prepNote: 'warm',
      section: 'Dough',
      optional: false,
    ),
    core.Ingredient(
      amount: core.Amount.rational(numerator: 9, denominator: 2),
      unit: 'cup',
      name: 'all-purpose flour',
      prepNote: '',
      section: 'Dough',
      optional: false,
    ),
  ],
  steps: const [
    'Mix the dough and knead until smooth.',
    'Let rise, shape the rolls and bake for 25 minutes at 350°F.',
  ],
);

Future<core.Recipe> _original({String? source}) async {
  core.Nutrition? nutrition;
  if (source != null) {
    final value = (await core.applyNutritionEdit(
      ingredients: _fields().ingredients,
      makes: '12',
      perServing: false,
      values: ['1200', '24', '180', '36', '8', '600'],
      remove: false,
      confirm: false,
    ))!;
    nutrition = core.Nutrition(
      version: value.version,
      source: source,
      basis: value.basis,
      servings: value.servings,
      inputDigest: value.inputDigest,
      kcal: value.kcal,
      proteinG: value.proteinG,
      carbsG: value.carbsG,
      fatG: value.fatG,
      fiberG: value.fiberG,
      sodiumMg: value.sodiumMg,
      model: source == 'ai' ? 'synthetic-model' : null,
      thinking: source == 'ai' ? 'high' : null,
      estimatedAt: source == 'ai' ? '2026-01-01T00:00:00Z' : null,
    );
  }
  return core.Recipe(
    id: _id,
    fields: _fields(nutrition: nutrition),
    favorite: true,
    createdAt: '2026-01-01T00:00:00Z',
    updatedAt: '2026-01-02T00:00:00Z',
    revision: 7,
  );
}

class _Repository extends EditorFake implements ExactEditorRecipeRepository {
  _Repository(core.Recipe original) : super([original]);

  @override
  Future<List<String>> ingredientAmounts(List<core.Ingredient> ingredients) =>
      core.formatIngredientAmounts(ingredients: ingredients);

  @override
  Future<core.RecipeFields> normalizeEditorFields(
    core.RecipeFields fields,
    List<String?> inputs,
  ) => core.parseEditorFields(fields: fields, amountInputs: inputs);

  @override
  Future<core.CollectionSnapshot> savePreservingFields(
    int generation,
    core.Recipe? base,
    core.RecipeFields fields,
  ) async {
    await core.validateRecipeFields(fields: fields);
    return save(generation, base, fields);
  }
}

class _BuildCall {
  _BuildCall(this.request, this.cancellation) {
    cancellation.onCancel(() {
      if (!reply.isCompleted) {
        reply.completeError(StateError('Cancelled synthetic build'));
      }
    });
  }
  final SousChefBuildRequest request;
  final SousChefCancel cancellation;
  final reply = Completer<Map<String, dynamic>>();
  void succeed() => reply.complete(ScriptedSousChefModel.defaultBuild(request));
}

class _Model implements SousChefModel {
  final calls = <_BuildCall>[];
  @override
  Stream<SousChefEvent> chat(
    SousChefChatRequest request,
    SousChefCancel cancellation,
  ) => throw StateError(
    'These integration checks seed a completed conversation.',
  );
  @override
  Future<Map<String, dynamic>> build(
    SousChefBuildRequest request,
    SousChefCancel cancellation,
  ) {
    final call = _BuildCall(request, cancellation);
    calls.add(call);
    return call.reply.future;
  }

  void cancelPending() {
    for (final call in calls) {
      if (!call.reply.isCompleted) call.cancellation.cancel();
    }
  }
}

class _NutritionCall {
  _NutritionCall(this.request);
  final Map<String, dynamic> request;
  final reply = Completer<ProviderReply>();
  Map<String, dynamic> get input =>
      jsonDecode((request['input'] as List).single['text'])
          as Map<String, dynamic>;

  void succeed() {
    final rows = input['ingredients'] as List;
    reply.complete(
      ProviderReply(
        status: 200,
        bytes: Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'status': 'completed',
              'steps': [
                {
                  'type': 'model_output',
                  'content': [
                    {
                      'type': 'text',
                      'text': jsonEncode({
                        'ingredients': [
                          for (var index = 0; index < rows.length; index++)
                            {
                              'ingredientIndex': index,
                              'assumedGrams': null,
                              'foodId': null,
                              'values': {
                                'kcal': 100,
                                'proteinG': 2,
                                'carbsG': 12,
                                'fatG': 3,
                                'fiberG': 1,
                                'sodiumMg': 20,
                              },
                            },
                        ],
                      }),
                    },
                  ],
                },
              ],
            }),
          ),
        ),
      ),
    );
  }
}

class _NutritionPlatform extends ImportFakePlatform {
  _NutritionPlatform() {
    hasKey = true;
  }
  final calls = <_NutritionCall>[];
  int cancellations = 0;

  @override
  Future<ProviderReply> providerRequest(Uint8List body) {
    final call = _NutritionCall(
      jsonDecode(utf8.decode(body)) as Map<String, dynamic>,
    );
    calls.add(call);
    return call.reply.future;
  }

  @override
  Future<void> cancel() async {
    cancellations++;
    for (final call in calls) {
      if (!call.reply.isCompleted) {
        call.reply.complete(ProviderReply(status: 499, bytes: Uint8List(0)));
      }
    }
  }
}

class _Service extends ImportFakeService {
  final _platform = _NutritionPlatform();
  @override
  _NutritionPlatform get platform => _platform;
}

class _App {
  _App(this.tester);
  final WidgetTester tester;
  final model = _Model();
  final service = _Service();
  late LocalPreferences preferences;
  late _Repository repository;
  late RecipeStore store;
  late core.Recipe original;
  late SousChefSession chat;
  late SousChefProposal proposal;
  core.Recipe get updated => repository.recipes[_id]!;
  RecipeEditor get editor =>
      tester.widget<RecipeEditor>(find.byType(RecipeEditor));
  bool get recipeReady => tester
      .widgetList<IconButton>(find.byType(IconButton))
      .any(
        (button) =>
            button.tooltip == 'Recipe actions' && button.onPressed != null,
      );

  Future<void> pumpUntil(
    bool Function() ready, {
    String reason = 'Expected app state',
  }) async {
    for (var attempt = 0; attempt < 150; attempt++) {
      if (ready()) return;
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    expect(
      ready(),
      isTrue,
      reason:
          '$reason\nVisible text: ${tester.widgetList<Text>(find.byType(Text).hitTestable()).map((text) => text.data).whereType<String>().join(" | ")}',
    );
  }

  Future<void> settleNative() async {
    // The real host bridge and lazy editor fields both need turns between
    // frames; a fake-clock-only settle can starve their completion callbacks.
    for (var attempt = 0; attempt < 150; attempt++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      if (!tester.binding.hasScheduledFrame) return;
    }
    expect(
      tester.binding.hasScheduledFrame,
      isFalse,
      reason: 'Native editor presentation settled',
    );
  }

  Future<void> mount({
    String? source,
    bool automatic = false,
    SousChefMake make = SousChefMake.update,
  }) async {
    rootBundle.evict('assets/nutrition/common-foods.json');
    rootBundle.evict('assets/nutrition/variant-metadata.json');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    original = (await tester.runAsync(() => _original(source: source)))!;
    preferences = LocalPreferences.memory()..estimateNutrition = automatic;
    repository = _Repository(original);
    store = RecipeStore(repository, preferences);
    await store.initialize();
    await tester.pumpWidget(
      CookdexApp(
        store: store,
        platform: ShellPlatform(),
        importService: service,
        sousChefModel: model,
        sousChefPrompts: Future.value(
          const SousChefPrompts(
            chat: 'Synthetic chat rules',
            build: 'Synthetic build rules',
          ),
        ),
        sousChefExporter: (_) async => 'Synthetic Cinnamon Rolls context',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(_title).first);
    await pumpUntil(
      () => recipeReady,
      reason: 'Recipe detail prepared by the host bridge',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Recipe actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ask Sous Chef'));
    await tester.pumpAndSettle();
    chat = tester.widget<SousChefScreen>(find.byType(SousChefScreen)).session;
    proposal = SousChefProposal(
      make: make,
      suggestedTitle: make == SousChefMake.newRecipe
          ? 'Pumpkin Cinnamon Rolls'
          : null,
      changes: const ['Milk **1 cup → ½ cup**'],
    );
    chat.messages.addAll([
      SousChefMessage(id: 'question', role: SousChefRole.cook, text: _question),
      SousChefMessage(
        id: 'answer',
        role: SousChefRole.chef,
        text: _answer,
        proposal: proposal,
      ),
    ]);
    chat.setComposerText(_draftMessage);
    await tester.pumpAndSettle();
  }

  Future<_BuildCall> beginBuild() async {
    final count = model.calls.length;
    final button = find.text(proposal.label(_title));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
    await pumpUntil(() => model.calls.length > count, reason: 'Build request');
    await tester.pump(const Duration(milliseconds: 500));
    return model.calls.last;
  }

  Future<void> review() async {
    final call = await beginBuild();
    call.succeed();
    await pumpUntil(
      () => find.byType(RecipeEditor).evaluate().isNotEmpty,
      reason: 'Unsaved review',
    );
    await settleNative();
    expect(repository.saves, 0);
    expect(service.platform.calls, isEmpty);
  }

  Future<core.Recipe> save() async {
    final before = repository.saves;
    await tester.tap(find.text('Save').hitTestable());
    await tester.pump();
    await pumpUntil(
      () =>
          repository.saves > before &&
          find.byTooltip('Back to Sous Chef').evaluate().isNotEmpty &&
          recipeReady,
      reason: 'Saved recipe route',
    );
    await tester.pump(const Duration(milliseconds: 500));
    return proposal.make == SousChefMake.update
        ? updated
        : repository.recipes.values.singleWhere((r) => r.id != _id);
  }

  Future<void> undoAndExpectOriginal() async {
    final saves = repository.saves;
    await tester.tap(find.text('Undo'));
    await pumpUntil(
      () => repository.saves == saves + 1,
      reason: 'Undo committed',
    );
    final before = Map<String, dynamic>.from(recipeToJson(original))
      ..remove('revision')
      ..remove('updatedAt');
    final after = Map<String, dynamic>.from(recipeToJson(updated))
      ..remove('revision')
      ..remove('updatedAt');
    expect(after, before);
  }

  void expectChatIntact() {
    expect(find.byType(SousChefScreen), findsOneWidget);
    expect(chat.messages.map((m) => m.text), [_question, _answer]);
    expect(chat.messages.last.proposal, same(proposal));
    expect(chat.composerText, _draftMessage);
    expect(find.text(proposal.label(_title)), findsOneWidget);
    expect(repository.saves, 0);
    expect(repository.recipes, hasLength(1));
    expect(recipeToJson(updated), recipeToJson(original));
  }

  Future<void> startExplicitEstimate() async {
    final button = find.descendant(
      of: find.byType(NutritionEditor),
      matching: find.text('Estimate'),
    );
    await tester.scrollUntilVisible(
      button,
      400,
      scrollable: find
          .descendant(
            of: find.byType(RecipeEditor),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
    await pumpUntil(
      () => service.platform.calls.isNotEmpty,
      reason: 'Explicit draft estimate',
    );
  }

  Future<void> close() async {
    model.cancelPending();
    await service.platform.cancel();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    store.dispose();
    preferences.dispose();
    await repository.close();
  }
}

void main() {
  final bridge = Platform.environment['COOKDEX_TEST_RELEASE_BRIDGE'];
  if (bridge != null) {
    setUpAll(() => RustLib.init(externalLibrary: ExternalLibrary.open(bridge)));
  }

  for (final make in SousChefMake.values) {
    for (final titleOnly in [false, true]) {
      testWidgets(
        'Sous Chef ${make.name} no-op (titleOnly=$titleOnly) keeps chat and shows feedback',
        (tester) async {
          final app = _App(tester);
          await app.mount(make: make);
          try {
            final call = await app.beginBuild();
            final raw = sousChefWrittenRecipe(app.original.fields);
            if (titleOnly) raw['title'] = 'A new provider title';
            call.reply.complete({'recipe': raw, 'summary': ''});
            await app.pumpUntil(
              () => find
                  .text(sousChefNothingToChangeMessage)
                  .evaluate()
                  .isNotEmpty,
              reason: 'No-op uses the ordinary nothing-to-change snackbar',
            );
            await app.pumpUntil(
              () => find.byType(SousChefBuildSheet).evaluate().isEmpty,
              reason: 'No-op build sheet finished closing',
            );
            app.expectChatIntact();
            expect(find.byType(RecipeEditor), findsNothing);
            expect(find.byType(SousChefBuildSheet), findsNothing);
            expect(app.service.platform.calls, isEmpty);
          } finally {
            await app.close();
          }
        },
        skip: bridge == null,
      );
    }
  }

  const buildExits = <(String, SousChefErrorCause?, String?)>[
    ('Cancel', null, null),
    ('Back', null, null),
    ('invalid', null, "Couldn't write the recipe. Try again."),
    (
      'offline failure',
      SousChefErrorCause.offline,
      'Could not connect. Check your internet connection and try again.',
    ),
    (
      'rate-limit failure',
      SousChefErrorCause.rateLimit,
      'Gemini’s request limit was reached. Try again later.',
    ),
    (
      'key failure',
      SousChefErrorCause.key,
      'There is a problem with your Gemini key. Check it in Settings > Smart features > Gemini key.',
    ),
    (
      'other failure',
      SousChefErrorCause.other,
      'Gemini could not finish this request. Try again.',
    ),
  ];
  for (final (exit, cause, message) in buildExits) {
    testWidgets(
      'Sous Chef build $exit preserves conversation and ready proposal',
      (tester) async {
        final app = _App(tester);
        await app.mount(make: SousChefMake.newRecipe);
        try {
          final call = await app.beginBuild();
          if (exit == 'Cancel') {
            await tester.tap(find.text('Cancel'));
          } else if (exit == 'Back') {
            await tester.binding.handlePopRoute();
          } else if (cause != null) {
            call.reply.completeError(SousChefFailure(cause));
          } else {
            call.reply.complete({'recipe': {}, 'summary': ''});
          }
          await tester.pumpAndSettle();
          await app.pumpUntil(
            () => find.byType(SousChefBuildSheet).evaluate().isEmpty,
          );
          app.expectChatIntact();
          expect(
            call.cancellation.cancelled,
            exit == 'Cancel' || exit == 'Back',
          );
          for (final (_, _, feedback) in buildExits) {
            if (feedback == null) continue;
            expect(
              find.text(feedback),
              feedback == message ? findsOneWidget : findsNothing,
            );
          }
          final retried = await app.beginBuild();
          expect(
            retried,
            isNot(same(call)),
            reason: 'The restored chip starts another build.',
          );
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        } finally {
          await app.close();
        }
      },
      skip: bridge == null,
    );
  }

  for (final make in SousChefMake.values) {
    testWidgets(
      'Sous Chef ${make.name} review Back is unsaved and returns to its chat',
      (tester) async {
        final app = _App(tester);
        await app.mount(make: make);
        try {
          await app.review();
          expect(find.text('Review recipe'), findsOneWidget);
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          expect(find.text('Discard changes?'), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(find.byType(RecipeEditor), findsOneWidget);
          expect(app.repository.saves, 0);
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Discard'));
          await tester.pumpAndSettle();
          app.expectChatIntact();
        } finally {
          await app.close();
        }
      },
      skip: bridge == null,
    );
  }

  testWidgets(
    'Sous Chef update Save and Undo restore every prior field and favorite',
    (tester) async {
      final app = _App(tester);
      await app.mount(source: 'cook');
      try {
        await app.review();
        final saved = await app.save();
        expect(saved.id, app.original.id);
        expect(saved.favorite, app.original.favorite);
        expect(
          saved.fields.ingredients.first.amount,
          const core.Amount.rational(numerator: 1, denominator: 2),
        );
        expect(saved.fields.notes, startsWith(app.original.fields.notes));
        expect(find.text('$_title updated'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await app.pumpUntil(
          () => app.repository.saves == 2,
          reason: 'Undo committed',
        );
        final restored = app.updated;
        final before = Map<String, dynamic>.from(recipeToJson(app.original))
          ..remove('revision')
          ..remove('updatedAt');
        final after = Map<String, dynamic>.from(recipeToJson(restored))
          ..remove('revision')
          ..remove('updatedAt');
        expect(after, before);
        expect(restored.revision, greaterThan(saved.revision));
        expect(restored.fields.nutrition, app.original.fields.nutrition);
      } finally {
        await app.close();
      }
    },
    skip: bridge == null,
  );

  for (final make in SousChefMake.values) {
    testWidgets(
      'Sous Chef ${make.name} starts automatic fake nutrition only after Save',
      (tester) async {
        final app = _App(tester);
        await app.mount(
          make: make,
          automatic: true,
          source: make == SousChefMake.update ? 'ai' : null,
        );
        try {
          await app.review();
          expect(app.service.platform.calls, isEmpty);
          final saved = await app.save();
          await app.pumpUntil(
            () => app.service.platform.calls.length == 1,
            reason: 'Automatic saved-recipe estimate',
          );
          final call = app.service.platform.calls.single;
          expect(call.input['title'], saved.fields.title);
          expect((call.input['ingredients'] as List).first['amount'], '1/2');
          call.succeed();
          await app.pumpUntil(
            () =>
                app.repository.recipes[saved.id]!.fields.nutrition?.source ==
                    'ai' &&
                app.repository.recipes[saved.id]!.fields.nutrition !=
                    app.original.fields.nutrition,
            reason: 'Fake estimate attached to saved recipe',
          );
          final finalRecipe = app.repository.recipes[saved.id]!;
          final presentation = (await tester.runAsync(
            () => core.nutritionPresentation(
              nutrition: finalRecipe.fields.nutrition!,
              ingredients: finalRecipe.fields.ingredients,
              makes: finalRecipe.fields.servings,
              scaleHalfSteps: 2,
            ),
          ))!;
          expect(presentation.staleReason, isEmpty);
          expect(app.service.platform.calls, hasLength(1));
          if (make == SousChefMake.newRecipe) {
            expect(recipeToJson(app.updated), recipeToJson(app.original));
          } else {
            await app.undoAndExpectOriginal();
          }
        } finally {
          await app.close();
        }
      },
      skip: bridge == null,
    );
  }

  for (final ownEstimateFirst in [false, true]) {
    testWidgets(
      'Sous Chef Undo rejects a newer nutrition-only edit${ownEstimateFirst ? ' after its own estimate' : ''}',
      (tester) async {
        final app = _App(tester);
        await app.mount(source: 'ai', automatic: ownEstimateFirst);
        try {
          await app.review();
          final saved = await app.save();
          if (ownEstimateFirst) {
            await app.pumpUntil(() => app.service.platform.calls.length == 1);
            app.service.platform.calls.single.succeed();
            await app.pumpUntil(() => app.repository.saves == 2);
          }
          final later = (await tester.runAsync(
            () => _original(source: 'site'),
          ))!;
          final edited = await tester.runAsync(
            () => app.store.saveNutrition(
              recipeId: saved.id,
              nutrition: later.fields.nutrition!,
              matches: (_) => true,
            ),
          );
          expect(edited, isNotNull);
          expect(
            sousChefWrittenRecipe(edited!.fields),
            sousChefWrittenRecipe(saved.fields),
          );
          final expected = recipeToJson(edited);
          final saves = app.repository.saves;
          await tester.pumpAndSettle();
          await tester.tap(find.text('Undo'));
          await app.pumpUntil(
            () => find
                .text('The recipe changed. Could not undo this update.')
                .evaluate()
                .isNotEmpty,
          );
          expect(app.repository.saves, saves);
          expect(recipeToJson(app.updated), expected);
        } finally {
          await app.close();
        }
      },
      skip: bridge == null,
    );
  }

  for (final source in ['cook', 'site']) {
    testWidgets(
      'Sous Chef update retains $source nutrition stale until explicit action',
      (tester) async {
        final app = _App(tester);
        await app.mount(source: source, automatic: true);
        try {
          await app.review();
          final saved = await app.save();
          for (var index = 0; index < 8; index++) {
            await tester.pump(const Duration(milliseconds: 100));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
          }
          expect(app.service.platform.calls, isEmpty);
          expect(saved.fields.nutrition, app.original.fields.nutrition);
          final stale = source == 'site'
              ? "Ingredients changed since the site's numbers."
              : 'Ingredients changed since these were entered.';
          await tester.scrollUntilVisible(
            find.text(stale),
            400,
            scrollable: find
                .descendant(
                  of: find.byType(RecipeDetail),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          expect(find.text(stale), findsOneWidget);
          expect(app.service.platform.calls, isEmpty);
        } finally {
          await app.close();
        }
      },
      skip: bridge == null,
    );
  }

  for (final make in SousChefMake.values) {
    for (final completeBeforeSave in [false, true]) {
      testWidgets(
        'Sous Chef ${make.name} explicit estimate ${completeBeforeSave ? 'completed' : 'pending'} at Save never starts a duplicate',
        (tester) async {
          final app = _App(tester);
          await app.mount(make: make, automatic: true);
          try {
            await app.review();
            await app.startExplicitEstimate();
            final call = app.service.platform.calls.single;
            if (completeBeforeSave) {
              call.succeed();
              await app.pumpUntil(
                () => app.editor.controller.draft.nutrition?.source == 'ai',
                reason: 'Explicit estimate applied in review',
              );
            }
            final saved = await app.save();
            expect(app.service.platform.calls, hasLength(1));
            if (!completeBeforeSave) call.succeed();
            await app.pumpUntil(
              () =>
                  app.repository.recipes[saved.id]!.fields.nutrition?.source ==
                  'ai',
              reason: 'Explicit estimate retained after Save',
            );
            await tester.pump(const Duration(milliseconds: 250));
            expect(app.service.platform.calls, hasLength(1));
            expect(
              app.repository.recipes[saved.id]!.fields.nutrition?.kcal,
              make == SousChefMake.newRecipe ? 300000 : 200000,
            );
            if (make == SousChefMake.update) await app.undoAndExpectOriginal();
          } finally {
            await app.close();
          }
        },
        skip: bridge == null,
      );
    }
  }
}
