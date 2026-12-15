import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'gemini_error_messages.dart';
import 'import_platform.dart';
import 'local_preferences.dart';
import 'nutrition_estimator_protocol.dart' as protocol;
import 'nutrition_presentation.dart';
import 'src/rust/api.dart' as core;

const nutritionOfflineMessage =
    'Could not connect. Check your internet connection and try again.';
const nutritionRateMessage =
    'Gemini’s request limit was reached. Try again later.';
const nutritionKeyMessage =
    'There is a problem with your Gemini key. Check it in Settings > Smart features > Gemini key.';
const nutritionOtherMessage = 'Could not estimate nutrition. Try again.';

class NutritionFoods {
  NutritionFoods(this.foods, this.variants);
  final Map<String, Map<String, dynamic>> foods, variants;

  static Future<NutritionFoods> load() async {
    final table = jsonDecode(
      await rootBundle.loadString('assets/nutrition/common-foods.json'),
    ) as Map<String, dynamic>;
    final metadata = jsonDecode(
      await rootBundle.loadString('assets/nutrition/variant-metadata.json'),
    ) as Map<String, dynamic>;
    return NutritionFoods(
      {
        for (final entry
            in (table['entries'] as List).cast<Map<String, dynamic>>())
          entry['id'] as String: entry,
      },
      (metadata['entries'] as Map<String, dynamic>).map(
        (key, value) => MapEntry(key, value as Map<String, dynamic>),
      ),
    );
  }
}

String _fraction(BigInt numerator, BigInt denominator) {
  final divisor = numerator.gcd(denominator);
  numerator ~/= divisor;
  denominator ~/= divisor;
  return denominator == BigInt.one ? '$numerator' : '$numerator/$denominator';
}

String nutritionAmount(core.Amount amount) => switch (amount) {
  core.Amount_Rational(:final numerator, :final denominator) => _fraction(
    BigInt.from(numerator),
    BigInt.from(denominator),
  ),
  core.Amount_Range(
    :final lowerNumerator,
    :final lowerDenominator,
    :final upperNumerator,
    :final upperDenominator,
  ) =>
    _fraction(
      BigInt.from(lowerNumerator) * BigInt.from(upperDenominator) +
          BigInt.from(upperNumerator) * BigInt.from(lowerDenominator),
      BigInt.two *
          BigInt.from(lowerDenominator) *
          BigInt.from(upperDenominator),
    ),
  core.Amount_ToTaste() => 'to taste',
  core.Amount_Unspecified() => '',
};

Map<String, dynamic> nutritionRecipeInput(
  core.RecipeFields fields, {
  String? servingCount,
}) => {
  'title': fields.title,
  'ingredients': [
    for (final ingredient in fields.ingredients)
      {
        'amount': nutritionAmount(ingredient.amount),
        'unit': ingredient.unit,
        'name': ingredient.name,
        'prepNote': ingredient.prepNote,
        'optional': ingredient.optional,
      },
  ],
  'servings': servingCount ?? fields.nutrition?.servings ?? fields.servings,
  'steps': fields.steps,
};

String nutritionRequestIdentity(
  core.RecipeFields fields, {
  String? servingCount,
}) => jsonEncode({
  'input': nutritionRecipeInput(fields, servingCount: servingCount),
  // Makes must still match when an explicit nutrition serving override is
  // used in the request. This local guard is not an extra provider field.
  'makes': fields.servings,
});

core.RecipeFields fieldsWithNutrition(
  core.RecipeFields fields,
  core.Nutrition? nutrition,
) => core.RecipeFields(
  title: fields.title,
  description: fields.description,
  servings: fields.servings,
  prepTime: fields.prepTime,
  cookTime: fields.cookTime,
  totalTime: fields.totalTime,
  source: fields.source,
  tags: List.unmodifiable(fields.tags),
  notes: fields.notes,
  ingredients: List.unmodifiable(fields.ingredients),
  steps: List.unmodifiable(fields.steps),
  nutrition: nutrition,
);

typedef NutritionEstimateConverter = Future<core.Nutrition> Function({
  required core.RecipeFields fields,
  required List<String?> totals,
  required String model,
  required String thinking,
  required String estimatedAt,
  String? servingCount,
});

Future<core.Nutrition> _convertEstimate({
  required core.RecipeFields fields,
  required List<String?> totals,
  required String model,
  required String thinking,
  required String estimatedAt,
  String? servingCount,
}) async {
  // The ordinary core nutrition editor owns canonical units, bounds, serving
  // parsing and the ingredient-only digest. Request acceptance is separate.
  final value = await core.applyNutritionEdit(
    ingredients: fields.ingredients,
    makes: fields.servings,
    servingCount: servingCount ?? fields.nutrition?.servings,
    perServing: false,
    values: totals,
    remove: false,
    confirm: false,
  );
  if (value == null) throw const FormatException('No estimated values.');
  return core.Nutrition(
    version: value.version,
    source: 'ai',
    basis: 'recipe',
    servings: value.servings,
    kcal: value.kcal,
    proteinG: value.proteinG,
    carbsG: value.carbsG,
    fatG: value.fatG,
    fiberG: value.fiberG,
    sodiumMg: value.sodiumMg,
    inputDigest: value.inputDigest,
    model: model,
    thinking: thinking,
    estimatedAt: estimatedAt,
  );
}

class NutritionOperation extends ChangeNotifier {
  NutritionOperation._(
    this.fields,
    this.servingCount,
    this.model,
    this.thinking,
  ) : identity = nutritionRequestIdentity(fields, servingCount: servingCount),
      status = fields.nutrition == null
          ? const NutritionEstimateStatus.estimating()
          : const NutritionEstimateStatus.reestimating();

