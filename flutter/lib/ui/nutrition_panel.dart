import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../app_platform.dart' show webSourceUri;
import '../create_preferences.dart';
import '../nutrition_presentation.dart';
import '../src/rust/api.dart' as core;
import 'components.dart';
import 'facelift_tokens.dart';

IconData _sourceIcon(core.Nutrition nutrition) => switch (nutrition.source) {
  'ai' => Symbols.auto_awesome,
  'site' => Symbols.link,
  _ => Symbols.edit,
};

class NutritionSourceLabel extends StatelessWidget {
  const NutritionSourceLabel({super.key, required this.nutrition, this.onTap});
  final core.Nutrition nutrition;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = nutritionSourceLabel(nutrition);
    final contents = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _sourceIcon(nutrition),
            size: 18,
            color: nutrition.source == 'ai'
                ? theme.colorScheme.tertiary
                : theme.colorScheme.primary,
          ),
          const SizedBox(width: 6),
          Flexible(child: Text(label, style: theme.textTheme.labelLarge)),
        ],
      ),
    );
    return Semantics(
      label: onTap == null ? label : '$label. Show details',
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(FaceliftTokens.tagRadius),
        child: onTap == null
            ? contents
            : InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(FaceliftTokens.tagRadius),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: contents,
                ),
              ),
      ),
    );
  }
}

class NutritionValues extends StatelessWidget {
  const NutritionValues({
    super.key,
    required this.values,
    this.kcalTilde = false,
    this.compact = false,
  });
  final List<String> values;
  final bool kcalTilde;
  final bool compact;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      assert(values.length == 6);
      final theme = Theme.of(context);
      final scale = MediaQuery.textScalerOf(context);
      final valueStyle =
          (compact
                  ? theme.textTheme.bodyMedium
                  : theme.textTheme.headlineSmall)!
              .copyWith(fontWeight: FontWeight.w700);
      final unitStyle =
          (compact ? theme.textTheme.bodySmall! : theme.textTheme.bodyMedium!)
              .copyWith(
                fontSize: compact ? 13 : null,
                color: theme.colorScheme.onSurfaceVariant,
              );
      final labelStyle = theme.textTheme.bodyMedium!.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      );
      var minWidth = 0.0;
      String suffix(int i) => compact
          ? i == 0
                ? ' kcal'
                : '${values[i] == '—' ? '' : ' ${nutritionUnits[i]}'} ${nutritionLabels[i].toLowerCase()}'
          : values[i] == '—'
          ? ''
          : ' ${nutritionUnits[i]}';
      for (var i = 0; i < 6; i++) {
        final measure = TextPainter(
          text: TextSpan(
            children: [
              TextSpan(
                text:
                    '${i == 0 && kcalTilde && values[i] != '—' ? '~' : ''}${values[i]}',
                style: valueStyle,
              ),
              TextSpan(text: suffix(i), style: unitStyle),
            ],
          ),
          textDirection: Directionality.of(context),
          textScaler: scale,
        )..layout();
        minWidth = minWidth < measure.width ? measure.width : minWidth;
        measure.dispose();
      }
      final gap = compact ? 8.0 : 12.0;
      // A single wide row follows available space, including system/recipe text
      // scaling. Narrow and enlarged-text layouts can use fewer than 3 columns.
      final available = constraints.maxWidth;
      final columns = available >= minWidth * 6 + gap * 5
          ? 6
          : available >= minWidth * 3 + gap * 2
          ? 3
          : available >= minWidth * 2 + gap
          ? 2
          : 1;
      final width = (available - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: compact ? 8 : 20,
        children: [
          for (var i = 0; i < 6; i++)
            SizedBox(
              width: width,
              child: Semantics(
                label: nutritionValueSemantics(
                  i,
                  values[i],
                  approximate: i == 0 && kcalTilde,
                ),
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                '${i == 0 && kcalTilde && values[i] != '—' ? '~' : ''}${values[i]}',
                            style: valueStyle.copyWith(
                              color: values[i] == '—'
                                  ? theme.colorScheme.onSurfaceVariant
                                  : null,
                            ),
                          ),
                          TextSpan(text: suffix(i), style: unitStyle),
                        ],
                      ),
                    ),
                    if (!compact) ...[
                      const SizedBox(height: 2),
                      Text(nutritionLabels[i], style: labelStyle),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

class NutritionNotice extends StatelessWidget {
  const NutritionNotice({
    super.key,
    required this.text,
    this.action,
    this.onAction,
  });
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: colors.tertiaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final large =
                MediaQuery.textScalerOf(context).scale(14) > 20 ||
                constraints.maxWidth < 280;
            final message = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Icon(
                    Symbols.warning_amber,
                    color: colors.onTertiaryContainer,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(color: colors.onTertiaryContainer),
                  ),
                ),
              ],
            );
            final button = action == null
                ? null
                : TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.onTertiaryContainer,
                    ),
                    child: Text(action!),
                  );
            return large
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      message,
                      if (button != null)
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: button,
                        ),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: message),
                      if (button != null) ...[const SizedBox(width: 4), button],
                    ],
                  );
          },
        ),
      ),
    );
  }
}

