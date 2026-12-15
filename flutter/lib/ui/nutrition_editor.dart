import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../editor_controller.dart';
import '../editor_model.dart';
import '../nutrition_presentation.dart';
import '../src/rust/api.dart' as core;
import 'components.dart';
import 'nutrition_panel.dart';

typedef NutritionEditorFieldBuilder = Widget Function({
  required String id,
  required String label,
  required String Function() readValue,
  required ValueChanged<String> onChanged,
  String? unit,
  String? error,
  required bool autofocus,
});

/// The same nutrition form is used by ordinary editing and both review flows.
/// Numeric conversion and freshness come from core; this widget owns raw input,
/// presentation, and explicit choices only.
class NutritionEditor extends StatefulWidget {
  const NutritionEditor({
    super.key,
    required this.controller,
    required this.fieldBuilder,
    this.presenter = presentNutrition,
    this.estimateStatus = const NutritionEstimateStatus.idle(),
    this.onEstimate,
    this.onCancel,
    this.onRetry,
    this.focusServings = false,
    this.ideaKcal,
  });

  final EditorController controller;
  final NutritionEditorFieldBuilder fieldBuilder;
  final NutritionPresenter presenter;
  final NutritionEstimateStatus estimateStatus;
  final VoidCallback? onEstimate, onCancel, onRetry;
  final bool focusServings;
  final int? ideaKcal;

  @override
  State<NutritionEditor> createState() => _NutritionEditorState();
}

class _NutritionEditorState extends State<NutritionEditor> {
  static const _labels = [
    'Calories',
    'Protein',
    'Carbs',
    'Fat',
    'Fiber',
    'Sodium',
  ];
  static const _units = ['kcal', 'g', 'g', 'g', 'g', 'mg'];
  static final _decimal = RegExp(r'^(?:\d+(?:\.\d*)?|\.\d+)$');
  static final _plainMakes = RegExp(r'^\d+(?:\.\d+)?$');
  final _inputs = List<String>.filled(6, '');
  final _firstNumber = GlobalKey();
  Timer? _debounce;
  int _request = 0;
  bool _perServing = true, _ready = false, _switching = false;
  bool _focusCalories = false;
  bool _basisUpdating = false;
  core.Nutrition? _preview;
  core.NutritionPresentation? _presentation;
  String? _error;
  String _servings = '';
  EditorController get c => widget.controller;
  EditorDraft get d => c.draft;
  bool get _plainYield => _plainMakes.hasMatch(d.servings.trim());
  bool get _portionNeedsConfirmation =>
      (_preview ?? d.nutrition)?.basis == 'portion';

  @override
  void initState() {
    super.initState();
    _perServing =
        d.nutritionEdit?.perServing ??
        (d.nutrition?.basis == 'portion' ||
            d.nutrition?.servings != null ||
            _plainYield);
    _servings = d.nutritionEdit?.servingCount ?? d.nutrition?.servings ?? '';
    for (var index = 0; index < 6; index++) {
      _inputs[index] = d.nutritionEdit?.values[index] ?? '';
    }
    c.nutritionChanges.addListener(_changed);
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(NutritionEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != c) {
      oldWidget.controller.nutritionChanges.removeListener(_changed);
      c.nutritionChanges.addListener(_changed);
    }
    if (oldWidget.presenter != widget.presenter) unawaited(_refresh());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    c.nutritionChanges.removeListener(_changed);
    _request++;
    super.dispose();
  }

