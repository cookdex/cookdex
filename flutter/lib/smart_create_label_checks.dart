import 'smart_create_protocol.dart';

/// Preserve the existing avoid matcher while removing misleading animal-food
/// words in explicit plant alternatives. Keep the plant words themselves so,
/// for example, coconut milk still conflicts with a coconut exclusion.
String ideaAvoidanceText(String text) {
  final words = _words(text);
  final masked = <int>{};
  for (var index = 0; index < words.length; index++) {
    final food = words[index];
    if ((_animalFoods.contains(food) || _nonVeganFoods.contains(food)) &&
        _alternative(words, index, index + 1, food, onlyPlants: true)) {
      masked.add(index);
    }
  }
  return [
    for (var index = 0; index < words.length; index++)
      if (!masked.contains(index)) words[index],
  ].join(' ');
}

/// A conservative check of foods explicitly named by an already-valid idea.
/// This does not infer recipes, hidden ingredients, or nutritional suitability.
class CreateIdeaLabelCheck {
  const CreateIdeaLabelCheck({
    required this.idea,
    required this.removedLabels,
    required this.avoidedFoods,
  });

  final CreateIdea? idea;
  final List<String> removedLabels;
  final List<String> avoidedFoods;
}

/// Run after [validateIdeas]; uncertain compound ingredients remain unchanged.
CreateIdeaLabelCheck checkCreateIdeaLabels(
  CreateIdea idea,
  Iterable<String> avoid,
) {
  final text = [
    idea.title,
    idea.pitch,
    idea.effortNote,
    ...idea.have,
    ...idea.staples,
    ...idea.missing,
  ].map(_words).toList();
  bool contains(String food) => text.any((words) => _contains(words, food));
  final avoided = [
    for (final food in avoid)
      if (_avoidNames(food).any(contains)) food,
  ];
  final animal = _animalFoods.any(contains);
  final nonVegan = animal || _nonVeganFoods.any(contains);
  final removed = [
    for (final label in idea.dietaryChips)
      if (label == 'Vegan' && nonVegan || label == 'Vegetarian' && animal)
        label,
  ];
  return CreateIdeaLabelCheck(
    idea: avoided.isNotEmpty
        ? null
        : removed.isEmpty
        ? idea
        : CreateIdea(
            title: idea.title,
            pitch: idea.pitch,
            effort: idea.effort,
            minutes: idea.minutes,
            effortNote: idea.effortNote,
            meal: idea.meal,
            have: idea.have,
            staples: idea.staples,
            missing: idea.missing,
            caloriesPerServing: idea.caloriesPerServing,
            dietaryChips: [
              for (final label in idea.dietaryChips)
                if (!removed.contains(label)) label,
            ],
            nutritionDisplayValues: idea.nutritionDisplayValues,
          ),
    removedLabels: removed,
    avoidedFoods: avoided,
  );
}

List<CreateIdea> applyCreateIdeaLabelChecks(
  List<CreateIdea> ideas,
  Iterable<String> avoid,
  List<String> checks,
) {
  final excluded = avoid.toList();
  final result = <CreateIdea>[];
  for (final idea in ideas) {
    final check = checkCreateIdeaLabels(idea, excluded);
    if (check.idea == null) {
      checks.add(
        '${idea.title}: dropped for clearly named avoided food: '
        '${check.avoidedFoods.join(', ')}.',
      );
    } else {
      result.add(check.idea!);
      for (final label in check.removedLabels) {
        checks.add(
          '${idea.title}: removed $label label because a named food '
          'conflicts with it.',
        );
      }
    }
  }
  return result;
}

const _fish = [
  'fish',
  'salmon',
  'tuna',
  'cod',
  'haddock',
  'trout',
  'tilapia',
  'anchovy',
  'sardine',
  'mackerel',
  'halibut',
  'herring',
  'snapper',
  'pollock',
  'bonito',
];
const _shellfish = [
  'shrimp',
  'prawn',
  'crab',
  'lobster',
  'crayfish',
  'crawfish',
  'clam',
  'mussel',
  'scallop',
  'oyster',
];
const _meat = [
  'meat',
  'chicken',
  'beef',
  'pork',
  'lamb',
  'mutton',
  'turkey',
  'duck',
  'goose',
  'veal',
  'venison',
  'bacon',
  'ham',
  'prosciutto',
  'pancetta',
  'chorizo',
  'pepperoni',
  'salami',
  'lard',
  'tallow',
];
const _animalFoods = [
  ..._meat,
  ..._fish,
  ..._shellfish,
  'gelatin',
  'gelatine',
  'squid',
  'octopus',
];
const _dairy = [
  'milk',
  'butter',
  'cream',
  'cheese',
  'yogurt',
  'yoghurt',
  'ghee',
  'whey',
  'casein',
  'buttermilk',
  'cheddar',
  'parmesan',
  'feta',
  'mozzarella',
  'ricotta',
  'paneer',
  'halloumi',
  'mascarpone',
  'brie',
  'gouda',
];
const _nonVeganFoods = [..._dairy, 'egg', 'honey', 'mayonnaise'];

