import 'dart:convert';
import 'dart:io';

import 'package:cookdex/draft_storage.dart';
import 'package:cookdex/editor_controller.dart';
import 'package:cookdex/editor_model.dart';
import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/recipe_store.dart';
import 'package:cookdex/sous_chef_build.dart';
import 'package:cookdex/sous_chef_controller.dart';
import 'package:cookdex/sous_chef_protocol.dart';
import 'package:cookdex/src/rust/api.dart' as core;
import 'package:cookdex/src/rust/frb_generated.dart';
import 'package:flutter/material.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:flutter_test/flutter_test.dart';

import 'editor_test.dart' show EditorFake, editor;
import 'sous_chef_build_test.dart'
    show
        sousChefBuildFixture,
        sousChefFakeCandidate,
        sousChefFakeQuantities,
        sousChefFieldsWith,
        sousChefOriginalFixture,
        sousChefOutputFixture;

class _Repository extends EditorFake implements ExactEditorRecipeRepository {
  _Repository(super.recipes);
  int exactSaves = 0;

  @override
  Future<List<String>> ingredientAmounts(List<core.Ingredient> rows) async =>
      rows.map((row) => sousChefAmount(row.amount)).toList();

  @override
  Future<core.RecipeFields> normalizeEditorFields(
    core.RecipeFields fields,
    List<String?> amountInputs,
  ) async {
    await super.normalizeEditorFields(fields, amountInputs);
    // Make normalization visible. Exact review must retain every untouched
    // original string and rational quantity even when the ordinary editor
    // normalizer would rewrite its spacing, unit spelling or time labels.
    Object? tidy(Object? value) => switch (value) {
      String() => value.trim().replaceAll(RegExp(r'\s+'), ' '),
      List() => value.map(tidy).toList(),
      Map() => <String, dynamic>{
        for (final entry in value.entries)
          entry.key as String: tidy(entry.value),
      },
      _ => value,
    };
    final changed = (tidy(recipeFieldsToJson(fields)) as Map)
        .cast<String, dynamic>();
    changed['prepTime'] = '10 min';
    changed['cookTime'] = '60 min';
    changed['totalTime'] = '70 min';
    return sousChefFieldsWith(fields, changed);
  }

  @override
  Future<core.CollectionSnapshot> save(
    int generation,
    core.Recipe? base,
    core.RecipeFields fields,
  ) => throw StateError('Sous Chef must use the preserving save path.');

  @override
  Future<core.CollectionSnapshot> savePreservingFields(
    int generation,
    core.Recipe? base,
    core.RecipeFields fields,
  ) {
    exactSaves++;
    return super.save(generation, base, fields);
  }
}

class _Review {
  _Review(this.controller, this.repository, this.store, this.preferences);
  final EditorController controller;
  final _Repository repository;
  final RecipeStore store;
  final LocalPreferences preferences;

  static Future<_Review> create({
    SousChefMake make = SousChefMake.update,
    core.Recipe? original,
    SousChefBuildResult? build,
  }) async {
    final base = original ?? sousChefOriginalFixture();
    final repository = _Repository([base]);
    final preferences = LocalPreferences.memory();
    final store = RecipeStore(repository, preferences);
    await store.initialize();
    final controller = await EditorController.reviewSousChef(
      store: store,
      result: build ?? await sousChefBuildFixture(base, make: make),
    );
    final result = _Review(controller, repository, store, preferences);
    addTearDown(() {
      controller.dispose();
      store.dispose();
      preferences.dispose();
    });
    return result;
  }
}

String _content(core.RecipeFields fields) =>
    jsonEncode(recipeFieldsToJson(fields));

core.Recipe _later(core.Recipe original, core.RecipeFields fields) =>
    core.Recipe(
      id: original.id,
      fields: fields,
      favorite: original.favorite,
      revision: original.revision + 1,
      createdAt: original.createdAt,
      updatedAt: '2026-12-04T12:00:00Z',
    );