class NutritionBasisSwitch extends StatelessWidget {
  const NutritionBasisSwitch({
    super.key,
    required this.perServing,
    required this.onChanged,
    this.trailing,
  });
  final bool perServing;
  final ValueChanged<bool> onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final theme = Theme.of(context);
      final widths = <double>[];
      for (final label in ['Per serving', 'Whole recipe']) {
        final measure = TextPainter(
          text: TextSpan(text: label, style: theme.textTheme.labelLarge),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        widths.add(measure.width + 24);
        measure.dispose();
      }
      final horizontalWidth = widths.reduce((a, b) => a + b) + 8;
      final vertical = horizontalWidth > constraints.maxWidth;
      final switcher = Container(
        width: vertical ? constraints.maxWidth : horizontalWidth,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(vertical ? 20 : 40),
        ),
        child: Flex(
          direction: vertical ? Axis.vertical : Axis.horizontal,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in [
              (true, 'Per serving'),
              (false, 'Whole recipe'),
            ])
              SizedBox(
                width: vertical ? double.infinity : widths[entry.$1 ? 0 : 1],
                child: Semantics(
                  selected: perServing == entry.$1,
                  child: TextButton(
                    onPressed: () => onChanged(entry.$1),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      backgroundColor: perServing == entry.$1
                          ? theme.colorScheme.primaryContainer
                          : null,
                      foregroundColor: perServing == entry.$1
                          ? theme.colorScheme.onPrimaryContainer
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    child: Text(entry.$2),
                  ),
                ),
              ),
          ],
        ),
      );
      if (trailing == null) return switcher;
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 8,
        children: [switcher, trailing!],
      );
    },
  );
}

