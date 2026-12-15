import 'dart:async';

import 'package:flutter/foundation.dart';

import 'editor_controller.dart';
import 'nutrition_estimator.dart';
import 'nutrition_presentation.dart';
import 'recipe_store.dart';
import 'src/rust/api.dart' as core;

typedef NutritionReplacement = Future<bool> Function(
  core.RecipeFields current,
  core.Nutrition proposed,
);

typedef NutritionSaved = void Function(core.Recipe before, core.Recipe saved);

bool _needsReplacement(core.Nutrition? nutrition) =>
    nutrition != null && nutrition.source != 'ai';

/// Owns estimates across navigation and an editor's Save. Recipe attachments
/// use the store's mutation queue and compare the exact request inputs again.
class NutritionCoordinator extends ChangeNotifier {
  NutritionCoordinator({required this.estimator, required this.store}) {
    store.addListener(_storeChanged);
  }
  final NutritionEstimator estimator;
  final RecipeStore store;
  final _recipes = <String, NutritionOperation>{};
  final _intents = <String, Object>{};
  final _errors = <String, NutritionEstimateStatus>{};
  bool _disposed = false;

  NutritionEstimateStatus status(String id) =>
      _errors[id] ??
      _recipes[id]?.status ??
      (_intents.containsKey(id)
          ? (store.cachedDetail(id)?.fields.nutrition != null
                ? const NutritionEstimateStatus.reestimating()
                : const NutritionEstimateStatus.estimating())
          : const NutritionEstimateStatus.idle());

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _storeChanged() {
    if (_recipes.isEmpty && _intents.isEmpty) return;
    // A deletion or conflict ends ownership even if a later Undo/merge brings
    // back an identical recipe before the provider reply arrives.
    final present = store.summaries.map((recipe) => recipe.id).toSet();
    final conflicted = store.conflicts
        .map((conflict) => conflict.recipeId)
        .toSet();
    for (final id in {..._recipes.keys, ..._intents.keys}) {
      if (!present.contains(id) || conflicted.contains(id)) cancel(id);
    }
  }

  void cancel(String id) {
    final job = _recipes.remove(id);
    _intents.remove(id);
    _errors.remove(id);
    if (job != null) {
      job.removeListener(_changed);
      estimator.cancel(job);
    }
    _changed();
  }

  Future<void> estimate(
    String id, {
    required NutritionReplacement confirm,
  }) async {
    if (_disposed || store.conflicts.any((c) => c.recipeId == id)) return;
    final intent = _reserve(id);
    try {
      final recipe = await store.detail(id);
      if (!_ownsIntent(id, intent) || recipe == null) return;
      attach(id, estimator.start(recipe.fields), confirm: confirm);
    } catch (_) {
      if (_ownsIntent(id, intent)) {
        _errors[id] = const NutritionEstimateStatus.failed(
          nutritionOtherMessage,
        );
      }
    } finally {
      if (_ownsIntent(id, intent)) {
        _intents.remove(id);
        _changed();
      }
    }
  }

  Object _reserve(String id) {
    cancel(id);
    final intent = Object();
    _intents[id] = intent;
    _changed();
    return intent;
  }

  bool _ownsIntent(String id, Object intent) =>
      !_disposed && _intents[id] == intent;

  Object reserveDraftSave(String id) => _reserve(id);

  void finishDraftIntent(String id, Object intent) {
    if (_ownsIntent(id, intent)) {
      _intents.remove(id);
      _changed();
    }
  }

  void attachDraftSave(
    String id,
    Object intent,
    NutritionOperation job, {
    required NutritionReplacement confirm,
    required bool automatic,
    NutritionSaved? onSaved,
  }) {
    if (!_ownsIntent(id, intent)) {
      estimator.cancel(job);
      return;
    }
    attach(id, job, confirm: confirm, automatic: automatic, onSaved: onSaved);
  }

  Future<void> estimateSavedCreate(
    core.Recipe saved, {
    NutritionSaved? onSaved,
  }) async {
    if (_disposed ||
        !store.summaries.any((r) => r.id == saved.id) ||
        store.conflicts.any((c) => c.recipeId == saved.id)) {
      return;
    }
    final intent = _reserve(saved.id);
    try {
      if (!await estimator.hasKey() || !_ownsIntent(saved.id, intent)) return;
      attach(
        saved.id,
        estimator.start(saved.fields),
        automatic: true,
        onSaved: onSaved,
      );
    } catch (_) {
      // A settings read failure leaves the saved recipe's Estimate action.
    } finally {
      if (_ownsIntent(saved.id, intent)) {
        _intents.remove(saved.id);
        _changed();
      }
    }
  }

