import 'dart:convert';

import 'package:cookdex/editor_model.dart';
import 'package:cookdex/sous_chef_build.dart';
import 'package:cookdex/sous_chef_protocol.dart';
import 'package:cookdex/src/rust/api.dart' as core;
import 'package:flutter_test/flutter_test.dart';

core.Recipe sousChefOriginalFixture({core.Nutrition? nutrition}) => core.Recipe(
  id: 'synthetic-sous-chef-original',
  favorite: true,
  revision: 7,
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-12-01T00:00:00Z',
  fields: core.RecipeFields(
    title: 'Synthetic rolls',
    description: '  A soft  crumb.  ',
    servings: '8 rolls',
    prepTime: 'about 10 minutes',
    cookTime: 'roughly 1 hour',
    totalTime: 'About 70 min',
    source: 'Family  recipe card',
    tags: const ['Family   Baking', 'Mixed Case'],
    notes: 'Keep  these notes.\n  Cool the bowl.  ',
    ingredients: const [
      core.Ingredient(
        amount: core.Amount.rational(numerator: 1, denominator: 1),
        unit: 'cup',
        name: 'sugar',
        prepNote: '',
        optional: false,
        section: 'Dough',
      ),
      core.Ingredient(
        amount: core.Amount.rational(numerator: 17, denominator: 50),
        unit: 'cups',
        name: 'Bread   flour',
        prepNote: ' sifted  gently ',
        optional: false,
        section: 'Dough',
      ),
      core.Ingredient(
        amount: core.Amount.rational(numerator: 1, denominator: 1),
        unit: 'cup',
        name: 'raisins',
        prepNote: 'soaked',
        optional: true,
        section: 'Filling',
      ),
    ],
    steps: const [
      '  Mix  gently.\nKeep the bowl cold.  ',
      'Bake for 20 minutes.',
      'Rest on the tray.',
    ],
    nutrition: nutrition,
  ),
);

core.RecipeFields sousChefFieldsWith(
  core.RecipeFields original,
  Map<String, dynamic> changes,
) => recipeFromJson({
  ...recipeToJson(sousChefOriginalFixture()),
  'fields': {...recipeFieldsToJson(original), ...changes},
}).fields;

core.Recipe sousChefCaptionOriginalFixture({
  core.Amount amount = const core.Amount.rational(numerator: 1, denominator: 1),
  String unit = 'tsp',
  String prepNote = '',
  String section = '',
  bool optional = false,
}) => core.Recipe(
  id: 'synthetic-sous-chef-caption',
  favorite: false,
  revision: 1,
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-12-01T00:00:00Z',
  fields: core.RecipeFields(
    title: 'Salt preparation',
    description: '',
    servings: '4',
    prepTime: '',
    cookTime: '',
    totalTime: '',
    source: '',
    tags: const [],
    notes: '',
    ingredients: [
      core.Ingredient(
        amount: amount,
        unit: unit,
        name: 'kosher salt',
        prepNote: prepNote,
        optional: optional,
        section: section,
      ),
    ],
    steps: const ['Stir the salt into the dish.'],
  ),
);

Map<String, dynamic> sousChefOutputFixture(
  core.Recipe original, {
  SousChefMake make = SousChefMake.update,
}) {
  final before = sousChefWrittenRecipe(original.fields);
  final recipe = jsonDecode(jsonEncode(before)) as Map<String, dynamic>;
  final ingredients = recipe['ingredients'] as List;
  final steps = recipe['steps'] as List;
  ingredients[0]['amount'] = '1/2';
  ingredients[2] = {
    'amount': '1',
    'unit': 'tsp',
    'name': 'cinnamon',
    'prepNote': '',
    'section': 'Filling',
    'optional': false,
  };
  steps[1] = 'Bake until fragrant.';
  steps[2] = 'Cool before serving.';
  recipe['description'] = 'A cinnamon filling.';
  if (make == SousChefMake.newRecipe) {
    recipe['title'] = 'Cinnamon synthetic rolls';
  }
  return {
    'recipe': recipe,
    'summary': 'Sugar reduced; cinnamon replaces raisins; bake and cool instructions changed.',
  };
}

