import 'src/rust/api.dart' as core;

/// Nutrition arithmetic and ingredient identity are owned by the core. Widgets
/// receive this adapter so host tests can provide captured presentation data.
typedef NutritionPresenter = Future<core.NutritionPresentation> Function({
  required core.Nutrition nutrition,
  required List<core.Ingredient> ingredients,
  required String makes,
  required int scaleHalfSteps,
});

Future<core.NutritionPresentation> presentNutrition({
  required core.Nutrition nutrition,
  required List<core.Ingredient> ingredients,
  required String makes,
  required int scaleHalfSteps,
}) => core.nutritionPresentation(
  nutrition: nutrition,
  ingredients: ingredients,
  makes: makes,
  scaleHalfSteps: scaleHalfSteps,
);

enum NutritionEstimatePhase { idle, estimating, reestimating, failed }

/// Presentation state supplied by the owner of an estimate operation. Merely
/// opening a panel never starts a request or creates estimated values.
class NutritionEstimateStatus {
  const NutritionEstimateStatus.idle()
    : phase = NutritionEstimatePhase.idle,
      message = null;
  const NutritionEstimateStatus.estimating()
    : phase = NutritionEstimatePhase.estimating,
      message = null;
  const NutritionEstimateStatus.reestimating()
    : phase = NutritionEstimatePhase.reestimating,
      message = null;
  const NutritionEstimateStatus.failed(this.message)
    : phase = NutritionEstimatePhase.failed;

  final NutritionEstimatePhase phase;
  final String? message;
  bool get pending =>
      phase == NutritionEstimatePhase.estimating ||
      phase == NutritionEstimatePhase.reestimating;
  bool get failed => phase == NutritionEstimatePhase.failed;
}

const nutritionLabels = [
  'Calories',
  'Protein',
  'Carbs',
  'Fat',
  'Fiber',
  'Sodium',
];
const nutritionUnits = ['kcal', 'g', 'g', 'g', 'g', 'mg'];

String nutritionSourceLabel(core.Nutrition nutrition) =>
    switch (nutrition.source) {
      'site' => 'From site',
      'ai' => 'AI estimate',
      _ => 'Entered manually',
    };

String nutritionStaleText(core.Nutrition nutrition, String reason) {
  if (reason.isEmpty) return '';
  if (reason == 'importedText') return 'These numbers may be out of date.';
  return switch (nutrition.source) {
    'ai' => 'Ingredients changed since this estimate.',
    'site' => "Ingredients changed since the site's numbers.",
    _ => 'Ingredients changed since these were entered.',
  };
}

String nutritionStaleAction(core.Nutrition nutrition, String reason) =>
    reason == 'importedText'
    ? 'Re-estimate'
    : switch (nutrition.source) {
        'ai' => 'Re-estimate',
        'site' => 'Estimate',
        _ => 'Review',
      };

String nutritionValueSemantics(
  int index,
  String value, {
  bool approximate = false,
}) {
  final label = nutritionLabels[index];
  if (value == '—' || value.isEmpty) return '$label, not available';
  final spoken = value == '<1' ? 'less than 1' : value;
  final unit = index == 0
      ? 'calories'
      : index == 5
      ? 'milligrams'
      : 'grams';
  return '${index == 0 ? '' : '$label, '}${approximate ? 'about ' : ''}$spoken $unit';
}
