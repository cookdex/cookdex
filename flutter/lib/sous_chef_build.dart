import 'dart:convert';

import 'fraction_display.dart';
import 'sous_chef_diff.dart';
import 'sous_chef_protocol.dart';
import 'src/rust/api.dart' as core;

const sousChefNothingToChangeMessage =
    'Nothing to change yet. Ask Sous Chef for a change first.';

class SousChefNothingToChange implements Exception {
  const SousChefNothingToChange();
}

class SousChefMark {
  const SousChefMark({
    required this.field,
    required this.kind,
    required this.oldIndex,
    required this.newIndex,
    required this.oldText,
    required this.caption,
  });
  final String field, kind, oldText, caption;
  final int? oldIndex, newIndex;
}

class SousChefBuildResult {
  const SousChefBuildResult({
    required this.original,
    required this.make,
    required this.fields,
    required this.marks,
    required this.summary,
  });
  final core.Recipe original;
  final SousChefMake make;
  final core.RecipeFields fields;
  final List<SousChefMark> marks;
  final String summary;
}

const _scalars = [
  'title',
  'description',
  'servings',
  'prepTime',
  'cookTime',
  'totalTime',
  'source',
  'notes',
];
Never _invalid() =>
    throw const FormatException('Invalid Sous Chef recipe build.');

/// Only added lines in a separate block of an existing section may move.
/// All other lines retain their relative order, including marked changes.
List<int> _ingredientOrder(
  List<core.Ingredient> ingredients,
  List<SousChefMark> marks,
  core.RecipeFields original,
) {
  final added = {
    for (final mark in marks)
      if (mark.field == 'ingredients' && mark.kind == 'added') mark.newIndex!,
  };
  final existing = original.ingredients.map((i) => i.section).toSet();
  final displaced = <String, List<int>>{};
  var start = 0;
  while (start < ingredients.length) {
    final section = ingredients[start].section;
    var end = start + 1;
    while (end < ingredients.length && ingredients[end].section == section) {
      end++;
    }
    if (existing.contains(section) &&
        !List.generate(
          end - start,
          (i) => start + i,
        ).any((i) => !added.contains(i)) &&
        List.generate(
          ingredients.length,
          (i) => i,
        ).any((i) => !added.contains(i) && ingredients[i].section == section)) {
      displaced
          .putIfAbsent(section, () => [])
          .addAll(List.generate(end - start, (i) => start + i));
    }
    start = end;
  }
  final moving = displaced.values.expand((indices) => indices).toSet();
  final kept = [
    for (var i = 0; i < ingredients.length; i++)
      if (!moving.contains(i)) i,
  ];
  final last = <String, int>{};
  for (final i in kept) {
    last[ingredients[i].section] = i;
  }
  return [
    for (final i in kept) ...[
      i,
      if (last[ingredients[i].section] == i)
        ...?displaced[ingredients[i].section],
    ],
  ];
}

bool _onlyTitleDiffers(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) => before.keys
    .where((key) => key != 'title')
    .every((key) => sousChefSame(before[key], after[key]));

String _ingredientText(Map value, {String? quantity}) => [
  if (quantity != null && quantity.isNotEmpty) displayFractions(quantity),
  if (quantity == null) ...[
    if ((value['amount'] as String).isNotEmpty)
      displayFractions(value['amount'] as String),
    if ((value['unit'] as String).isNotEmpty) value['unit'],
  ],
  value['name'],
  if ((value['prepNote'] as String).isNotEmpty) '(${value['prepNote']})',
  if (value['optional'] == true) '(optional)',
].join(' ');