Iterable<String> _avoidNames(String food) sync* {
  final name = _words(food).join(' ');
  if (name.isEmpty) return;
  yield name;
  switch (name) {
    case 'fish':
      yield* _fish;
    case 'shellfish':
      yield* _shellfish;
    case 'meat':
      yield* _meat;
    case 'dairy' || 'milk':
      yield* _dairy;
    case 'egg':
      yield 'mayonnaise';
    case 'soy' || 'soybean':
      yield* ['soy', 'soybean', 'tofu', 'tempeh', 'edamame'];
    case 'sesame':
      yield 'tahini';
    case 'peanut':
      yield 'groundnut';
  }
}

List<String> _words(String text) =>
    foldedFood(text).split(' ').where((word) => word.isNotEmpty).toList();

bool _endsWith(List<String> words, int end, List<String> phrase) {
  if (end < phrase.length) return false;
  for (var n = 0; n < phrase.length; n++) {
    if (words[end - phrase.length + n] != phrase[n]) return false;
  }
  return true;
}

bool _contains(List<String> words, String food) {
  final phrase = _words(food);
  if (phrase.isEmpty) return false;
  for (var end = phrase.length; end <= words.length; end++) {
    if (!_endsWith(words, end, phrase)) continue;
    final start = end - phrase.length;
    if (_negated(words, start, end)) continue;
    if (_alternative(words, start, end, food)) continue;
    return true;
  }
  return false;
}

bool _negated(List<String> words, int start, int end) {
  if (end < words.length && words[end] == 'free') return true;
  return const [
    'no',
    'without',
    'omit',
    'omitting',
    'excluding',
  ].any((prefix) => _endsWith(words, start, [prefix]));
}

bool _alternative(
  List<String> words,
  int start,
  int end,
  String food, {
  bool onlyPlants = false,
}) {
  // Match the food phrase itself, not a distant claim such as "vegan curry".
  // Thus "vegan curry with butter" still contradicts a Vegan label.
  if (_animalFoods.contains(food) || _nonVeganFoods.contains(food)) {
    var prefixEnd = start;
    while (prefixEnd > 0 &&
        const {
          'unsalted',
          'salted',
          'softened',
          'melted',
          'shredded',
          'grated',
          'smoked',
          'plain',
          'ground',
          'minced',
          'sliced',
        }.contains(words[prefixEnd - 1])) {
      prefixEnd--;
    }
    if (const [
      ['vegan'],
      ['plant', 'based'],
    ].any((prefix) => _endsWith(words, prefixEnd, prefix))) {
      return true;
    }
    if (_dairy.contains(food) &&
        const [
          ['dairy', 'free'],
          ['non', 'dairy'],
          ['nondairy'],
        ].any((prefix) => _endsWith(words, prefixEnd, prefix))) {
      return true;
    }
    if (_animalFoods.contains(food) &&
        _endsWith(words, prefixEnd, ['vegetarian'])) {
      return true;
    }
    if (!onlyPlants &&
        const [
          ['mock'],
          ['imitation'],
        ].any((prefix) => _endsWith(words, prefixEnd, prefix))) {
      return true;
    }
  }
  if (food == 'butter') {
    if (const [
      'peanut',
      'almond',
      'cashew',
      'hazelnut',
      'sunflower',
      'seed',
      'coconut',
      'cocoa',
      'apple',
      'pumpkin',
      'nut',
    ].any((prefix) => _endsWith(words, start, [prefix]))) {
      return true;
    }
    if (end < words.length && const {'bean', 'lettuce'}.contains(words[end])) {
      return true;
    }
  }
  if (food == 'milk' ||
      food == 'cream' ||
      food == 'yogurt' ||
      food == 'yoghurt') {
    if (const [
      'coconut',
      'almond',
      'soy',
      'oat',
      'rice',
      'hemp',
      'cashew',
      'hazelnut',
      'peanut',
      'pea',
      'macadamia',
    ].any((prefix) => _endsWith(words, start, [prefix]))) {
      return true;
    }
    if (food == 'cream' &&
        end + 1 < words.length &&
        words[end] == 'of' &&
        (!onlyPlants ||
            const {'tartar', 'wheat', 'rice'}.contains(words[end + 1]))) {
      return true;
    }
  }
  if (!onlyPlants &&
      const {'chicken', 'duck', 'goose', 'turkey'}.contains(food) &&
      end < words.length &&
      words[end] == 'egg') {
    return true;
  }
  if (food == 'duck' && end < words.length && words[end] == 'sauce') {
    return true;
  }
  if (food == 'chicken' &&
      end + 3 <= words.length &&
      _endsWith(words, end + 3, ['of', 'the', 'wood'])) {
    return true;
  }
  if (food == 'oyster' && end < words.length && words[end] == 'mushroom') {
    return true;
  }
  return false;
}