  void _changed() {
    _request++;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 140), _refresh);
  }

  String _message(Object error) => switch (error) {
    core.ServiceError() => error.message,
    FormatException() => error.message,
    _ => error.toString().replaceFirst('Bad state: ', ''),
  };

  Future<void> _refresh() async {
    final request = ++_request;
    final version = c.version;
    if (d.nutrition == null && d.nutritionEdit == null) {
      if (mounted) setState(() => _ready = true);
      return;
    }
    try {
      final fields = await c.previewNutrition();
      final nutrition = fields.nutrition;
      final presentation = nutrition == null
          ? null
          : await widget.presenter(
              nutrition: nutrition,
              ingredients: fields.ingredients,
              makes: fields.servings,
              scaleHalfSteps: 2,
            );
      if (!mounted || request != _request || version != c.version) return;
      setState(() {
        _preview = nutrition;
        _presentation = presentation;
        _error = null;
        _ready = true;
        _basisUpdating = false;
        final projected = _perServing
            ? presentation?.perServingInputs
            : presentation?.wholeRecipeInputs;
        for (var index = 0; index < 6; index++) {
          final edit = d.nutritionEdit;
          final basisChanged =
              edit?.inputSections != null &&
              (edit!.inputMakes != d.servings ||
                  edit.inputServingOverride != edit.servingCount);
          _inputs[index] =
              (basisChanged ? null : edit?.values[index]) ??
              (projected != null && projected.length == 6
                  ? projected[index]
                  : '');
        }
        _servings =
            d.nutritionEdit?.servingCount ??
            presentation?.servings ??
            d.nutrition?.servings ??
            '';
      });
    } catch (error) {
      if (!mounted || request != _request || version != c.version) return;
      // An incomplete ingredient or recipe field must not erase saved numbers.
      if (!_ready && d.nutrition != null) {
        try {
          final original = await widget.presenter(
            nutrition: d.nutrition!,
            ingredients: d.fields().ingredients,
            makes: d.servings,
            scaleHalfSteps: 2,
          );
          if (!mounted || request != _request || version != c.version) return;
          _preview = d.nutrition;
          _presentation = original;
          final projected = _perServing
              ? original.perServingInputs
              : original.wholeRecipeInputs;
          for (var index = 0; index < 6; index++) {
            _inputs[index] = d.nutritionEdit?.values[index] ?? projected[index];
          }
        } catch (_) {
          // Leave raw recovery inputs intact if the bridge is unavailable.
        }
      }
      if (!mounted || request != _request || version != c.version) return;
      setState(() {
        _ready = true;
        _basisUpdating = false;
        _error = _message(error);
      });
    }
  }

  EditableNutrition _edit() {
    final edit = d.nutritionEdit ??= EditableNutrition(perServing: _perServing);
    edit.remove = false;
    return edit;
  }

  void _numberChanged(int index, String value) {
    final previous = d.nutritionEdit;
    if (previous?.inputSections != null &&
        (previous!.inputMakes != d.servings ||
            previous.inputServingOverride != previous.servingCount)) {
      c.settleNutritionPreview();
    }
    setState(() {
      _inputs[index] = value;
      final edit = _edit();
      edit.values[index] = value;
      // Entry uses the basis currently shown, even when a preserved source
      // serving count differs from the recipe's free-text Makes field.
      edit.captureInputs(d, displayedServings: _presentation?.servings);
      _error = null;
    });
    c.changed(structural: false);
  }

  void _servingsChanged(String value) {
    c.settleNutritionPreview();
    setState(() {
      _servings = value;
      _edit().servingCount = value;
      _error = null;
      _basisUpdating = true;
    });
    c.changed(structural: false);
  }

  Future<void> _confirmNumbers() async {
    final portion = _portionNeedsConfirmation;
    final inputVersion = c.version;
    final portionCount = _servings.trim();
    if (portion) {
      try {
        await core.applyNutritionEdit(
          original: d.nutrition,
          ingredients: d.fields().ingredients,
          makes: d.servings,
          servingCount: portionCount,
          perServing: true,
          values: List<String?>.filled(6, null),
          remove: false,
          confirm: true,
        );
      } catch (error) {
        if (mounted) setState(() => _error = _message(error));
        return;
      }
      if (!mounted || inputVersion != c.version) return;
    }
    final accepted = await confirmCookdex(
      context,
      title: portion ? 'Confirm servings?' : 'Confirm nutrition?',
      action: portion ? 'Confirm servings' : 'Confirm numbers',
      content: Text(
        portion
            ? 'These numbers are for ${d.nutrition?.portionLabel ?? 'one portion'}. '
                  'Confirm the whole recipe makes $portionCount of these portions before converting them.'
            : d.nutrition?.source == 'ai'
            ? 'Confirm you checked these numbers. They will be marked as entered manually.'
            : 'Confirm you checked these numbers for the current ingredients.',
      ),
    );
    if (!mounted || !accepted) return;
    if (inputVersion != c.version) {
      setState(
        () => _error = 'The recipe changed. Check the numbers and try again.',
      );
      return;
    }
    c.settleNutritionPreview();
    final edit = _edit();
    if (portion) {
      edit.servingCount = _servings;
    }
    edit.confirm = true;
    edit.captureInputs(
      d,
      displayedServings: portion ? null : _presentation?.servings,
    );
    c.changed(structural: false);
    await _refresh();
  }

  Future<void> _changeBasis(bool perServing) async {
    if (_switching || perServing == _perServing) return;
    if (_portionNeedsConfirmation) {
      await _confirmNumbers();
      if (!mounted || _portionNeedsConfirmation) return;
    }
    if (perServing && _presentation?.hasPerServing == false) {
      setState(() => _error = 'Set servings to enter per-serving nutrition.');
      return;
    }
    setState(() => _switching = true);
    try {
      if (d.nutritionEdit != null) {
        final version = c.version;
        final fields = await c.previewNutrition();
        if (!mounted || c.version != version) return;
        // Settle user edits before changing entry basis. Untouched integer
        // values remain the original core values, never the input projection.
        d.nutrition = fields.nutrition;
        d.nutritionEdit = null;
        c.changed(structural: false);
      }
      if (!mounted) return;
      setState(() => _perServing = perServing);
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _remove() async {
    final accepted = await confirmCookdex(
      context,
      title: 'Remove nutrition?',
      action: 'Remove',
      destructive: true,
      content: const Text('The recipe and its ingredients stay.'),
    );
    if (!mounted || !accepted) return;
    final original = d.nutrition;
    final edit = d.nutritionEdit == null
        ? null
        : EditableNutrition.fromJson(d.nutritionEdit!.toJson());
    d.nutrition = null;
    d.nutritionEdit = EditableNutrition(perServing: _perServing, remove: true);
    setState(() {
      _preview = null;
      _presentation = null;
      _inputs.fillRange(0, 6, '');
      _error = null;
    });
    c.changed(structural: false);
    showUndo(
      context,
      message: 'Nutrition removed',
      onUndo: () {
        if (!mounted) return;
        d.nutrition = original;
        d.nutritionEdit = edit;
        c.changed(structural: false);
        unawaited(_refresh());
      },
    );
  }

  Future<void> _addManually() async {
    setState(() => _focusCalories = false);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final target = _firstNumber.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(target, alignment: .25);
    }
    if (mounted) setState(() => _focusCalories = true);
  }

  String _previewLine(core.NutritionPresentation presentation) {
    final values = presentation.perServing;
    final parts = <String>[];
    for (var index = 0; index < 6; index++) {
      final name = index == 0 ? 'calories' : _labels[index].toLowerCase();
      parts.add(
        values[index] == '—'
            ? '$name unknown'
            : '${values[index]} ${_units[index]}${index == 0 ? '' : ' $name'}',
      );
    }
    return 'Per serving (1 of ${presentation.servings}): ${parts.join(' · ')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final presentation = _presentation;
    final nutrition = d.nutritionEdit?.remove == true
        ? null
        : _preview ?? d.nutrition;
    final pending = widget.estimateStatus.pending;
    final stale = presentation?.staleReason ?? '';
    final helper = d.smartCreated && nutrition?.source == 'ai'
        ? 'Worked out from this recipe’s amounts, so it can differ from the idea’s '
              '${widget.ideaKcal == null ? 'rough estimate' : '~${widget.ideaKcal} kcal'}. '
              'Changing a number marks these as entered manually.'
        : "Leave a box blank if you don’t know it."
              '${nutrition != null && nutrition.source != 'cook' ? ' Changing a number marks these as entered manually.' : ''}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 12),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text('Nutrition', style: theme.textTheme.titleLarge),
              if (nutrition != null) NutritionSourceLabel(nutrition: nutrition),
            ],
          ),
        ),
        if (pending || widget.estimateStatus.failed) ...[
          NutritionEstimateMessage(
            status: widget.estimateStatus,
            onCancel: widget.onCancel,
            onRetry: widget.onRetry ?? widget.onEstimate,
            onEdit: _addManually,
            showSaveHint: d.imported && pending,
            placeholders: nutrition == null,
          ),
          const SizedBox(height: 12),
        ],
        if (!pending || nutrition != null) ...[
          if (stale.isNotEmpty && nutrition != null) ...[
            NutritionNotice(
              text: nutritionStaleText(nutrition, stale),
              action: nutrition.source == 'ai'
                  ? 'Re-estimate'
                  : 'Confirm numbers',
              onAction: nutrition.source == 'ai'
                  ? widget.onEstimate
                  : _confirmNumbers,
            ),
            const SizedBox(height: 12),
          ],
          if (!_plainYield || _portionNeedsConfirmation) ...[
            widget.fieldBuilder(
              id: 'nutrition-servings',
              label: 'Servings for nutrition',
              readValue: () => _servings,
              onChanged: _servingsChanged,
              error:
                  _servings.isNotEmpty &&
                      (!RegExp(r'^(?:\d+(?:\.\d+)?|\d+/\d+)$')
                              .hasMatch(_servings.trim()) ||
                          RegExp(r'^0+(?:\.0+)?$').hasMatch(_servings.trim()))
                  ? 'Enter a positive number.'
                  : null,
              autofocus: widget.focusServings,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
              child: Text(
                d.servings.trim().isEmpty
                    ? 'Set servings to see per-serving nutrition.'
                    : 'Makes says “${d.servings}”, so cookdex needs a number here.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
          if (_portionNeedsConfirmation) ...[
            NutritionNotice(
              text:
                  'The site’s numbers are per ${d.nutrition?.portionLabel ?? 'portion'}. '
                  'Confirm the recipe’s servings to calculate a whole-recipe total.',
              action: 'Confirm servings',
              onAction: _confirmNumbers,
            ),
            const SizedBox(height: 12),
          ],
          if (presentation?.hasWholeRecipe != false || nutrition == null)
            NutritionBasisSwitch(
              perServing: _perServing,
              onChanged: _changeBasis,
              trailing: _error != null
                  ? null
                  : Text(
                      _plainYield
                          ? 'Makes ${d.servings}'
                          : _perServing && presentation?.servings != null
                          ? '${presentation!.servings} servings'
                          : 'Whole recipe',
                      style: theme.textTheme.bodySmall,
                    ),
            )
          else
            Text(
              'Per ${nutrition.portionLabel ?? 'portion'}',
              style: theme.textTheme.labelLarge,
            ),
          const SizedBox(height: 18),
          if (!_ready)
            const LinearProgressIndicator()
          else
            AbsorbPointer(
              absorbing: _basisUpdating,
              child: Opacity(
                opacity: pending ? .55 : 1,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 580 ? 3 : 2;
                    final width =
                        (constraints.maxWidth - 12 * (columns - 1)) / columns;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 18,
                      children: [
                        for (var index = 0; index < 6; index++)
                          SizedBox(
                            key: index == 0 ? _firstNumber : null,
                            width: width,
                            child: widget.fieldBuilder(
                              id: 'nutrition-$index',
                              label: _labels[index],
                              readValue: () => _inputs[index],
                              onChanged: (value) =>
                                  _numberChanged(index, value),
                              unit: _units[index],
                              error:
                                  _inputs[index].trim().isNotEmpty &&
                                      !_decimal.hasMatch(_inputs[index].trim())
                                  ? 'Enter 0 or a positive number.'
                                  : null,
                              autofocus: index == 0 && _focusCalories,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ],
          if (!_perServing &&
              presentation?.hasPerServing == true &&
              _error == null) ...[
            const SizedBox(height: 16),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _previewLine(presentation!),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            helper,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            children: [
              if (nutrition != null ||
                  _inputs.any((value) => value.trim().isNotEmpty))
                TextButton.icon(
                  onPressed: _remove,
                  icon: const Icon(Symbols.delete_outline),
                  label: const Text('Remove nutrition'),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                ),
              if (!pending &&
                  !widget.estimateStatus.failed &&
                  nutrition == null)
                OutlinedButton.icon(
                  onPressed: widget.onEstimate,
                  icon: const Icon(Symbols.auto_awesome),
                  label: const Text('Estimate'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