class _NativeRepository extends RustRecipeRepository {
  _NativeRepository(super.session);
  Future<void>? _closing;
  @override
  Future<void> close() => _closing ??= super.close();
}

class _OfflineChatModel implements SousChefModel {
  final requests = <SousChefChatRequest>[];

  @override
  Stream<SousChefEvent> chat(
    SousChefChatRequest request,
    SousChefCancel cancellation,
  ) async* {
    requests.add(request);
    yield const SousChefDelta('Synthetic answer.');
    yield const SousChefCompleted();
  }

  @override
  Future<Map<String, dynamic>> build(
    SousChefBuildRequest request,
    SousChefCancel cancellation,
  ) => throw StateError('This context check never invokes a provider.');
}

class _NativeFixture {
  _NativeFixture(this.directory);
  final Directory directory;
  final preferences = LocalPreferences.memory();
  RecipeStore? _store;
  _NativeRepository? _repository;
  RecipeStore get store => _store!;
  _NativeRepository get repository => _repository!;

  static Future<_NativeFixture> create() async {
    final result = _NativeFixture(
      await Directory.systemTemp.createTemp('cookdex-sous-chef-native-'),
    );
    addTearDown(result.dispose);
    await result._open();
    return result;
  }

  Future<void> _open() async {
    final session = await core.CoreSession.openWithSyncPort(
      privateRoot: directory.path,
      port: 47942,
    );
    _repository = _NativeRepository(session);
    _store = RecipeStore(repository, preferences);
    await store.initialize();
  }

  Future<void> _close() async {
    final repository = _repository;
    _repository = null;
    _store?.dispose();
    _store = null;
    await repository?.close();
  }

  Future<core.Recipe> reload(String id) async {
    await _close();
    await _open();
    return (await repository.detail(id))!;
  }

  Future<core.Recipe> seed(core.RecipeFields fields) async {
    final saved = await store.saveRecipe(fields: fields, preserveText: true);
    await store.toggleFavorite(saved.id);
    final reloaded = await reload(saved.id);
    expect(_content(reloaded.fields), _content(fields));
    return reloaded;
  }

  Future<void> dispose() async {
    await _close();
    preferences.dispose();
    if (!await directory.exists()) return;
    final parent = await directory.parent.resolveSymbolicLinks();
    final temporary = await Directory.systemTemp.resolveSymbolicLinks();
    final name = directory.path.split(Platform.pathSeparator).last;
    if (parent != temporary || !name.startsWith('cookdex-sous-chef-native-')) {
      throw StateError('Refusing cleanup outside this disposable fixture.');
    }
    await directory.delete(recursive: true);
  }
}

