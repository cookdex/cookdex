import 'dart:convert';

const ideaQualityInstruction =
    "Before returning six ideas, consider at least a dozen dishes across different cuisines and cooking methods, then choose the six that fit best and differ most from one another. Total time must include all preparation and cooking the dish needs, including cooking rice and other grains, marinating, and resting whenever needed. Refer to the cook's ingredients and staples only by their supplied IDs.";

const ideaNutritionInstruction =
    'Also estimate proteinPerServingG, carbsPerServingG, fatPerServingG, fiberPerServingG and sodiumPerServingMg for that same ordinary serving, including every ingredient, optional ingredient, staple and cooking fat. Values are grams except sodium in milligrams. Use null when a value cannot be reasonably estimated. Keep all six estimates separate from the pitch and consistent with the proposed dish and supplied serving count.';

/// The selected, blind-compared QN addition affects Ideas only. Copy the schema
/// so no later request can inherit fields from this request's mutation.
Map<String, dynamic> nutritionIdeasRequest(Map<String, dynamic> request) {
  final result = jsonDecode(jsonEncode(request)) as Map<String, dynamic>;
  result['system_instruction'] =
      '${result['system_instruction']}\n\n$ideaQualityInstruction';
  final item =
      result['response_format']['schema']['properties']['ideas']['items']
          as Map<String, dynamic>;
  for (final key in [
    'proteinPerServingG',
    'carbsPerServingG',
    'fatPerServingG',
    'fiberPerServingG',
    'sodiumPerServingMg',
  ]) {
    item['properties'][key] = {
      'type': ['number', 'null'],
      'minimum': 0,
    };
    (item['required'] as List).add(key);
  }
  result['system_instruction'] =
      '${result['system_instruction']}\n\n$ideaNutritionInstruction';
  return result;
}