core.Amount _amount(String value) {
  if (value.isEmpty) return const core.Amount.unspecified();
  if (value == 'to taste') return const core.Amount.toTaste();
  final parts = value.split('/');
  return core.Amount.rational(
    numerator: int.parse(parts[0]),
    denominator: parts.length == 1 ? 1 : int.parse(parts[1]),
  );
}

/// Deliberately normalizes every row, so tests detect reusing its rendition of
/// an unchanged ingredient or step instead of the original canonical object.
Future<core.Candidate> sousChefFakeCandidate(String written) async {
  final raw = jsonDecode(written) as Map<String, dynamic>;
  String normalize(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');
  return core.Candidate(
    recipe: core.Recipe(
      id: 'synthetic-candidate',
      favorite: false,
      revision: 1,
      createdAt: '2026-12-04T00:00:00Z',
      updatedAt: '2026-12-04T00:00:00Z',
      fields: core.RecipeFields(
        title: normalize(raw['title'] as String),
        description: normalize(raw['description'] as String),
        servings: raw['servings'] as String,
        prepTime: '10 min',
        cookTime: '60 min',
        totalTime: '70 min',
        source: normalize(raw['source'] as String),
        tags: (raw['tags'] as List).cast<String>().map(normalize).toList(),
        notes: normalize(raw['notes'] as String),
        steps: (raw['steps'] as List).cast<String>().map(normalize).toList(),
        ingredients: [
          for (final row in raw['ingredients'] as List)
            core.Ingredient(
              amount: _amount(row['amount'] as String),
              unit: normalize(row['unit'] as String),
              name: normalize(row['name'] as String),
              prepNote: normalize(row['prepNote'] as String),
              optional: row['optional'] as bool,
              section: normalize(row['section'] as String),
            ),
        ],
      ),
    ),
    warnings: const [],
    ingredientSources: const [],
  );
}

/// Pure tests provide quantity labels without loading the native bridge. The
/// native editor group separately checks the production fraction/unit renderer.
Future<List<String>> sousChefFakeQuantities(core.RecipeFields fields) async => [
  for (final row in fields.ingredients)
    [
      sousChefAmount(row.amount),
      row.unit,
    ].where((part) => part.isNotEmpty).join(' '),
];

Future<SousChefBuildResult> sousChefBuildFixture(
  core.Recipe original, {
  SousChefMake make = SousChefMake.update,
}) => validateSousChefBuild(
  sousChefOutputFixture(original, make: make),
  SousChefBuildRequest(body: const {}, original: original, make: make),
  parse: sousChefFakeCandidate,
  formatQuantities: sousChefFakeQuantities,
  validateFields: (_) async {},
  date: DateTime(2026, 12, 4),
);

void main() {
  for (final (name, original, field, replacement, captionOld) in [
    (
      'blank prep uses the full old ingredient',
      sousChefCaptionOriginalFixture(),
      'prepNote',
      'add gradually',
      '1 tsp kosher salt',
    ),
    (
      'blank unit retains the full old prep and optional label',
      sousChefCaptionOriginalFixture(
        unit: '',
        prepNote: 'finely ground',
        optional: true,
      ),
      'unit',
      'tsp',
      '1 kosher salt (finely ground) (optional)',
    ),
    (
      'blank amount and unit use the full old ingredient',
      sousChefCaptionOriginalFixture(
        amount: const core.Amount.unspecified(),
        unit: '',
      ),
      'amount',
      '1',
      'kosher salt',
    ),
    (
      'blank section uses the full old ingredient',
      sousChefCaptionOriginalFixture(),
      'section',
      'Seasoning',
      '1 tsp kosher salt',
    ),
    (
      'nonempty old quantity stays narrowed',
      sousChefCaptionOriginalFixture(),
      'amount',
      '2',
      '1 tsp',
    ),
    (
      'blank amount with a nonempty old quantity stays narrowed',
      sousChefCaptionOriginalFixture(amount: const core.Amount.unspecified()),
      'amount',
      '1',
      'tsp',
    ),
    (
      'nonempty old unit stays narrowed',
      sousChefCaptionOriginalFixture(),
      'unit',
      'tbsp',
      'tsp',
    ),
    (
      'nonempty old prep stays narrowed',
      sousChefCaptionOriginalFixture(prepNote: 'finely ground'),
      'prepNote',
      'coarsely ground',
      'finely ground',
    ),
    (
      'nonempty old section stays narrowed',
      sousChefCaptionOriginalFixture(section: 'Dough'),
      'section',
      'Finishing',
      'Dough',
    ),
  ]) {
    test('ingredient Changed caption: $name', () async {
      final originalJson = jsonEncode(recipeToJson(original));
      final before = sousChefWrittenRecipe(original.fields);
      final raw = sousChefWrittenRecipe(original.fields);
      raw['ingredients'][0][field] = replacement;
      final result = await validateSousChefBuild(
        {'recipe': raw, 'summary': 'Adjust the salt ingredient.'},
        SousChefBuildRequest(
          body: const {},
          original: original,
          make: SousChefMake.update,
        ),
        parse: sousChefFakeCandidate,
        formatQuantities: sousChefFakeQuantities,
        validateFields: (_) async {},
        date: DateTime(2026, 12, 5),
      );
      expect(result.marks, hasLength(1));
      final mark = result.marks.single;
      expect(mark.field, 'ingredients');
      expect(mark.kind, 'changed');
      expect(mark.oldIndex, 0);
      expect(mark.newIndex, 0);
      expect(mark.caption, 'Changed · was $captionOld');
      expect(jsonDecode(mark.oldText), before['ingredients'][0]);
      expect(
        sousChefWrittenRecipe(result.fields)['ingredients'][0][field],
        replacement,
      );
      expect(jsonEncode(recipeToJson(original)), originalJson);
    });
  }

  test('whitespace-only output is a no-op before canonical parsing', () async {
    final original = sousChefOriginalFixture();
    Object? trim(Object? value) => switch (value) {
      String() => value.trim().replaceAll(RegExp(r'\s+'), ' '),
      List() => value.map(trim).toList(),
      Map() => {
        for (final entry in value.entries) entry.key: trim(entry.value),
      },
      _ => value,
    };
    final raw = Map<String, dynamic>.from(
      trim(sousChefWrittenRecipe(original.fields))! as Map,
    );
    await expectLater(
      validateSousChefBuild(
        {'recipe': raw, 'summary': ''},
        SousChefBuildRequest(
          body: const {},
          original: original,
          make: SousChefMake.update,
        ),
        parse: (_) async => throw StateError('Whitespace is not an edit'),
      ),
      throwsA(isA<SousChefNothingToChange>()),
    );
  });

  test('whitespace-only neighboring content retains the original canonical objects', () async {
    final original = sousChefOriginalFixture();
    final raw = sousChefWrittenRecipe(original.fields);
    raw['description'] = 'A soft crumb.';
    raw['notes'] = 'Keep these notes. Cool the bowl.';
    raw['steps'][0] = 'Mix gently. Keep the bowl cold.';
    raw['ingredients'][1]['name'] = 'Bread flour';
    raw['ingredients'][1]['prepNote'] = 'sifted gently';
    raw['ingredients'][0]['amount'] = '1/2';
    final result = await validateSousChefBuild(
      {'recipe': raw, 'summary': 'Use less sugar.'},
      SousChefBuildRequest(
        body: const {},
        original: original,
        make: SousChefMake.update,
      ),
      parse: sousChefFakeCandidate,
      formatQuantities: sousChefFakeQuantities,
      validateFields: (_) async {},
      date: DateTime(2026, 12, 4),
    );
    expect(result.fields.description, original.fields.description);
    expect(
      result.fields.notes,
      '${original.fields.notes}\nDec 4, Sous Chef: Use less sugar.',
    );
    expect(result.fields.steps[0], original.fields.steps[0]);
    expect(result.fields.ingredients[1], same(original.fields.ingredients[1]));
    expect(result.marks, hasLength(1));
    expect(result.marks.single.caption, 'Changed · was 1 cup');
  });

  test(
    'canonical normalization that removes the only difference is still a no-op',
    () async {
      final original = sousChefOriginalFixture();
      final raw = sousChefWrittenRecipe(original.fields);
      raw['ingredients'][0]['amount'] = '2/2';
      await expectLater(
        validateSousChefBuild(
          {'recipe': raw, 'summary': 'Equivalent amount spelling.'},
          SousChefBuildRequest(
            body: const {},
            original: original,
            make: SousChefMake.update,
          ),
          parse: (_) async => core.Candidate(
            recipe: original,
            warnings: const [],
            ingredientSources: const [],
          ),
          formatQuantities: sousChefFakeQuantities,
          validateFields: (_) async {},
        ),
        throwsA(isA<SousChefNothingToChange>()),
      );
    },
  );

  test(
    'unagreed edits reach review with captions instead of being rejected',
    () async {
      final original = sousChefOriginalFixture();
      final raw = sousChefWrittenRecipe(original.fields);
      raw['prepTime'] = '12 min';
      raw['steps'][0] = 'Mix gently, then chill for 2 hours.';
      final result = await validateSousChefBuild(
        {'recipe': raw, 'summary': 'The provider made extra edits.'},
        SousChefBuildRequest(
          body: const {},
          original: original,
          make: SousChefMake.update,
        ),
        parse: sousChefFakeCandidate,
        formatQuantities: sousChefFakeQuantities,
        validateFields: (_) async {},
      );
      expect(result.fields.prepTime, '12 min');
      expect(result.marks.map((mark) => mark.field), ['prepTime', 'steps']);
      expect(result.marks.map((mark) => mark.kind), everyElement('changed'));
      expect(result.marks.first.caption, 'Changed · was about 10 minutes');
      expect(result.marks.last.oldText, original.fields.steps.first);
    },
  );

  test(
    'true insertion and deletion produce Added and Removed captions',
    () async {
      final original = sousChefOriginalFixture();
      final raw = sousChefWrittenRecipe(original.fields);
      (raw['ingredients'] as List).removeAt(2);
      (raw['steps'] as List).insert(1, 'Fold in the filling.');
      final result = await validateSousChefBuild(
        {
          'recipe': raw,
          'summary': 'Remove raisins and add the filling instruction.',
        },
        SousChefBuildRequest(
          body: const {},
          original: original,
          make: SousChefMake.update,
        ),
        parse: sousChefFakeCandidate,
        formatQuantities: sousChefFakeQuantities,
        validateFields: (_) async {},
      );
      expect(result.marks, hasLength(2));
      expect(result.marks.first.kind, 'removed');
      expect(result.marks.first.oldIndex, 2);
      expect(result.marks.first.newIndex, isNull);
      expect(
        result.marks.first.caption,
        'Removed · 1 cup raisins (soaked) (optional)',
      );
      expect(result.marks.last.kind, 'added');
      expect(result.marks.last.newIndex, 1);
      expect(result.marks.last.oldIndex, isNull);
      expect(result.marks.last.caption, 'Added');
      expect(
        result.fields.ingredients[1],
        same(original.fields.ingredients[1]),
      );
      expect(result.fields.steps[2], original.fields.steps[1]);
    },
  );

  for (final make in SousChefMake.values) {
    for (final titleOnly in [false, true]) {
      test(
        'no-op build ($make, titleOnly=$titleOnly) never adds provenance or opens review',
        () async {
          final original = sousChefOriginalFixture();
          final raw = sousChefWrittenRecipe(original.fields);
          if (titleOnly) raw['title'] = 'A new name';
          await expectLater(
            validateSousChefBuild(
              {'recipe': raw, 'summary': ''},
              SousChefBuildRequest(
                body: const {},
                original: original,
                make: make,
              ),
              parse: (_) async =>
                  throw StateError('No-op must stop before parsing'),
              validateFields: (_) async =>
                  throw StateError('No-op must stop before credit'),
            ),
            throwsA(isA<SousChefNothingToChange>()),
          );
        },
      );
    }
  }

  test(
    'update title and tags are owned by the app, independent of the response',
    () async {
      for (final make in SousChefMake.values) {
        final original = sousChefOriginalFixture();
        final output = sousChefOutputFixture(original, make: make);
        output['recipe']['title'] = 'Provider title';
        output['recipe']['tags'] = ['Provider tag'];
        final frozen = jsonEncode(output);
        final result = await validateSousChefBuild(
          output,
          SousChefBuildRequest(body: const {}, original: original, make: make),
          parse: sousChefFakeCandidate,
          formatQuantities: sousChefFakeQuantities,
          validateFields: (_) async {},
        );
        expect(
          result.fields.title,
          make == SousChefMake.update
              ? original.fields.title
              : 'Provider title',
        );
        expect(result.fields.tags, original.fields.tags);
        expect(result.fields.tags, isNot(same(original.fields.tags)));
        expect(
          result.marks.where((mark) => mark.field == 'title'),
          make == SousChefMake.update ? isEmpty : hasLength(1),
        );
        expect(result.marks.where((mark) => mark.field == 'tags'), isEmpty);
        expect(jsonEncode(output), frozen);
      }
    },
  );

  test(
    'only misplaced added ingredients move, with captions on their final rows',
    () async {
      final original = sousChefOriginalFixture();
      final output = sousChefOutputFixture(original);
      final rows = output['recipe']['ingredients'] as List;
      rows.addAll([
        {
          'amount': '1',
          'unit': 'cup',
          'name': 'pumpkin',
          'prepNote': '',
          'section': ' Dough ',
          'optional': false,
        },
        {
          'amount': '1',
          'unit': 'tsp',
          'name': 'spice',
          'prepNote': '',
          'section': 'Dough',
          'optional': false,
        },
        {
          'amount': '1',
          'unit': 'cup',
          'name': 'cream',
          'prepNote': '',
          'section': 'Glaze',
          'optional': false,
        },
      ]);
      final frozen = jsonEncode(output);
      final result = await validateSousChefBuild(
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
      expect(result.fields.ingredients.map((i) => i.name), [
        'sugar',
        'Bread   flour',
        'pumpkin',
        'spice',
        'cinnamon',
        'cream',
      ]);
      expect(
        result.fields.ingredients[1],
        same(original.fields.ingredients[1]),
      );
      expect(
        result.marks
            .where((m) => m.field == 'ingredients' && m.kind == 'added')
            .map((m) => m.newIndex),
        [2, 3, 5],
      );
      expect(
        result.marks.where((m) => m.kind == 'added').map((m) => m.caption),
        everyElement('Added'),
      );
      expect(
        jsonEncode(output),
        frozen,
        reason: 'Preserve the exact provider output as evidence',
      );
    },
  );

  test(
    'an addition already inside its section keeps its exact placement',
    () async {
      final original = sousChefOriginalFixture();
      final output = sousChefOutputFixture(original);
      final rows = output['recipe']['ingredients'] as List;
      rows.insert(1, {
        'amount': '1',
        'unit': 'cup',
        'name': 'pumpkin',
        'prepNote': '',
        'section': 'Dough',
        'optional': false,
      });
      final result = await validateSousChefBuild(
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
      expect(result.fields.ingredients.map((i) => i.name), [
        'sugar',
        'pumpkin',
        'Bread   flour',
        'cinnamon',
      ]);
      expect(
        result.marks
            .singleWhere((m) => m.field == 'ingredients' && m.kind == 'added')
            .newIndex,
        1,
      );
    },
  );

  for (final make in SousChefMake.values) {
    test(
      'servings-only ${make.name} reaches review with its caption',
      () async {
        final original = recipeFromJson({
          ...recipeToJson(sousChefOriginalFixture()),
          'fields': {
            ...recipeFieldsToJson(sousChefOriginalFixture().fields),
            'servings': '1 loaf (10 slices)',
          },
        });
        core.RecipeFields? validated;
        final result = await validateSousChefBuild(
          {
            'recipe': {
              ...sousChefWrittenRecipe(original.fields),
              'servings': '12 muffins',
            },
            'summary': 'Makes 12 muffins.',
          },
          SousChefBuildRequest(body: const {}, original: original, make: make),
          parse: sousChefFakeCandidate,
          formatQuantities: sousChefFakeQuantities,
          validateFields: (fields) async => validated = fields,
        );
        expect(identical(validated, result.fields), isTrue);
        expect(result.fields.servings, '12 muffins');
        expect(original.fields.servings, '1 loaf (10 slices)');
        expect(result.marks, hasLength(1));
        expect(result.marks.single.field, 'servings');
        expect(result.marks.single.caption, 'Changed · was 1 loaf (10 slices)');
      },
    );

    test(
      'build ${make.name} preserves unchanged canonical fields and creates the exact credit',
      () async {
        final original = sousChefOriginalFixture();
        final before = jsonEncode(recipeToJson(original));
        core.RecipeFields? validated;
        final output = sousChefOutputFixture(original, make: make);
        final result = await validateSousChefBuild(
          output,
          SousChefBuildRequest(
            body: const {'scaleHalfSteps': 4},
            original: original,
            make: make,
          ),
          parse: sousChefFakeCandidate,
          formatQuantities: sousChefFakeQuantities,
          validateFields: (fields) async => validated = fields,
          date: DateTime(2026, 12, 4),
        );
        expect(identical(validated, result.fields), isTrue);
        expect(
          result.fields.title,
          make == SousChefMake.update
              ? original.fields.title
              : 'Cinnamon synthetic rolls',
        );
        expect(result.fields.servings, '8 rolls');
        expect(result.fields.tags, original.fields.tags);
        expect(result.fields.prepTime, original.fields.prepTime);
        expect(result.fields.cookTime, original.fields.cookTime);
        expect(result.fields.totalTime, original.fields.totalTime);
        expect(result.fields.source, original.fields.source);
        expect(
          identical(
            result.fields.ingredients[1],
            original.fields.ingredients[1],
          ),
          isTrue,
        );
        expect(result.fields.steps[0], original.fields.steps[0]);
        expect(
          result.fields.ingredients[0].amount,
          const core.Amount.rational(numerator: 1, denominator: 2),
        );
        expect(result.fields.ingredients[2].name, 'cinnamon');
        final prefix = make == SousChefMake.newRecipe
            ? 'Adapted from Synthetic rolls with Sous Chef: '
            : 'Dec 4, Sous Chef: ';
        expect(
          result.fields.notes,
          '${original.fields.notes}\n$prefix${output['summary']}',
        );
        expect(jsonEncode(recipeToJson(original)), before);
      },
    );
  }

  test(
    'replacement captions use the original text and count each edit once',
    () async {
      final result = await sousChefBuildFixture(
        sousChefOriginalFixture(),
        make: SousChefMake.newRecipe,
      );
      expect(result.marks.first.caption, 'Changed · was Synthetic rolls');
      expect(
        result.marks
            .firstWhere((m) => m.field == 'ingredients' && m.kind == 'changed')
            .caption,
        'Changed · was 1 cup',
      );
      expect(
        result.marks
            .firstWhere((m) => m.field == 'ingredients' && m.oldIndex == 2)
            .caption,
        'Changed · was 1 cup raisins (soaked) (optional)',
      );
      expect(result.marks, hasLength(6));
      expect(result.marks.every((m) => m.kind == 'changed'), isTrue);
      expect(
        result.marks
            .firstWhere((m) => m.field == 'steps' && m.kind == 'changed')
            .oldText,
        'Bake for 20 minutes.',
      );
    },
  );

  final invalid = <String, void Function(Map<String, dynamic>)>{
    'unknown envelope key': (o) => o['other'] = true,
    'missing summary': (o) => o.remove('summary'),
    'empty summary': (o) => o['summary'] = '  ',
    'multiline summary': (o) => o['summary'] = 'First\nSecond',
    'oversized summary': (o) => o['summary'] = 'x' * 1001,
    'unknown recipe key': (o) => (o['recipe'] as Map)['nutrition'] = {},
    'missing recipe key': (o) => (o['recipe'] as Map).remove('description'),
    'non-ok status': (o) => o['recipe']['status'] = 'error',
    'provider reason': (o) => o['recipe']['reason'] = 'Guess',
    'non-text servings': (o) => o['recipe']['servings'] = 16,
    'guessed fields': (o) => o['recipe']['aiGuessedFields'] = ['servings'],
    'guessed steps': (o) => o['recipe']['aiGuessedSteps'] = [0],
    'legacy marks envelope': (o) => o['marks'] = [],
    'empty step': (o) => o['recipe']['steps'][1] = '  ',
    'ingredient unknown key': (o) =>
        o['recipe']['ingredients'][2]['other'] = true,
    'ingredient optional not boolean': (o) =>
        o['recipe']['ingredients'][2]['optional'] = 'false',
  };
  for (final entry in invalid.entries) {
    test('rejects ${entry.key} before parsing or saving', () async {
      final original = sousChefOriginalFixture();
      final output = sousChefOutputFixture(original);
      entry.value(output);
      var parsed = false, validated = false;
      await expectLater(
        validateSousChefBuild(
          output,
          SousChefBuildRequest(
            body: const {},
            original: original,
            make: SousChefMake.update,
          ),
          parse: (text) {
            parsed = true;
            return sousChefFakeCandidate(text);
          },
          formatQuantities: sousChefFakeQuantities,
          validateFields: (_) async {
            validated = true;
          },
        ),
        throwsFormatException,
      );
      expect(parsed, isFalse);
      expect(validated, isFalse);
    });
  }

  for (final kind in ['added', 'removed', 'changed']) {
    test('scalar $kind is derived from before/after emptiness', () async {
      final fixture = sousChefOriginalFixture();
      final original = core.Recipe(
        id: fixture.id,
        favorite: fixture.favorite,
        revision: fixture.revision,
        createdAt: fixture.createdAt,
        updatedAt: fixture.updatedAt,
        fields: sousChefFieldsWith(fixture.fields, {
          'description': kind == 'added' ? '' : 'Before',
        }),
      );
      final output = sousChefOutputFixture(original);
      output['recipe']['description'] = kind == 'removed' ? '' : 'After';
      final result = await validateSousChefBuild(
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
      final mark = result.marks.singleWhere((m) => m.field == 'description');
      expect(mark.kind, kind);
      expect(
        mark.caption,
        kind == 'added'
            ? 'Added'
            : kind == 'removed'
            ? 'Removed · Before'
            : 'Changed · was Before',
      );
    });
  }

  test('canonical parsing warnings and lost rows are not accepted', () async {
    final original = sousChefOriginalFixture();
    final output = sousChefOutputFixture(original);
    final request = SousChefBuildRequest(
      body: const {},
      original: original,
      make: SousChefMake.update,
    );
    for (final warn in [true, false]) {
      await expectLater(
        validateSousChefBuild(
          output,
          request,
          parse: (text) async {
            final candidate = await sousChefFakeCandidate(text);
            final fields = warn
                ? candidate.recipe.fields
                : sousChefFieldsWith(candidate.recipe.fields, {
                    'steps': ['Lost rows'],
                  });
            return core.Candidate(
              recipe: core.Recipe(
                id: candidate.recipe.id,
                fields: fields,
                favorite: false,
                revision: 1,
                createdAt: candidate.recipe.createdAt,
                updatedAt: candidate.recipe.updatedAt,
              ),
              warnings: warn ? ['Synthetic parse warning'] : const [],
              ingredientSources: const [],
            );
          },
          formatQuantities: sousChefFakeQuantities,
          validateFields: (_) async {},
        ),
        throwsFormatException,
      );
    }
  });

  test(
    'final canonical validation sees appended credit and can reject it',
    () async {
      final original = sousChefOriginalFixture();
      final error = StateError('Synthetic canonical bound');
      await expectLater(
        validateSousChefBuild(
          sousChefOutputFixture(original),
          SousChefBuildRequest(
            body: const {},
            original: original,
            make: SousChefMake.update,
          ),
          parse: sousChefFakeCandidate,
          formatQuantities: sousChefFakeQuantities,
          date: DateTime(2026, 12, 4),
          validateFields: (fields) async {
            expect(fields.notes, contains('Dec 4, Sous Chef:'));
            expect(fields.ingredients[1], same(original.fields.ingredients[1]));
            throw error;
          },
        ),
        throwsA(same(error)),
      );
    },
  );
}