Future<SousChefBuildResult> _nativeBuild(
  core.Recipe original,
  SousChefMake make,
) => validateSousChefBuild(
  sousChefOutputFixture(original, make: make),
  SousChefBuildRequest(body: const {}, original: original, make: make),
  date: DateTime(2026, 12, 4),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final make in SousChefMake.values) {
    test(
      '$make review remains in memory until Save and retains exact fields',
      () async {
        final h = await _Review.create(make: make);
        final c = h.controller;
        final result = c.sousChef!;
        final before = _content(result.original.fields);
        expect(c.storage, isA<MemoryDraftStorage>());
        expect(c.dirty, isTrue);
        expect(c.draft.exactTextImport, isTrue);
        expect(c.draft.imported, isFalse);
        expect(
          c.draft.base,
          make == SousChefMake.update ? result.original : isNull,
        );
        expect(_content(c.draft.fields()), _content(result.fields));
        c.changed();
        await c.flush();
        expect(await c.storage.read(), isNotNull);
        expect(h.repository.saves, 0);
        expect(
          _content(h.repository.recipes[result.original.id]!.fields),
          before,
        );
        final rows = c.draft.ingredients.map((entry) => entry.$2).toList();
        expect(c.sousChefIngredientCaptions.keys, [rows[0].id, rows[2].id]);
        expect(c.sousChefIngredientCaptions[rows[0].id], startsWith('Changed'));
        expect(
          c.sousChefIngredientCaptions[rows[2].id],
          'Changed · was 1 cup raisins (soaked) (optional)',
        );
        expect(c.sousChefStepCaptions.keys, [
          c.draft.steps[1].id,
          c.draft.steps[2].id,
        ]);
        final saved = await c.save(reviewNames: (_) async => <int>{});
        expect(saved, isNotNull, reason: c.draft.error);
        expect(_content(saved!.fields), _content(result.fields));
        expect(
          saved.fields.ingredients[1].amount,
          result.original.fields.ingredients[1].amount,
        );
        expect(saved.fields.steps.first, result.original.fields.steps.first);
        expect(h.repository.inputs, everyElement(isNull));
        expect(h.repository.exactSaves, 1);
        expect(
          h.repository.savedBase,
          make == SousChefMake.update ? result.original : isNull,
        );
        expect(
          h.repository.recipes.length,
          make == SousChefMake.update ? 1 : 2,
        );
        if (make == SousChefMake.update) {
          expect(saved.id, result.original.id);
          expect(saved.revision, result.original.revision + 1);
          expect(saved.createdAt, result.original.createdAt);
          expect(saved.favorite, result.original.favorite);
        } else {
          expect(saved.id, isNot(result.original.id));
          expect(
            _content(h.repository.recipes[result.original.id]!.fields),
            before,
          );
        }
        expect(await c.storage.read(), isNull);
        expect(c.dirty, isFalse);
      },
    );

    testWidgets('$make opens the ordinary marked review and Save commits it', (
      tester,
    ) async {
      final h = await _Review.create(make: make);
      final c = h.controller;
      try {
        await editor(tester, c);
        expect(find.text('Review recipe'), findsOneWidget);
        expect(
          find.textContaining(
            '${make == SousChefMake.update ? 5 : 6} changes are marked.',
          ),
          findsOneWidget,
        );
        expect(
          c.sousChef!.marks.where((mark) => mark.kind == 'removed'),
          isEmpty,
        );
        expect(h.repository.exactSaves, 0);
        await tester.tap(find.widgetWithText(TextButton, 'Save'));
        await tester.pumpAndSettle();
        expect(c.savedRecipe, isNotNull, reason: c.draft.error);
        expect(h.repository.exactSaves, 1);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }
    });
  }

  testWidgets(
    'true removed ingredient and step captions remain visible in review',
    (tester) async {
      final original = sousChefOriginalFixture();
      final output = sousChefOutputFixture(original);
      (output['recipe']['ingredients'] as List).removeLast();
      (output['recipe']['steps'] as List).removeLast();
      final build = await validateSousChefBuild(
        output,
        SousChefBuildRequest(
          body: const {},
          original: original,
          make: SousChefMake.update,
        ),
        parse: sousChefFakeCandidate,
        formatQuantities: sousChefFakeQuantities,
        validateFields: (_) async {},
      );
      final h = await _Review.create(original: original, build: build);
      try {
        await editor(tester, h.controller);
        final removed = build.marks
            .where((mark) => mark.kind == 'removed')
            .toList();
        expect(removed, hasLength(2));
        expect(removed.map((mark) => mark.field), ['ingredients', 'steps']);
        for (final mark in removed) {
          expect(find.text(mark.caption), findsOneWidget);
        }
        expect(h.repository.exactSaves, 0);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }
    },
  );

  test(
    'discarding review clears only memory and leaves the original exact',
    () async {
      final h = await _Review.create();
      final original = h.controller.sousChef!.original;
      h.controller.draft.notes += '\nAn unsaved user edit.';
      h.controller.changed();
      await h.controller.flush();
      expect(await h.controller.storage.read(), isNotNull);
      await h.controller.discard();
      expect(await h.controller.storage.read(), isNull);
      expect(h.repository.exactSaves, 0);
      expect(
        _content(h.repository.recipes[original.id]!.fields),
        _content(original.fields),
      );
    },
  );

  test(
    'a stale update cannot overwrite the new version or silently save a copy',
    () async {
      final h = await _Review.create();
      final original = h.controller.sousChef!.original;
      final newer = _later(
        original,
        sousChefFieldsWith(original.fields, {
          'notes': 'A newer ordinary edit.',
        }),
      );
      h.repository.changed(newer);
      expect(
        await h.controller.save(reviewNames: (_) async => <int>{}),
        isNull,
      );
      expect(h.controller.draft.stale, isTrue);
      final attempts = h.repository.exactSaves;
      expect(
        await h.controller.save(reviewNames: (_) async => <int>{}),
        isNull,
      );
      expect(
        h.controller.draft.error,
        contains('Return to the chat and build again'),
      );
      expect(h.repository.exactSaves, attempts);
      expect(h.repository.recipes.keys, [original.id]);
      expect(
        _content(h.repository.recipes[original.id]!.fields),
        _content(newer.fields),
      );
    },
  );

  test(
    'save failure keeps the marked review and original available for retry',
    () async {
      final h = await _Review.create();
      h.repository.fail = true;
      final result = h.controller.sousChef!;
      expect(
        await h.controller.save(reviewNames: (_) async => <int>{}),
        isNull,
      );
      expect(h.controller.draft.error, 'Save failed.');
      expect(h.controller.dirty, isTrue);
      expect(h.controller.sousChef, same(result));
      expect(
        _content(h.repository.recipes[result.original.id]!.fields),
        _content(result.original.fields),
      );
      h.repository.fail = false;
      expect(
        await h.controller.save(reviewNames: (_) async => <int>{}),
        isNotNull,
      );
      expect(h.repository.recipes, hasLength(1));
    },
  );

  final bridge = Platform.environment['COOKDEX_TEST_RELEASE_BRIDGE'];
  group(
    'native Sous Chef editor preservation and Undo',
    () {
      setUpAll(() async {
        expect(File(bridge!).existsSync(), isTrue);
        await RustLib.init(externalLibrary: ExternalLibrary.open(bridge));
      });
      tearDownAll(RustLib.dispose);

      void offlineTest(String name, Future<void> Function() body) => test(
        name,
        () => HttpOverrides.runZoned(
          body,
          createHttpClient: (_) => throw StateError('Network is forbidden.'),
        ),
      );

      offlineTest('native quantity captions render improper fractions without changing old text or the source recipe', () async {
        final source = sousChefOriginalFixture();
        final fields = recipeFieldsToJson(source.fields);
        for (final index in [0, 2]) {
          (fields['ingredients'] as List)[index]['amount'] = {
            'kind': 'rational',
            'numerator': 9,
            'denominator': 2,
          };
        }
        final original = recipeFromJson({
          ...recipeToJson(source),
          'fields': fields,
        });
        final before = jsonEncode(recipeToJson(original));
        final output = sousChefOutputFixture(original);
        final writtenBefore = jsonEncode(output);
        final build = await validateSousChefBuild(
          output,
          SousChefBuildRequest(
            body: const {},
            original: original,
            make: SousChefMake.update,
          ),
          date: DateTime(2026, 12, 4),
        );
        final changed = build.marks.singleWhere(
          (mark) => mark.field == 'ingredients' && mark.oldIndex == 0,
        );
        final replacement = build.marks.singleWhere(
          (mark) => mark.field == 'ingredients' && mark.oldIndex == 2,
        );
        expect(changed.caption, 'Changed · was 4½ cups');
        expect(
          replacement.caption,
          'Changed · was 4½ cups raisins (soaked) (optional)',
        );
        final writtenOriginal =
            sousChefWrittenRecipe(original.fields)['ingredients'] as List;
        expect(changed.oldText, jsonEncode(writtenOriginal[0]));
        expect(replacement.oldText, jsonEncode(writtenOriginal[2]));
        expect((jsonDecode(changed.oldText) as Map)['amount'], '9/2');
        expect(original.fields.ingredients[0].unit, 'cup');
        expect(build.original, same(original));
        expect(jsonEncode(recipeToJson(original)), before);
        expect(jsonEncode(output), writtenBefore);
      });

      offlineTest('update preserves unmarked bytes through real normalization and Undo restores the exact previous content', () async {
        final h = await _NativeFixture.create();
        final fields = sousChefOriginalFixture().fields;
        final nutrition = await core.applyNutritionEdit(
          ingredients: fields.ingredients,
          makes: fields.servings,
          servingCount: '8',
          perServing: false,
          values: const [
            '1234.567',
            '23.456',
            '111.234',
            '33.456',
            '4.567',
            '89.123',
          ],
          remove: false,
          confirm: false,
        );
        expect(nutrition, isNotNull);
        final original = await h.seed(
          sousChefFieldsWith(fields, {
            'nutrition': nutritionToJson(nutrition!),
          }),
        );
        final before = _content(original.fields);
        final build = await _nativeBuild(original, SousChefMake.update);
        final c = await EditorController.reviewSousChef(
          store: h.store,
          result: build,
        );
        addTearDown(c.dispose);
        expect(
          (await h.repository.detail(original.id))!.revision,
          original.revision,
        );
        final saved = await c.save(reviewNames: (_) async => <int>{});
        expect(saved, isNotNull, reason: c.draft.error);
        final committed = await h.reload(saved!.id);
        expect(_content(committed.fields), _content(build.fields));
        expect(committed.fields.nutrition, original.fields.nutrition);
        final stale = await core.nutritionPresentation(
          nutrition: committed.fields.nutrition!,
          ingredients: committed.fields.ingredients,
          makes: committed.fields.servings,
          scaleHalfSteps: 2,
        );
        expect(stale.staleReason, isNotEmpty);
        final undone = await h.store.undoRecipeEdit(
          previous: original,
          matches: (current) => current.revision == committed.revision,
        );
        expect(undone, isNotNull);
        final restored = await h.reload(original.id);
        expect(_content(restored.fields), before);
        expect(restored.id, original.id);
        expect(restored.createdAt, original.createdAt);
        expect(restored.favorite, original.favorite);
        expect(restored.revision, greaterThan(committed.revision));
        final currentNutrition = await core.nutritionPresentation(
          nutrition: restored.fields.nutrition!,
          ingredients: restored.fields.ingredients,
          makes: restored.fields.servings,
          scaleHalfSteps: 2,
        );
        expect(currentNutrition.staleReason, isEmpty);
      });

      offlineTest('new review saves separately with exact original yield, tags and credit', () async {
        final h = await _NativeFixture.create();
        final original = await h.seed(sousChefOriginalFixture().fields);
        final before = _content(original.fields);
        final build = await _nativeBuild(original, SousChefMake.newRecipe);
        final c = await EditorController.reviewSousChef(
          store: h.store,
          result: build,
        );
        addTearDown(c.dispose);
        expect(h.store.summaries, hasLength(1));
        expect(c.draft.base, isNull);
        final saved = await c.save(reviewNames: (_) async => <int>{});
        expect(saved, isNotNull, reason: c.draft.error);
        expect(saved!.id, isNot(original.id));
        final reloaded = await h.reload(saved.id);
        expect(_content(reloaded.fields), _content(build.fields));
        expect(reloaded.fields.nutrition, isNull);
        expect(reloaded.fields.servings, original.fields.servings);
        expect(reloaded.fields.tags, original.fields.tags);
        expect(
          reloaded.fields.notes,
          endsWith(
            'Adapted from ${original.fields.title} with Sous Chef: ${build.summary}',
          ),
        );
        expect(
          _content((await h.repository.detail(original.id))!.fields),
          before,
        );
      });

      offlineTest('Undo refuses to replace a later ordinary edit and preserving saves still validate', () async {
        final h = await _NativeFixture.create();
        final original = await h.seed(sousChefOriginalFixture().fields);
        final build = await _nativeBuild(original, SousChefMake.update);
        final saved = await h.store.saveRecipe(
          base: original,
          fields: build.fields,
          preserveText: true,
        );
        final later = await h.store.saveRecipe(
          base: saved,
          fields: sousChefFieldsWith(saved.fields, {
            'notes': 'A later user edit.',
          }),
          preserveText: true,
        );
        expect(
          await h.store.undoRecipeEdit(
            previous: original,
            matches: (current) => current.revision == saved.revision,
          ),
          isNull,
        );
        expect(
          _content((await h.reload(original.id)).fields),
          _content(later.fields),
        );
        await expectLater(
          h.store.saveRecipe(
            base: later,
            fields: sousChefFieldsWith(later.fields, {'title': ''}),
            preserveText: true,
          ),
          throwsA(isA<core.ServiceError>()),
        );
        expect(
          _content((await h.reload(original.id)).fields),
          _content(later.fields),
        );
      });
      offlineTest('empty original fields and unspecified quantities survive review and native Save', () async {
        final h = await _NativeFixture.create();
        final raw = recipeFieldsToJson(sousChefOriginalFixture().fields);
        for (final field in [
          'description',
          'servings',
          'prepTime',
          'cookTime',
          'totalTime',
          'source',
          'notes',
        ]) {
          raw[field] = '';
        }
        final untouched = (raw['ingredients'] as List)[1] as Map;
        untouched['amount'] = {'kind': 'unspecified'};
        untouched['unit'] = '';
        untouched['prepNote'] = '';
        untouched['section'] = '';
        final original = await h.seed(
          sousChefFieldsWith(sousChefOriginalFixture().fields, raw),
        );
        final output = sousChefOutputFixture(original);
        final build = await validateSousChefBuild(
          output,
          SousChefBuildRequest(
            body: const {},
            original: original,
            make: SousChefMake.update,
          ),
          date: DateTime(2026, 12, 4),
        );
        final c = await EditorController.reviewSousChef(
          store: h.store,
          result: build,
        );
        addTearDown(c.dispose);
        expect(c.draft.amountInputs(), everyElement(isNull));
        final saved = await c.save(reviewNames: (_) async => <int>{});
        expect(saved, isNotNull, reason: c.draft.error);
        final reloaded = await h.reload(saved!.id);
        expect(_content(reloaded.fields), _content(build.fields));
        expect(reloaded.fields.ingredients[1], original.fields.ingredients[1]);
        expect(reloaded.fields.servings, isEmpty);
        expect(reloaded.fields.prepTime, isEmpty);
        expect(reloaded.fields.cookTime, isEmpty);
        expect(reloaded.fields.totalTime, isEmpty);
        expect(reloaded.fields.source, isEmpty);
        expect(reloaded.fields.notes, 'Dec 4, Sous Chef: ${build.summary}');
      });

      offlineTest('each chat request contains fresh canonical text with supported known-yield nutrition', () async {
        final h = await _NativeFixture.create();
        final fields = sousChefFieldsWith(sousChefOriginalFixture().fields, {
          'servings': '8',
        });
        Future<core.Nutrition> totals(String kcal) async =>
            (await core.applyNutritionEdit(
              ingredients: fields.ingredients,
              makes: fields.servings,
              perServing: false,
              values: [kcal, '80', '160', '40', '8', '400'],
              remove: false,
              confirm: false,
            ))!;
        final original = await h.seed(
          sousChefFieldsWith(fields, {
            'nutrition': nutritionToJson(await totals('800')),
          }),
        );
        final expectedFirst = await core.exportText(recipe: original);
        expect(expectedFirst, startsWith('Recipe Book Text v1\n'));
        expect(
          expectedFirst,
          contains(
            'Section: Nutrition per serving (Entered manually, 8 servings): 100 kcal',
          ),
        );
        final model = _OfflineChatModel();
        final sessions = SousChefSessions(
          store: h.store,
          model: model,
          prompts: Future.value(
            const SousChefPrompts(
              chat: 'Synthetic chat rules',
              build: 'Synthetic build rules',
            ),
          ),
        );
        addTearDown(sessions.dispose);
        // Use the production default exporter and native scale formatter.
        final chat = sessions.open(original, scaleHalfSteps: 5, stepIndex: 1);
        chat.setComposerText('First synthetic question.');
        await chat.send();
        expect(model.requests, hasLength(1));
        String context(SousChefChatRequest request) =>
            request.body['input'][0]['content'][0]['text'] as String;
        Future<String> expectedContext(
          core.Recipe recipe,
          String text, {
          String nutrition =
              'Recipe nutrition is per serving and unchanged by scale.',
        }) async {
          final scaled = await core.scaleRecipeView(
            fields: recipe.fields,
            scale: 5,
          );
          return [
            'Original recipe (1×):\n$text',
            nutrition,
            'Viewing 2.5×',
            'Ingredients shown at 2.5×:\n${sousChefScaledIngredients(recipe.fields, scaled.quantities)}',
            'Current step 2 of ${recipe.fields.steps.length}:\n${recipe.fields.steps[1]}',
          ].join('\n\n');
        }

        final first = context(model.requests.first);
        expect(first, await expectedContext(original, expectedFirst));
        expect(model.requests.first.body['store'], isFalse);

        final changed = await h.store.saveRecipe(
          base: original,
          fields: sousChefFieldsWith(original.fields, {
            'title': 'Fresh synthetic title',
            'notes': 'Fresh synthetic notes.',
            'source': 'Fresh synthetic source.',
            'nutrition': nutritionToJson(await totals('1600')),
          }),
          preserveText: true,
        );
        final fresh = (await h.repository.detail(changed.id))!;
        final expectedFresh = await core.exportText(recipe: fresh);
        expect(
          expectedFresh,
          contains(
            'Section: Nutrition per serving (Entered manually, 8 servings): 200 kcal',
          ),
        );
        expect(expectedFresh, contains('Fresh synthetic notes.'));
        expect(expectedFresh, contains('Fresh synthetic source.'));
        // The original route object is deliberately not replaced or reopened.
        chat.setComposerText('Second synthetic question.');
        await chat.send();
        expect(model.requests, hasLength(2));
        expect(
          context(model.requests.last),
          await expectedContext(fresh, expectedFresh),
        );
        expect(context(model.requests.last), isNot(first));
        expect(model.requests.last.recipe.revision, fresh.revision);
        expect(chat.recipeTitle, fresh.fields.title);

        final unknownNutrition = await core.applyNutritionEdit(
          ingredients: fresh.fields.ingredients,
          makes: '',
          perServing: false,
          values: ['1600', '80', '160', '40', '8', '400'],
          remove: false,
          confirm: false,
        );
        expect(unknownNutrition!.basis, 'recipe');
        expect(unknownNutrition.servings, isNull);
        final unknown = await h.store.saveRecipe(
          base: fresh,
          fields: sousChefFieldsWith(fresh.fields, {
            'servings': '',
            'nutrition': nutritionToJson(unknownNutrition),
          }),
          preserveText: true,
        );
        final unknownText = await core.exportText(recipe: unknown);
        chat.setComposerText('How does the nutrition apply?');
        await chat.send();
        expect(model.requests, hasLength(3));
        expect(
          context(model.requests.last),
          await expectedContext(
            unknown,
            unknownText,
            nutrition: 'Recipe nutrition is for the original whole recipe (1×); per-serving nutrition is unavailable because the yield is unknown.',
          ),
        );
        expect(
          context(model.requests.last),
          isNot(
            contains('Recipe nutrition is per serving and unchanged by scale.'),
          ),
        );
      });
    },
    skip: bridge == null
        ? 'Set COOKDEX_TEST_RELEASE_BRIDGE for disposable native integration.'
        : false,
  );
}