  final core.RecipeFields fields;
  final String? servingCount;
  final String model, thinking, identity;
  NutritionEstimateStatus status;
  final _result = Completer<core.Nutrition?>();
  Future<core.Nutrition?> get result => _result.future;
  bool _cancelled = false, _disposed = false;
  bool get cancelled => _cancelled;

  bool matches(core.RecipeFields current, {String? servingCount}) =>
      !_cancelled &&
      current.nutrition == fields.nutrition &&
      nutritionRequestIdentity(current, servingCount: servingCount) == identity;

  void _set(NutritionEstimateStatus value) {
    status = value;
    if (!_disposed) notifyListeners();
  }

  void _complete(core.Nutrition? nutrition) {
    if (!_result.isCompleted) _result.complete(nutrition);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// One nutrition-only transport queue, isolated from extraction/Create. A job
/// belongs to its input snapshot, not to the screen that happened to start it.
class NutritionEstimator {
  NutritionEstimator({
    required this.platform,
    required this.preferences,
    Future<NutritionFoods> Function()? loadFoods,
    NutritionEstimateConverter? convert,
  }) : _loadFoods = loadFoods ?? NutritionFoods.load,
       _convert = convert ?? _convertEstimate;

  final ImportPlatform platform;
  final LocalPreferences preferences;
  final Future<NutritionFoods> Function() _loadFoods;
  final NutritionEstimateConverter _convert;
  Future<NutritionFoods>? _foods;
  Future<void> _queue = Future.value();
  NutritionOperation? _active;
  Future<void>? _cancellation;
  final _jobs = <NutritionOperation>{};
  bool _disposed = false;

  Future<bool> hasKey() async => (await platform.settings()).hasKey;

  NutritionOperation start(core.RecipeFields fields, {String? servingCount}) {
    if (_disposed) throw StateError('Nutrition estimator is closed.');
    final snapshot = fieldsWithNutrition(fields, fields.nutrition);
    final job = NutritionOperation._(
      snapshot,
      servingCount,
      preferences.nutritionModel,
      preferences.nutritionThinking,
    );
    _jobs.add(job);
    _queue = _queue.then((_) => _run(job));
    return job;
  }

  void cancel(NutritionOperation job) {
    if (job._cancelled) return;
    job._cancelled = true;
    job._set(const NutritionEstimateStatus.idle());
    job._complete(null);
    if (identical(_active, job)) {
      // The queue still awaits this request's completion/cleanup before another
      // request starts. Cancelling a queued job never cancels the active one.
      _cancellation = platform.cancel().catchError((Object _) {});
    }
  }

  Future<void> _run(NutritionOperation job) async {
    if (_disposed || job.cancelled) {
      job._complete(null);
      _jobs.remove(job);
      return;
    }
    _active = job;
    try {
      if (!await hasKey()) throw const _NutritionFailure(nutritionKeyMessage);
      final foods = await (_foods ??= _loadFoods());
      if (_disposed || job.cancelled) return;
      final input = nutritionRecipeInput(
        job.fields,
        servingCount: job.servingCount,
      );
      final request = protocol.nutritionRequest(
        model: job.model,
        thinking: job.thinking,
        recipe: input,
        foods: foods.foods.values.toList(),
      );
      final reply = await platform.providerRequest(
        Uint8List.fromList(utf8.encode(jsonEncode(request))),
      );
      if (_disposed || job.cancelled) return;
      if (reply.status < 200 || reply.status >= 300) {
        throw _NutritionFailure(_httpMessage(reply));
      }
      final envelope =
          jsonDecode(utf8.decode(reply.bytes)) as Map<String, dynamic>;
      final estimate = protocol.parseNutritionReply(
        envelope,
        ingredients: (input['ingredients'] as List)
            .cast<Map<String, dynamic>>(),
        foods: foods.foods,
        variants: foods.variants,
      );
      final nutrition = await _convert(
        fields: job.fields,
        totals: estimate.totalValues,
        model: job.model,
        thinking: job.thinking,
        estimatedAt: DateTime.now().toUtc().toIso8601String(),
        servingCount: job.servingCount,
      );
      if (_disposed || job.cancelled) return;
      job._set(const NutritionEstimateStatus.idle());
      job._complete(nutrition);
    } catch (error) {
      if (!_disposed && !job.cancelled) {
        job._set(NutritionEstimateStatus.failed(_message(error)));
      }
    } finally {
      job._complete(null);
      await _cancellation;
      _cancellation = null;
      if (identical(_active, job)) _active = null;
      _jobs.remove(job);
    }
  }

  static String _httpMessage(ProviderReply reply) {
    if (reply.status == 429) return nutritionRateMessage;
    if (reply.status == 401 ||
        reply.status == 403 ||
        geminiInvalidKeyResponse(reply.status, reply.bytes)) {
      return nutritionKeyMessage;
    }
    return nutritionOtherMessage;
  }

  static String _message(Object error) {
    if (error is _NutritionFailure) return error.message;
    if (error is SocketException) return nutritionOfflineMessage;
    if (error is PlatformException) {
      final message = error.message ?? '';
      if (RegExp(r'key|credential', caseSensitive: false).hasMatch(message)) {
        return nutritionKeyMessage;
      }
      if (RegExp(
        r'connect|network|offline|address|interrupted',
        caseSensitive: false,
      ).hasMatch(message)) {
        return nutritionOfflineMessage;
      }
    }
    return nutritionOtherMessage;
  }

  void dispose() {
    _disposed = true;
    for (final job in _jobs.toList()) {
      cancel(job);
    }
  }
}

class _NutritionFailure implements Exception {
  const _NutritionFailure(this.message);
  final String message;
}