/// Validate recipe structure, then derive review captions from actual content.
/// Whitespace-only matches carry their original canonical objects through.
Future<SousChefBuildResult> validateSousChefBuild(
  Map<String, dynamic> output,
  SousChefBuildRequest request, {
  Future<core.Candidate> Function(String written)? parse,
  Future<void> Function(core.RecipeFields fields)? validateFields,
  Future<List<String>> Function(core.RecipeFields fields)? formatQuantities,
  DateTime? date,
}) async {
  if (output.length != 2 ||
      !output.keys.every(const {'recipe', 'summary'}.contains)) {
    _invalid();
  }
  final supplied = output['recipe'], summary = output['summary'];
  if (supplied is! Map<String, dynamic>) _invalid();
  final raw = Map<String, dynamic>.from(supplied);
  if (summary is! String || summary.length > 1000 || summary.contains('\n')) {
    _invalid();
  }
  final before = sousChefWrittenRecipe(request.original.fields);
  if (raw.length != before.length || !raw.keys.every(before.containsKey)) {
    _invalid();
  }
  for (final key in [..._scalars, 'status', 'reason']) {
    if (raw[key] is! String) _invalid();
  }
  if (request.make == SousChefMake.update) raw['title'] = before['title'];
  raw['tags'] = before['tags'];
  for (final field in _scalars) {
    if (sousChefSame(raw[field], before[field])) raw[field] = before[field];
  }
  final onlyTitleDiffers = _onlyTitleDiffers(before, raw);
  if (raw['status'] != 'ok' ||
      raw['reason'] != '' ||
      raw['title'].trim().isEmpty ||
      !sousChefSame(raw['aiGuessedFields'], const []) ||
      !sousChefSame(raw['aiGuessedSteps'], const [])) {
    _invalid();
  }
  final ingredients = raw['ingredients'], steps = raw['steps'];
  if (ingredients is! List ||
      steps is! List ||
      steps.any((s) => s is! String || s.trim().isEmpty)) {
    _invalid();
  }
  for (final i in ingredients) {
    if (i is! Map ||
        i.length != 6 ||
        !i.keys.every(
          const {
            'amount',
            'unit',
            'name',
            'prepNote',
            'section',
            'optional',
          }.contains,
        ) ||
        i['optional'] is! bool ||
        [
          'amount',
          'unit',
          'name',
          'prepNote',
          'section',
        ].any((k) => i[k] is! String) ||
        (i['name'] as String).trim().isEmpty) {
      _invalid();
    }
  }
  if (onlyTitleDiffers) throw const SousChefNothingToChange();
  if (summary.trim().isEmpty) _invalid();
  final candidate =
      await (parse ??
          ((written) =>
              core.smartCreateCandidate(written: written)))(jsonEncode(raw));
  final normalized = candidate.recipe.fields;
  if (candidate.warnings.isNotEmpty ||
      normalized.ingredients.length != ingredients.length ||
      normalized.steps.length != steps.length) {
    _invalid();
  }
  final marks = <SousChefMark>[];
  final preserved = <String, Map<int, int>>{};
  for (final field in ['ingredients', 'steps']) {
    final a = before[field] as List, b = raw[field] as List;
    preserved[field] = {};
    for (final (old, next) in sousChefAlign(a, b)) {
      if (old != null && next != null && sousChefSame(a[old], b[next])) {
        preserved[field]![next] = old;
      } else if (old == null) {
        marks.add(
          SousChefMark(
            field: field,
            kind: 'added',
            oldIndex: null,
            newIndex: next,
            oldText: '',
            caption: 'Added',
          ),
        );
      }
    }
  }
  final original = request.original.fields;
  final composedIngredients = [
    for (var i = 0; i < ingredients.length; i++)
      preserved['ingredients']!.containsKey(i)
          ? original.ingredients[preserved['ingredients']![i]!]
          : normalized.ingredients[i],
  ];
  final ingredientOrder = _ingredientOrder(
    composedIngredients,
    marks,
    original,
  );
  final now = date ?? DateTime.now();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final credit = request.make == SousChefMake.newRecipe
      ? 'Adapted from ${original.title} with Sous Chef: $summary'
      : '${months[now.month - 1]} ${now.day}, Sous Chef: $summary';
  final recipeNotes = raw['notes'] as String;
  final fields = core.RecipeFields(
    title: request.make == SousChefMake.update
        ? original.title
        : normalized.title,
    description: raw['description'] as String,
    servings: raw['servings'] as String,
    prepTime: raw['prepTime'] as String,
    cookTime: raw['cookTime'] as String,
    totalTime: raw['totalTime'] as String,
    source: raw['source'] as String,
    tags: List.of(original.tags),
    notes: recipeNotes.isEmpty ? credit : '$recipeNotes\n$credit',
    ingredients: [for (final i in ingredientOrder) composedIngredients[i]],
    steps: [
      for (var i = 0; i < steps.length; i++)
        preserved['steps']!.containsKey(i)
            ? original.steps[preserved['steps']![i]!]
            : steps[i] as String,
    ],
    nutrition: request.make == SousChefMake.update ? original.nutrition : null,
  );
  // The final composed fields (including exact preserved originals and credit)
  // must still pass the same canonical bounds. Validation doesn't normalize.
  await (validateFields ??
      ((fields) => core.validateRecipeFields(fields: fields)))(fields);
  final withoutCredit = sousChefWrittenRecipe(fields)..['notes'] = recipeNotes;
  if (_onlyTitleDiffers(before, withoutCredit)) {
    throw const SousChefNothingToChange();
  }
  marks.clear();
  void mark(
    String field,
    String kind,
    String oldText,
    String captionOld, {
    int? old,
    int? next,
  }) {
    marks.add(
      SousChefMark(
        field: field,
        kind: kind,
        oldIndex: old,
        newIndex: next,
        oldText: oldText,
        caption: kind == 'added'
            ? 'Added'
            : '${kind == 'removed' ? 'Removed ·' : 'Changed · was'} $captionOld',
      ),
    );
  }

  for (final field in _scalars) {
    final a = before[field] as String, b = withoutCredit[field] as String;
    if (!sousChefSame(a, b)) {
      mark(
        field,
        a.trim().isEmpty
            ? 'added'
            : b.trim().isEmpty
            ? 'removed'
            : 'changed',
        a,
        a,
      );
    }
  }
  List<String>? quantities;
  for (final field in ['ingredients', 'steps']) {
    final a = before[field] as List, b = withoutCredit[field] as List;
    for (final (old, next) in sousChefAlign(a, b)) {
      if (old != null && next != null && sousChefSame(a[old], b[next])) {
        continue;
      }
      final kind = old == null
          ? 'added'
          : next == null
          ? 'removed'
          : 'changed';
      var oldText = '', caption = '';
      if (old != null) {
        if (field == 'steps') {
          oldText = caption = a[old] as String;
        } else {
          final value = a[old] as Map;
          oldText = jsonEncode(value);
          quantities ??=
              await (formatQuantities ??
                  ((fields) async => (await core.scaleRecipeView(
                    fields: fields,
                    scale: 2,
                  )).quantities))(original);
          if (quantities.length != original.ingredients.length) _invalid();
          caption = _ingredientText(value, quantity: quantities[old]);
          if (next != null) {
            final changed = value.keys
                .where((k) => !sousChefSame(value[k], b[next][k]))
                .toList();
            if (changed.length == 1 && changed.single != 'optional') {
              final oldPart = changed.single == 'amount'
                  ? quantities[old]
                  : value[changed.single] as String;
              if (oldPart.trim().isNotEmpty) {
                caption = displayFractions(oldPart);
              }
            }
          }
        }
      }
      mark(field, kind, oldText, caption, old: old, next: next);
    }
  }
  return SousChefBuildResult(
    original: request.original,
    make: request.make,
    fields: fields,
    marks: List.unmodifiable(marks),
    summary: summary,
  );
}