class NutritionEstimateMessage extends StatelessWidget {
  const NutritionEstimateMessage({
    super.key,
    required this.status,
    this.onCancel,
    this.onRetry,
    this.onEdit,
    this.showSaveHint = false,
    this.placeholders = true,
  });
  final NutritionEstimateStatus status;
  final VoidCallback? onCancel, onRetry, onEdit;
  final bool showSaveHint, placeholders;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!status.pending && !status.failed) return const SizedBox.shrink();
    final message = status.failed
        ? status.message ?? "Couldn't estimate nutrition. Try again."
        : status.phase == NutritionEstimatePhase.reestimating
        ? 'Re-estimating…'
        : 'Estimating nutrition…';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: status.failed
                    ? Icon(
                        Symbols.error_outline,
                        color: theme.colorScheme.error,
                      )
                    : const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(message),
                ),
              ),
              if (status.pending)
                TextButton(onPressed: onCancel, child: const Text('Cancel')),
            ],
          ),
        ),
        if (status.pending && showSaveHint)
          const Padding(
            padding: EdgeInsets.only(left: 32, top: 4),
            child: Text(
              "You can save now. The estimate is added to the recipe when it's ready.",
            ),
          ),
        if (status.failed)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Symbols.refresh),
                label: const Text('Try again'),
              ),
              TextButton(onPressed: onEdit, child: const Text('Add manually')),
            ],
          ),
        if (status.pending && placeholders) ...[
          const SizedBox(height: 20),
          ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: 16,
                runSpacing: 20,
                children: [
                  for (var i = 0; i < 6; i++)
                    SizedBox(
                      width: (constraints.maxWidth - 32) / 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            height: 24,
                            width: 64,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: .06,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            height: 12,
                            width: 48,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: .04,
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class NutritionPanel extends StatefulWidget {
  const NutritionPanel({
    super.key,
    required this.nutrition,
    required this.presentation,
    required this.makes,
    required this.source,
    this.scaleHalfSteps = 2,
    this.status = const NutritionEstimateStatus.idle(),
    this.onEstimate,
    this.onCancel,
    this.onEdit,
    this.onSetServings,
    this.presentationFailed = false,
    this.onRetryPresentation,
  });
  final core.Nutrition? nutrition;
  final core.NutritionPresentation? presentation;
  final String makes, source;
  final int scaleHalfSteps;
  final NutritionEstimateStatus status;
  final VoidCallback? onEstimate,
      onCancel,
      onEdit,
      onSetServings,
      onRetryPresentation;
  final bool presentationFailed;

  @override
  State<NutritionPanel> createState() => _NutritionPanelState();
}

class _NutritionPanelState extends State<NutritionPanel> {
  bool _perServing = true;

  Future<void> _details() async {
    final nutrition = widget.nutrition;
    if (nutrition == null) return;
    final action = await showNutritionSourceDetails(
      context,
      nutrition: nutrition,
      source: widget.source,
    );
    if (!mounted) return;
    if (action == NutritionSourceAction.estimate) widget.onEstimate?.call();
    if (action == NutritionSourceAction.edit) widget.onEdit?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = widget.nutrition;
    final p = widget.presentation;
    final hasValues = n != null && p != null;
    final showValues =
        hasValues && widget.status.phase != NutritionEstimatePhase.estimating;
    final perServing =
        p != null && p.hasPerServing && (_perServing || !p.hasWholeRecipe);
    final stale = n == null || p == null
        ? ''
        : nutritionStaleText(n, p.staleReason);
    final source = n == null
        ? null
        : NutritionSourceLabel(nutrition: n, onTap: _details);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Nutrition',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            ?source,
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.secondaryContainer.withValues(alpha: .5),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.presentationFailed) ...[
                const Text('Nutrition could not be shown.'),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: widget.onRetryPresentation,
                    child: const Text('Retry'),
                  ),
                ),
              ] else if (widget.status.pending || widget.status.failed) ...[
                NutritionEstimateMessage(
                  status: widget.status,
                  onCancel: widget.onCancel,
                  onRetry: widget.onEstimate,
                  onEdit: widget.onEdit,
                  placeholders: !hasValues,
                ),
                if (showValues) const SizedBox(height: 16),
              ] else if (!hasValues) ...[
                if (n != null)
                  const Center(child: CircularProgressIndicator())
                else ...[
                  const Text('No nutrition for this recipe yet.'),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      OutlinedButton.icon(
                        onPressed: widget.onEstimate,
                        icon: Icon(
                          Symbols.auto_awesome,
                          color: theme.colorScheme.tertiary,
                        ),
                        label: const Text('Estimate'),
                      ),
                      TextButton(
                        onPressed: widget.onEdit,
                        child: const Text('Add manually'),
                      ),
                    ],
                  ),
                ],
              ],
              if (showValues && !widget.presentationFailed) ...[
                if (stale.isNotEmpty && !widget.status.pending) ...[
                  NutritionNotice(
                    text: stale,
                    action: nutritionStaleAction(n, p.staleReason),
                    onAction:
                        n.source == 'cook' && p.staleReason != 'importedText'
                        ? widget.onEdit
                        : widget.onEstimate,
                  ),
                  const SizedBox(height: 16),
                ],
                if (!widget.status.pending) ...[
                  if (p.hasPerServing && p.hasWholeRecipe)
                    NutritionBasisSwitch(
                      perServing: perServing,
                      onChanged: (value) => setState(() => _perServing = value),
                      trailing: Text(
                        _basisLabel(p),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    Text(
                      p.hasPerServing
                          ? 'Per serving${p.portionLabel == null ? '' : ' · ${p.portionLabel}'}'
                          : 'Whole recipe${widget.makes.trim().isEmpty ? '' : ' · makes ${widget.makes.trim()}'}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
                Opacity(
                  opacity: widget.status.pending ? .5 : 1,
                  child: NutritionValues(
                    values: perServing ? p.perServing : p.wholeRecipe,
                  ),
                ),
                if (!p.hasPerServing && p.hasWholeRecipe) ...[
                  const SizedBox(height: 20),
                  const Divider(),
                  const SizedBox(height: 8),
                  const Text(
                    'Add how many servings it makes to see per serving.',
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: widget.onSetServings,
                      child: const Text('Set servings'),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  String _basisLabel(core.NutritionPresentation p) {
    if (p.portionLabel != null &&
        p.portionLabel!.isNotEmpty &&
        p.servings == null) {
      return p.portionLabel!;
    }
    final count = p.scaledServings ?? p.servings;
    if (count == null) return p.portionLabel ?? '';
    final scale = widget.scaleHalfSteps;
    final multiplier = scale.isEven ? '${scale ~/ 2}' : '${scale ~/ 2}.5';
    final portion = p.portionLabel;
    final showPortion =
        portion != null &&
        portion.isNotEmpty &&
        !{
          '1 serving',
          '1 portion',
          'serving',
          'portion',
        }.contains(portion.toLowerCase());
    return '$count ${count == '1' ? 'serving' : 'servings'}${scale == 2 ? '' : ' · $multiplier×'}${showPortion ? ' · $portion each' : ''}';
  }
}

enum NutritionSourceAction { estimate, edit }

Future<NutritionSourceAction?> showNutritionSourceDetails(
  BuildContext context, {
  required core.Nutrition nutrition,
  required String source,
}) => showCookdexSheet<NutritionSourceAction>(
  context,
  child: Builder(
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final ai = nutrition.source == 'ai';
      final site = nutrition.source == 'site';
      final date = nutrition.estimatedAt == null
          ? null
          : DateTime.tryParse(nutrition.estimatedAt!);
      final domain = webSourceUri(source)?.host;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                _sourceIcon(nutrition),
                color: ai
                    ? theme.colorScheme.tertiary
                    : theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  nutritionSourceLabel(nutrition),
                  style: FaceliftTokens.sheetTitle(sheetContext),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            ai
                ? "Gemini worked these out from this recipe's ingredients and amounts. Estimates are approximate, especially for oil, salt and portion sizes."
                : site
                ? "The recipe's website listed these numbers."
                : 'You entered or changed these numbers.',
          ),
          if (ai && date != null) ...[
            const SizedBox(height: 16),
            Text(
              'Estimated ${MaterialLocalizations.of(sheetContext).formatShortDate(date.toLocal())}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (ai &&
              (nutrition.model != null || nutrition.thinking != null)) ...[
            const SizedBox(height: 8),
            Text(
              [
                if (nutrition.model != null)
                  CreatePreferences.modelName(nutrition.model!),
                if (nutrition.thinking != null)
                  CreatePreferences.thinkingName(nutrition.thinking!),
              ].join(' · '),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (site && domain != null) ...[
            const SizedBox(height: 12),
            Text(
              domain,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 24),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            children: [
              OutlinedButton.icon(
                onPressed: () =>
                    Navigator.pop(sheetContext, NutritionSourceAction.estimate),
                icon: Icon(
                  Symbols.auto_awesome,
                  color: theme.colorScheme.tertiary,
                ),
                label: Text(
                  ai
                      ? 'Re-estimate'
                      : site
                      ? 'Estimate instead'
                      : 'Estimate',
                ),
              ),
              FilledButton.tonal(
                onPressed: () =>
                    Navigator.pop(sheetContext, NutritionSourceAction.edit),
                child: const Text('Edit numbers'),
              ),
            ],
          ),
        ],
      );
    },
  ),
);

Future<bool> showNutritionReplaceSheet(
  BuildContext context, {
  required core.Nutrition current,
  required core.NutritionPresentation currentPresentation,
  required core.Nutrition proposed,
  required core.NutritionPresentation proposedPresentation,
  required String source,
}) async =>
    await showCookdexSheet<bool>(
      context,
      child: Builder(
        builder: (sheetContext) {
          final theme = Theme.of(sheetContext);
          final site = current.source == 'site';
          final domain = webSourceUri(source)?.host;
          final sameServingBasis =
              currentPresentation.servings == proposedPresentation.servings &&
              currentPresentation.portionLabel ==
                  proposedPresentation.portionLabel;
          final bothHaveTotals =
              currentPresentation.hasWholeRecipe &&
              proposedPresentation.hasWholeRecipe;
          final perServing =
              currentPresentation.hasPerServing &&
              proposedPresentation.hasPerServing &&
              (sameServingBasis || !bothHaveTotals);
          final before = perServing
              ? currentPresentation.perServing
              : currentPresentation.wholeRecipe;
          final after = perServing
              ? proposedPresentation.perServing
              : proposedPresentation.wholeRecipe;
          Widget cell(String text, {bool bold = false, Color? color}) =>
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 4,
                ),
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: bold ? FontWeight.w700 : null,
                    color: color,
                  ),
                ),
              );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Use the new estimate?',
                style: FaceliftTokens.sheetTitle(sheetContext),
              ),
              const SizedBox(height: 16),
              Text(
                site
                    ? 'It replaces the numbers from ${domain ?? "the recipe's website"}.'
                    : 'It replaces the numbers you entered.',
              ),
              const SizedBox(height: 16),
              Text(
                '${perServing ? 'Per serving' : 'Whole recipe'}${perServing && sameServingBasis && proposedPresentation.servings != null ? ' · ${proposedPresentation.servings} servings' : ''}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (perServing && !sameServingBasis) ...[
                const SizedBox(height: 8),
                Text(
                  '${nutritionSourceLabel(current)}: ${currentPresentation.portionLabel ?? '${currentPresentation.servings ?? 'Unknown'} servings'}. '
                  '${nutritionSourceLabel(proposed)}: ${proposedPresentation.portionLabel ?? '${proposedPresentation.servings ?? 'Unknown'} servings'}.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 12),
              Table(
                columnWidths: const {
                  0: FlexColumnWidth(1.05),
                  1: FlexColumnWidth(1),
                  2: FlexColumnWidth(1.2),
                },
                border: TableBorder(
                  horizontalInside: BorderSide(
                    color: theme.colorScheme.outlineVariant,
                  ),
                ),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(
                    children: [
                      const SizedBox.shrink(),
                      cell(
                        nutritionSourceLabel(current),
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      cell(
                        nutritionSourceLabel(proposed),
                        color: theme.colorScheme.tertiary,
                      ),
                    ],
                  ),
                  for (var i = 0; i < 6; i++)
                    TableRow(
                      children: [
                        cell(
                          nutritionLabels[i],
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        Semantics(
                          label: nutritionValueSemantics(i, before[i]),
                          excludeSemantics: true,
                          child: cell(
                            '${before[i]}${before[i] == '—' ? '' : ' ${nutritionUnits[i]}'}',
                          ),
                        ),
                        Semantics(
                          label: nutritionValueSemantics(i, after[i]),
                          excludeSemantics: true,
                          child: cell(
                            '${after[i]}${after[i] == '—' ? '' : ' ${nutritionUnits[i]}'}',
                            bold: true,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(sheetContext, false),
                    child: Text(site ? 'Keep site numbers' : 'Keep my numbers'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(sheetContext, true),
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.colorScheme.tertiary,
                      foregroundColor: theme.colorScheme.onTertiary,
                    ),
                    child: const Text('Use estimate'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    ) ??
    false;