  void attach(
    String id,
    NutritionOperation job, {
    NutritionReplacement? confirm,
    bool automatic = false,
    NutritionSaved? onSaved,
  }) {
    if (_disposed) {
      estimator.cancel(job);
      return;
    }
    if (_recipes[id] == job) return;
    cancel(id);
    _recipes[id] = job;
    job.addListener(_changed);
    _changed();
    unawaited(_finish(id, job, confirm, automatic, onSaved));
  }

  bool _owns(String id, NutritionOperation job) =>
      !_disposed && _recipes[id] == job && !job.cancelled;

  Future<void> _finish(
    String id,
    NutritionOperation job,
    NutritionReplacement? confirm,
    bool automatic,
    NutritionSaved? onSaved,
  ) async {
    final result = await job.result;
    if (!_owns(id, job) || result == null) return;
    try {
      final current = await store.detail(id);
      if (!_owns(id, job) || current == null) return;
      if (!job.matches(current.fields, servingCount: job.servingCount)) return;
      if (!automatic && _needsReplacement(current.fields.nutrition)) {
        if (confirm == null || !await confirm(current.fields, result)) return;
      }
      if (!_owns(id, job)) return;
      await store.saveNutrition(
        recipeId: id,
        nutrition: result,
        onSaved: onSaved,
        matches: (recipe) =>
            _owns(id, job) &&
            job.matches(recipe.fields, servingCount: job.servingCount),
      );
    } catch (_) {
      if (_owns(id, job)) {
        _errors[id] = const NutritionEstimateStatus.failed(
          nutritionOtherMessage,
        );
      }
    } finally {
      if (_recipes[id] == job) {
        _recipes.remove(id);
        job.removeListener(_changed);
        _changed();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    store.removeListener(_storeChanged);
    for (final job in _recipes.values) {
      job.removeListener(_changed);
    }
    _recipes.clear();
    _intents.clear();
    estimator.dispose();
    super.dispose();
  }
}

/// An unsaved review owns its job until Save commits. Once committed, the
/// coordinator owns the same job and leaving review does not cancel it.
class NutritionDraftSession extends ChangeNotifier {
  NutritionDraftSession({
    required this.controller,
    required this.coordinator,
    required this.confirm,
    this.estimateAfterSave = false,
    this.onSaved,
    Future<bool> Function(core.Nutrition?)? usableSite,
  }) : _usableSite =
           usableSite ??
           ((nutrition) => core.hasUsableSiteNutrition(nutrition: nutrition)) {
    controller.addListener(_editorChanged);
    controller.nutritionChanges.addListener(_editorChanged);
  }

  final EditorController controller;
  final NutritionCoordinator coordinator;
  final NutritionReplacement confirm;
  final bool estimateAfterSave;
  final NutritionSaved? onSaved;
  final Future<bool> Function(core.Nutrition?) _usableSite;
  NutritionOperation? _job;
  core.Nutrition? _ready;
  NutritionEstimateStatus? _localError;
  bool _automatic = false, _disposed = false, _bound = false;
  bool _applying = false, _starting = false;
  bool _startingAutomatically = false;
  String? _acceptedIdentity;
  core.Nutrition? _acceptedNutrition;
  Object? _savedIntent;
  int _intent = 0;

  NutritionEstimateStatus get status =>
      _localError ?? _job?.status ?? const NutritionEstimateStatus.idle();

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  String? get _servings => controller.draft.nutritionEdit?.servingCount;

  Future<void> start({
    bool automatic = false,
    bool respectSetting = true,
  }) async {
    if (_disposed || _bound || _starting || controller.saving) return;
    if (automatic &&
        respectSetting &&
        !coordinator.estimator.preferences.estimateNutrition) {
      return;
    }
    final intent = ++_intent;
    _starting = true;
    _startingAutomatically = automatic;
    final servingCount = _servings;
    bool alive() =>
        intent == _intent &&
        (!_disposed || (automatic && controller.savedRecipe != null));
    try {
      core.RecipeFields fields;
      try {
        fields = await controller.previewNutrition();
      } catch (_) {
        // Save may commit and close review while its first normalization is
        // still pending. No request has been sent; use that committed recipe.
        final saved = controller.savedRecipe;
        if (!automatic || saved == null || !alive()) rethrow;
        fields = saved.fields;
      }
      if (!alive()) return;
      if (automatic &&
          (await _usableSite(fields.nutrition) ||
              !await coordinator.estimator.hasKey())) {
        return;
      }
      if (!alive()) return;
      _clearJob();
      _automatic = automatic;
      _localError = null;
      final job = coordinator.estimator.start(
        fields,
        servingCount: servingCount,
      );
      final saved = controller.savedRecipe;
      if (saved != null) {
        _bound = true;
        final savedIntent = _savedIntent ??= coordinator.reserveDraftSave(
          saved.id,
        );
        coordinator.attachDraftSave(
          saved.id,
          savedIntent,
          job,
          confirm: confirm,
          automatic: automatic,
          onSaved: onSaved,
        );
        return;
      }
      _job = job;
      job.addListener(_changed);
      _changed();
      unawaited(
        job.result.then((result) {
          if (_disposed || _job != job || job.cancelled) return;
          _ready = result;
          _editorChanged();
        }),
      );
    } catch (_) {
      if (!_disposed && !automatic && intent == _intent) {
        _localError = const NutritionEstimateStatus.failed(
          nutritionOtherMessage,
        );
        _changed();
      }
    } finally {
      final savedIntent = _savedIntent;
      final saved = controller.savedRecipe;
      if (savedIntent != null && saved != null) {
        coordinator.finishDraftIntent(saved.id, savedIntent);
      }
      _starting = false;
      _startingAutomatically = false;
    }
  }

  void cancel() {
    ++_intent;
    _clearJob();
    _localError = null;
    _changed();
  }

  void _clearJob() {
    final job = _job;
    _job = null;
    _ready = null;
    if (job != null) {
      job.removeListener(_changed);
      if (!_bound) coordinator.estimator.cancel(job);
    }
  }

  void _editorChanged() {
    if (_disposed || _bound) return;
    final saved = controller.savedRecipe;
    if (saved != null) {
      _bound = true;
      if (estimateAfterSave) ++_intent;
      final job = _job;
      if (!estimateAfterSave && job == null && _starting) {
        _savedIntent ??= coordinator.reserveDraftSave(saved.id);
      }
      if (job != null &&
          job.matches(saved.fields, servingCount: job.servingCount)) {
        job.removeListener(_changed);
        coordinator.attach(
          saved.id,
          job,
          confirm: confirm,
          automatic: _automatic,
          onSaved: onSaved,
        );
      } else {
        if (job != null) {
          job.removeListener(_changed);
          coordinator.estimator.cancel(job);
        }
        if (estimateAfterSave &&
            !_needsReplacement(saved.fields.nutrition) &&
            !(_acceptedNutrition != null &&
                saved.fields.nutrition == _acceptedNutrition &&
                nutritionRequestIdentity(saved.fields) == _acceptedIdentity)) {
          unawaited(coordinator.estimateSavedCreate(saved, onSaved: onSaved));
        }
      }
      return;
    }
    if (_ready != null && !controller.saving && !_applying) {
      unawaited(_apply());
    }
  }

  Future<void> _apply() async {
    final job = _job!;
    final result = _ready!;
    _applying = true;
    try {
      var fields = await controller.previewNutrition();
      if (_disposed || _bound || _job != job || controller.saving) return;
      if (!job.matches(fields, servingCount: _servings)) {
        cancel();
        return;
      }
      if (!_automatic && _needsReplacement(fields.nutrition)) {
        if (!await confirm(fields, result)) {
          if (!_disposed && _job == job) cancel();
          return;
        }
        if (_disposed || _bound || _job != job || controller.saving) return;
        fields = await controller.previewNutrition();
      }
      if (_disposed || _bound || _job != job || controller.saving) return;
      if (!job.matches(fields, servingCount: _servings)) {
        cancel();
        return;
      }
      // Remove ownership before changed() notifies the editor's listeners.
      _job = null;
      _ready = null;
      job.removeListener(_changed);
      _acceptedNutrition = result;
      _acceptedIdentity = nutritionRequestIdentity(
        fieldsWithNutrition(fields, result),
      );
      controller.acceptNutrition(result);
      _changed();
    } catch (_) {
      if (!_disposed && _job == job) {
        cancel();
        _localError = const NutritionEstimateStatus.failed(
          nutritionOtherMessage,
        );
        _changed();
      }
    } finally {
      _applying = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (!_startingAutomatically || controller.savedRecipe == null) ++_intent;
    controller.removeListener(_editorChanged);
    controller.nutritionChanges.removeListener(_editorChanged);
    _clearJob();
    super.dispose();
  }
}
