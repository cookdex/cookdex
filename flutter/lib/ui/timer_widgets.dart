import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_symbols_icons/symbols.dart';

import '../kitchen_timers.dart';
import 'facelift_tokens.dart';
import 'timer_step_hit_region.dart';

const _timerLimitMessage = 'You can run up to 10 timers at once.';
const _tabularFigures = [FontFeature.tabularFigures()];

String _timerCountdownSample(KitchenTimer timer) =>
    timer.state == KitchenTimerState.done
    ? 'Done'
    : timer.length.inHours >= 10
    ? '88:88:88'
    : timer.length.inHours > 0
    ? '8:88:88'
    : '88:88';

String _timerPillCaption(KitchenTimer timer) {
  final name = timer.label.characters.length > 14
      ? '${timer.label.characters.take(13)}…'
      : timer.label;
  return timer.state == KitchenTimerState.paused ? '$name · Paused' : name;
}

// A Scaffold's snackbar is beneath its modal bottom sheet. Keep timer feedback
// in the root overlay so Undo remains visible both in and after the sheet.
final _timerFeedback = Expando<_TimerFeedback>();

_TimerFeedback _feedbackFor(BuildContext context) {
  final overlay = Overlay.of(context, rootOverlay: true);
  return _timerFeedback[overlay] ??= _TimerFeedback(overlay);
}

void _showTimerFeedback(
  BuildContext context,
  String message, {
  VoidCallback? onUndo,
}) =>
    _feedbackFor(context)
        .show(message, theme: Theme.of(context), onUndo: onUndo);

class _TimerFeedback {
  _TimerFeedback(this.overlay);
  final OverlayState overlay;
  OverlayEntry? _entry;

  void dismiss() {
    final entry = _entry;
    _entry = null;
    if (entry == null) return;
    if (overlay.mounted) entry.remove();
    entry.dispose();
  }

  void show(String message, {required ThemeData theme, VoidCallback? onUndo}) {
    if (!overlay.mounted) return;
    dismiss();
    final entry = OverlayEntry(
      builder: (context) => _TimerFeedbackMessage(
        message: message,
        theme: theme,
        onDismiss: dismiss,
        onUndo: onUndo == null
            ? null
            : () {
                dismiss();
                onUndo();
              },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }
}

class _TimerFeedbackMessage extends StatefulWidget {
  const _TimerFeedbackMessage({
    required this.message,
    required this.theme,
    required this.onDismiss,
    this.onUndo,
  });
  final String message;
  final ThemeData theme;
  final VoidCallback onDismiss;
  final VoidCallback? onUndo;

  @override
  State<_TimerFeedbackMessage> createState() => _TimerFeedbackMessageState();
}

class _TimerFeedbackMessageState extends State<_TimerFeedbackMessage> {
  Timer? _expiry;

  @override
  void initState() {
    super.initState();
    _expiry = Timer(const Duration(seconds: 4), widget.onDismiss);
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.theme.colorScheme;
    final snack = widget.theme.snackBarTheme;
    return Positioned.fill(
      child: SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Theme(
                data: widget.theme,
                child: Dismissible(
                  key: const Key('timer-feedback'),
                  direction: DismissDirection.horizontal,
                  onDismissed: (_) => widget.onDismiss(),
                  child: Semantics(
                    liveRegion: true,
                    container: true,
                    child: Material(
                      elevation: 6,
                      color:
                          snack.backgroundColor ??
                          colors.surfaceContainerHighest,
                      shape:
                          snack.shape ??
                          RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                widget.message,
                                style:
                                    snack.contentTextStyle ??
                                    TextStyle(color: colors.onSurface),
                              ),
                            ),
                            if (widget.onUndo != null) ...[
                              const SizedBox(width: 12),
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor:
                                      snack.actionTextColor ?? colors.primary,
                                ),
                                onPressed: widget.onUndo,
                                child: const Text('Undo'),
                              ),
                            ] else
                              const SizedBox(height: 36),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _timerAction(
  BuildContext context,
  Future<void> Function() action, {
  String failure = 'Could not update timer.',
}) async {
  try {
    await action();
  } catch (_) {
    if (context.mounted) {
      _showTimerFeedback(context, failure);
    }
  }
}

String _spokenDuration(Duration duration) {
  final seconds = math.max(0, (duration.inMilliseconds / 1000).ceil());
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final rest = seconds % 60;
  return [
    if (hours > 0) '$hours ${hours == 1 ? 'hour' : 'hours'}',
    if (minutes > 0) '$minutes ${minutes == 1 ? 'minute' : 'minutes'}',
    if (rest > 0 || seconds == 0) '$rest ${rest == 1 ? 'second' : 'seconds'}',
  ].join(' ');
}

String _extensionLabel(Duration duration) {
  final seconds = duration.inSeconds;
  if (seconds % 3600 == 0) return '+${seconds ~/ 3600} hr';
  if (seconds % 60 == 0) return '+${seconds ~/ 60} min';
  if (seconds < 60) return '+$seconds sec';
  return '+${seconds ~/ 60} min ${seconds % 60} sec';
}

/// Keep ticking clocks silent, but read the current time when a screen reader
/// returns to this control. This wrapper never subscribes to countdown ticks.
class _TimerFocusSemantics extends StatefulWidget {
  const _TimerFocusSemantics({
    required this.label,
    required this.child,
    this.button,
    this.onTap,
    this.excludeSemantics = false,
  });

  final String Function() label;
  final Widget child;
  final bool? button;
  final VoidCallback? onTap;
  final bool excludeSemantics;

  @override
  State<_TimerFocusSemantics> createState() => _TimerFocusSemanticsState();
}

class _TimerFocusSemanticsState extends State<_TimerFocusSemantics> {
  late String _label = widget.label();

  @override
  void didUpdateWidget(_TimerFocusSemantics oldWidget) {
    super.didUpdateWidget(oldWidget);
    _label = widget.label();
  }

  void _refreshLabel() {
    final label = widget.label();
    if (label != _label) setState(() => _label = label);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: _label,
    button: widget.button,
    onTap: widget.onTap,
    excludeSemantics: widget.excludeSemantics,
    onDidGainAccessibilityFocus: _refreshLabel,
    child: widget.child,
  );
}

/// Only this text listens to the clock; its surrounding controls stay mounted.
class _TimerCountdown extends StatelessWidget {
  const _TimerCountdown({
    required this.timers,
    required this.timer,
    required this.style,
    this.prefix = '',
  });

  final KitchenTimers timers;
  final KitchenTimer timer;
  final TextStyle style;
  final String prefix;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          var displayStyle = style.copyWith(fontFeatures: _tabularFigures);
          if (constraints.maxWidth.isFinite) {
            final sample = _timerCountdownSample(timer);
            final painter = TextPainter(
              text: TextSpan(text: '$prefix$sample', style: displayStyle),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout();
            if (painter.width > constraints.maxWidth + .001 &&
                painter.width > 0) {
              displayStyle = displayStyle.copyWith(
                fontSize:
                    (displayStyle.fontSize ?? 16) *
                    constraints.maxWidth /
                    painter.width,
              );
            }
            painter.dispose();
          }
          return ValueListenableBuilder<DateTime>(
            valueListenable: timers.ticks,
            builder: (context, now, _) => Text(
              '$prefix${timer.state == KitchenTimerState.done ? 'Done' : formatTimerCountdown(timer.remaining(now))}',
              maxLines: 1,
              softWrap: false,
              style: displayStyle,
            ),
          );
        },
      ),
    ),
  );
}

class _TimerProgress extends StatelessWidget {
  const _TimerProgress({
    required this.timers,
    required this.timer,
    required this.color,
    this.ring = false,
  });

  final KitchenTimers timers;
  final KitchenTimer timer;
  final Color color;
  final bool ring;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: ValueListenableBuilder<DateTime>(
        valueListenable: timers.ticks,
        builder: (context, now, _) {
          final track = Theme.of(context).colorScheme.outlineVariant;
          if (ring) {
            return SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                value: timer.progress(now),
                color: color,
                backgroundColor: track,
                strokeWidth: 3,
                strokeCap: StrokeCap.round,
              ),
            );
          }
          return LinearProgressIndicator(
            value: timer.progress(now),
            color: color,
            backgroundColor: track,
            minHeight: 4,
            borderRadius: BorderRadius.circular(2),
          );
        },
      ),
    ),
  );
}

// Measure only when the row's structure or constraints rebuild, never from
// countdown ticks. Stable digit samples also prevent widths changing each second.
List<({double width, double padding})> _timerPillWidths(
  BuildContext context,
  List<KitchenTimer> entries,
  double available,
) {
  if (entries.length == 1) return [(width: available, padding: 12)];
  final theme = Theme.of(context);
  final inherited = DefaultTextStyle.of(context).style;
  double measure(String text, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: inherited.merge(style)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  final widths = [
    for (final timer in entries)
      24.0 +
          (timer.state == KitchenTimerState.running ? 20 : 22) +
          8 +
          math.max(
            measure(_timerPillCaption(timer), theme.textTheme.labelSmall),
            measure(
              _timerCountdownSample(timer),
              theme.textTheme.titleMedium!.copyWith(
                height: 1.15,
                fontFeatures: _tabularFigures,
              ),
            ),
          ),
  ];
  final total =
      widths.fold(0.0, (sum, width) => sum + width) + (entries.length - 1) * 8;
  if (total <= available) {
    return List.filled(entries.length, (
      width: (available - (entries.length - 1) * 8) / entries.length,
      padding: 12.0,
    ));
  }

  final natural = List<double>.of(widths);
  var start = 0.0;
  for (var index = 0; index < widths.length; index++) {
    if (start + widths[index] > available) {
      // Keep the natural peek wherever it lands. At a near-hidden edge,
      // recover only the missing part of a 16 dp cue from visible pills.
      // This removes at most 24 dp in total, including an 8 dp gap seam.
      var deficit = 16 - (available - start);
      var candidates = [for (var i = 0; i < index; i++) i];
      while (deficit > .001 && candidates.isNotEmpty) {
        final share = deficit / candidates.length;
        for (final i in candidates) {
          final reduction = math.min(share, math.max(0.0, widths[i] - 48));
          widths[i] -= reduction;
          deficit -= reduction;
        }
        candidates = candidates.where((i) => widths[i] > 48.001).toList();
      }
      break;
    }
    start += widths[index] + 8;
  }
  return [
    for (var index = 0; index < widths.length; index++)
      (
        width: widths[index],
        // The small cue correction consumes padding, not readable text.
        padding: math.max(0.0, 12 - (natural[index] - widths[index]) / 2),
      ),
  ];
}

/// The timer row is inserted inside the existing Cook navigation panel.
class TimerPillRow extends StatelessWidget {
  const TimerPillRow({
    super.key,
    required this.timers,
    required this.onOpen,
    required this.onAdd,
  });

  final KitchenTimers timers;
  final ValueChanged<String> onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: timers,
    builder: (context, _) {
      final entries = timers.timers;
      if (entries.isEmpty) return const SizedBox.shrink();
      return LayoutBuilder(
        builder: (context, constraints) {
          final available = math.max(0.0, constraints.maxWidth - 56);
          final widths = _timerPillWidths(context, entries, available);
          return Row(
            key: const Key('timer-pill-row'),
            children: [
              Expanded(
                child: SingleChildScrollView(
                  key: const Key('timer-pill-scroll'),
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (index, timer) in entries.indexed) ...[
                        if (index > 0) const SizedBox(width: 8),
                        SizedBox(
                          width: widths[index].width,
                          child: _TimerPill(
                            key: ValueKey('timer-pill-${timer.id}'),
                            timers: timers,
                            timer: timer,
                            horizontalPadding: widths[index].padding,
                            onTap: () => onOpen(timer.id),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                key: const Key('timer-bar-add'),
                tooltip: 'Add a timer',
                onPressed: onAdd,
                icon: const Icon(Symbols.add),
              ),
            ],
          );
        },
      );
    },
  );
}

class _TimerPill extends StatelessWidget {
  const _TimerPill({
    super.key,
    required this.timers,
    required this.timer,
    required this.onTap,
    required this.horizontalPadding,
  });

  final KitchenTimers timers;
  final KitchenTimer timer;
  final VoidCallback onTap;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final done = timer.state == KitchenTimerState.done;
    final paused = timer.state == KitchenTimerState.paused;
    final foreground = done
        ? colors.onTertiary
        : paused
        ? colors.onSurfaceVariant
        : colors.onSurface;
    final label = _timerPillCaption(timer);
    String semanticLabel() => done
        ? '${timer.label} timer is done. Show it'
        : '${timer.label} timer${paused ? ', paused' : ''}, ${_spokenDuration(timer.remaining(timers.now))} left. Show all timers';
    return _TimerFocusSemantics(
      label: semanticLabel,
      button: true,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: done
            ? colors.tertiary
            : paused
            ? Colors.transparent
            : colors.surfaceContainerHighest,
        shape: StadiumBorder(
          side: paused ? BorderSide(color: colors.outline) : BorderSide.none,
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: 5,
              ),
              child: Row(
                children: [
                  if (done || paused)
                    Icon(
                      done ? Symbols.notifications_active : Symbols.pause,
                      size: 22,
                      color: foreground,
                    )
                  else
                    _TimerProgress(
                      timers: timers,
                      timer: timer,
                      color: colors.primary,
                      ring: true,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: done ? foreground : colors.onSurfaceVariant,
                          ),
                        ),
                        _TimerCountdown(
                          timers: timers,
                          timer: timer,
                          style: theme.textTheme.titleMedium!.copyWith(
                            color: foreground,
                            height: 1.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The caller retains its existing zero-timer Cook button.
class CookTimerButton extends StatelessWidget {
  const CookTimerButton({
    super.key,
    required this.timers,
    required this.recipeId,
    required this.onPressed,
  });

  final KitchenTimers timers;
  final String recipeId;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: timers,
    builder: (context, _) {
      final entries = timers.forRecipe(recipeId);
      if (entries.isEmpty) return const SizedBox.shrink();
      final timer = entries.first;
      final colors = Theme.of(context).colorScheme;
      final done = timer.state == KitchenTimerState.done;
      return _TimerFocusSemantics(
        label: () => done
            ? 'Cook. ${timer.label} timer is done'
            : 'Cook. ${timer.label} timer, ${_spokenDuration(timer.remaining(timers.now))} left',
        button: true,
        onTap: onPressed,
        excludeSemantics: true,
        child: FilledButton.tonalIcon(
          key: const Key('cook-timer-button'),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            backgroundColor: done ? colors.tertiary : colors.primaryContainer,
            foregroundColor: done
                ? colors.onTertiary
                : colors.onPrimaryContainer,
          ),
          onPressed: onPressed,
          icon: const Icon(Symbols.timer, size: 18),
          label: _TimerCountdown(
            timers: timers,
            timer: timer,
            prefix: 'Cook · ',
            style: Theme.of(context).textTheme.labelLarge!.copyWith(
              color: done ? colors.onTertiary : colors.onPrimaryContainer,
            ),
          ),
        ),
      );
    },
  );
}

/// Its words are the original step text, even while a timer is active.
class TimerDurationChip extends StatelessWidget {
  const TimerDurationChip({
    super.key,
    required this.label,
    required this.timers,
    required this.onTap,
    required this.duration,
    this.maximum,
    this.timer,
    this.style,
    this.inlineHeight,
    this.inlineBaseline,
  });

  final String label;
  final KitchenTimers timers;
  final VoidCallback onTap;
  final Duration duration;
  final Duration? maximum;
  final KitchenTimer? timer;
  final TextStyle? style;
  final double? inlineHeight, inlineBaseline;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final done = timer?.state == KitchenTimerState.done;
    final running = timer?.state == KitchenTimerState.running;
    final foreground = done
        ? colors.onTertiary
        : running
        ? colors.onPrimary
        : colors.primary;
    final color = done
        ? colors.tertiary
        : running
        ? colors.primary
        : colors.primary.withValues(
            alpha: colors.brightness == Brightness.dark ? .16 : .12,
          );
    final spokenStart = _spokenDuration(duration)
        .replaceAll('hours', 'hour')
        .replaceAll('minutes', 'minute')
        .replaceAll('seconds', 'second');
    final idleLabel = maximum == null
        ? 'Start a $spokenStart timer'
        : 'Start a $spokenStart timer. The step says ${label.replaceAll('–', ' to ').replaceAll('-', ' to ')}.';
    String semanticLabel() => timer == null
        ? idleLabel
        : done
        ? '${timer!.label} timer is done. Show timers'
        : '${timer!.label} timer, ${_spokenDuration(timer!.remaining(timers.now))} left. Show timers';
    final chip = TimerChipHitTarget(
      child: _TimerFocusSemantics(
        label: semanticLabel,
        button: true,
        onTap: onTap,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: TimerChipVisual(
                color: color,
                child: SizedBox(
                  height: inlineHeight,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: inlineHeight == null ? 2 : 0,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          done ? Symbols.notifications_active : Symbols.timer,
                          size: 16,
                          color: foreground,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              maxLines: 1,
                              softWrap: false,
                              style:
                                  (style ?? DefaultTextStyle.of(context).style)
                                      .copyWith(
                                        color: foreground,
                                        fontWeight: FontWeight.w600,
                                        height: inlineHeight == null ? null : 1,
                                      ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (inlineHeight == null) return chip;
    final overflow = OverflowBox(
      fit: OverflowBoxFit.deferToChild,
      minHeight: 48,
      maxHeight: 48,
      child: chip,
    );
    return SizedBox(
      height: inlineHeight,
      child: TimerInlineBaseline(baseline: inlineBaseline!, child: overflow),
    );
  }
}

Future<void> showTimersSheet(
  BuildContext context,
  KitchenTimers timers, {
  String? currentRecipeId,
  String? currentRecipeName,
  String? focusTimerId,
}) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
  builder: (context) => TimersSheet(
    timers: timers,
    currentRecipeId: currentRecipeId,
    currentRecipeName: currentRecipeName,
    focusTimerId: focusTimerId,
  ),
);

class TimersSheet extends StatefulWidget {
  const TimersSheet({
    super.key,
    required this.timers,
    this.currentRecipeId,
    this.currentRecipeName,
    this.focusTimerId,
  });

  final KitchenTimers timers;
  final String? currentRecipeId;
  final String? currentRecipeName;
  final String? focusTimerId;

  @override
  State<TimersSheet> createState() => _TimersSheetState();
}

class _TimersSheetState extends State<TimersSheet> {
  final _cards = <String, GlobalKey>{};
  bool _focused = false;

  void _focusTimer() {
    if (_focused || widget.focusTimerId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _focused) return;
      final target = _cards[widget.focusTimerId]?.currentContext;
      if (target == null) return;
      _focused = true;
      Scrollable.ensureVisible(target, alignment: .12);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.timers,
    builder: (context, _) {
      final timers = widget.timers;
      final entries = timers.timers;
      _focusTimer();
      final colors = Theme.of(context).colorScheme;
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .86,
          maxWidth: 560,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            key: const Key('timers-sheet-scroll'),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text('Timers', style: FaceliftTokens.sheetTitle(context)),
                    FilledButton.tonalIcon(
                      key: const Key('timers-sheet-add'),
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.primaryContainer,
                        foregroundColor: colors.onPrimaryContainer,
                      ),
                      onPressed: () => showNewTimer(
                        context,
                        timers,
                        recipeId:
                            widget.currentRecipeId ??
                            (entries.isEmpty ? '' : entries.first.recipeId),
                        recipeName:
                            widget.currentRecipeName ??
                            (entries.isEmpty ? '' : entries.first.recipeName),
                      ),
                      icon: const Icon(Symbols.add, size: 20),
                      label: const Text('Add a timer'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (!timers.isWindows && !timers.notificationsAllowed) ...[
                  _TimerPermissionBanner(
                    key: const Key('timer-notifications-banner'),
                    text: 'Notifications are off for cookdex, so timers only ring while cookdex is open.',
                    action: 'Turn on notifications',
                    icon: Symbols.notifications_off,
                    onPressed: () => _timerAction(
                      context,
                      timers.openNotificationSettings,
                      failure: 'Could not open notification settings.',
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (!timers.isWindows && !timers.alarmsAllowed) ...[
                  _TimerPermissionBanner(
                    key: const Key('timer-alarms-banner'),
                    text: 'Alarms are off for cookdex, so timers only ring while cookdex is open.',
                    action: 'Turn on alarms',
                    icon: Symbols.alarm_off,
                    onPressed: () => _timerAction(
                      context,
                      timers.openAlarmSettings,
                      failure: 'Could not open alarm settings.',
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                for (final timer in entries) ...[
                  _TimerCard(
                    key: _cards.putIfAbsent(timer.id, GlobalKey.new),
                    timers: timers,
                    timer: timer,
                    currentRecipeId: widget.currentRecipeId,
                  ),
                  const SizedBox(height: 12),
                ],
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    timers.isWindows
                        ? 'Timers keep going when you leave Cook mode. They stop when cookdex closes.'
                        : 'Timers keep going when you leave Cook mode or close cookdex.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _TimerPermissionBanner extends StatelessWidget {
  const _TimerPermissionBanner({
    super.key,
    required this.text,
    required this.action,
    required this.icon,
    required this.onPressed,
  });
  final String text;
  final String action;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.tertiaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Icon(icon, color: colors.onTertiaryContainer),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    style: TextStyle(color: colors.onTertiaryContainer),
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: colors.onTertiaryContainer,
                      padding: EdgeInsets.zero,
                      alignment: Alignment.centerLeft,
                    ),
                    onPressed: onPressed,
                    child: Text(action),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimerCard extends StatelessWidget {
  const _TimerCard({
    super.key,
    required this.timers,
    required this.timer,
    this.currentRecipeId,
  });
  final KitchenTimers timers;
  final KitchenTimer timer;
  final String? currentRecipeId;

  Future<void> _cancel(BuildContext context) async {
    final feedback = _feedbackFor(context);
    final theme = Theme.of(context);
    try {
      final removed = await timers.cancel(timer.id);
      if (removed == null) return;
      feedback.show(
        '${removed.label} canceled',
        theme: theme,
        onUndo: () async {
          try {
            final restored = await timers.undo(removed);
            if (!restored) {
              feedback.show(_timerLimitMessage, theme: theme);
            }
          } catch (_) {
            feedback.show('Could not restore timer.', theme: theme);
          }
        },
      );
    } catch (_) {
      if (context.mounted) {
        _showTimerFeedback(context, 'Could not cancel timer.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final done = timer.state == KitchenTimerState.done;
    final paused = timer.state == KitchenTimerState.paused;
    final foreground = done
        ? colors.tertiary
        : paused
        ? colors.onSurfaceVariant
        : colors.onSurface;
    final countdownStyle = theme.textTheme.displaySmall!.copyWith(
      fontSize: 40,
      color: foreground,
      height: 1.15,
    );
    final buttonStyle = FilledButton.styleFrom(
      backgroundColor: colors.surfaceContainerHighest,
      foregroundColor: colors.primary,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    );
    final actions = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        if (done)
          FilledButton(
            key: ValueKey('timer-stop-${timer.id}'),
            style: buttonStyle.copyWith(
              backgroundColor: WidgetStatePropertyAll(colors.tertiary),
              foregroundColor: WidgetStatePropertyAll(colors.onTertiary),
            ),
            onPressed: () => _timerAction(context, () => timers.stop(timer.id)),
            child: const Text('Stop'),
          )
        else
          IconButton.filledTonal(
            key: ValueKey('timer-pause-${timer.id}'),
            tooltip: paused ? 'Resume' : 'Pause',
            style: IconButton.styleFrom(
              backgroundColor: colors.surfaceContainerHighest,
              foregroundColor: colors.onSurface,
            ),
            onPressed: () => _timerAction(
              context,
              () => paused ? timers.resume(timer.id) : timers.pause(timer.id),
            ),
            icon: Icon(paused ? Symbols.play_arrow : Symbols.pause),
          ),
        FilledButton.tonal(
          key: ValueKey('timer-add-minute-${timer.id}'),
          style: buttonStyle,
          onPressed: () => _timerAction(
            context,
            () => timers.addTime(timer.id, const Duration(minutes: 1)),
          ),
          child: const Text('+1 min'),
        ),
        IconButton(
          key: ValueKey('timer-cancel-${timer.id}'),
          tooltip: 'Cancel',
          style: IconButton.styleFrom(foregroundColor: colors.onSurfaceVariant),
          onPressed: () => _cancel(context),
          icon: const Icon(Symbols.close),
        ),
      ],
    );
    return Material(
      key: ValueKey('timer-card-${timer.id}'),
      color: colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(timer.label, style: theme.textTheme.titleMedium),
            const SizedBox(height: 2),
            Text(
              timerSubtitle(timer, currentRecipeId: currentRecipeId),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final sample = done
                    ? 'Done'
                    : timer.length.inHours > 0
                    ? '88:88:88'
                    : '88:88';
                final painter = TextPainter(
                  text: TextSpan(text: sample, style: countdownStyle),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                )..layout();
                final countdownWidth = painter.width.ceilToDouble();
                painter.dispose();
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                final actionWidth = done ? 200 * scale : 184 * scale;
                final countdown = _TimerFocusSemantics(
                  label: () => done
                      ? '${timer.label} timer is done'
                      : '${timer.label} timer${paused ? ', paused' : ''}, ${_spokenDuration(timer.remaining(timers.now))} left',
                  child: _TimerCountdown(
                    timers: timers,
                    timer: timer,
                    style: countdownStyle,
                  ),
                );
                if (countdownWidth + actionWidth + 8 <= constraints.maxWidth) {
                  return Row(
                    children: [
                      countdown,
                      const SizedBox(width: 8),
                      Expanded(child: actions),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [countdown, const SizedBox(height: 6), actions],
                );
              },
            ),
            const SizedBox(height: 12),
            _TimerProgress(
              timers: timers,
              timer: timer,
              color: done
                  ? colors.tertiary
                  : paused
                  ? colors.onSurfaceVariant
                  : colors.primary,
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showNewTimer(
  BuildContext context,
  KitchenTimers timers, {
  required String recipeId,
  required String recipeName,
}) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
  builder: (context) =>
      NewTimerSheet(timers: timers, recipeId: recipeId, recipeName: recipeName),
);

class NewTimerSheet extends StatefulWidget {
  const NewTimerSheet({
    super.key,
    required this.timers,
    required this.recipeId,
    required this.recipeName,
    this.initialDigits = '',
  });
  final KitchenTimers timers;
  final String recipeId;
  final String recipeName;
  final String initialDigits;

  @override
  State<NewTimerSheet> createState() => _NewTimerSheetState();
}

class _NewTimerSheetState extends State<NewTimerSheet> {
  final _name = TextEditingController();
  late String _digits = widget.initialDigits.replaceAll(RegExp(r'\D'), '');
  bool _starting = false;

  Duration get _duration {
    final digits = _digits.padLeft(6, '0');
    return Duration(
      hours: int.parse(digits.substring(0, 2)),
      minutes: int.parse(digits.substring(2, 4)),
      seconds: int.parse(digits.substring(4, 6)),
    );
  }

  @override
  void initState() {
    super.initState();
    if (_digits.length > 6) _digits = _digits.substring(0, 6);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _type(String digits) {
    if (_starting || _digits.length + digits.length > 6) return;
    setState(() => _digits += digits);
  }

  Future<void> _start() async {
    if (_starting ||
        _duration <= Duration.zero ||
        _duration > const Duration(hours: 24)) {
      return;
    }
    setState(() => _starting = true);
    try {
      final timer = await widget.timers.start(
        length: _duration,
        recipeId: widget.recipeId,
        recipeName: widget.recipeName,
        label: _name.text,
      );
      if (!mounted) return;
      if (timer == null) {
        _showTimerFeedback(context, _timerLimitMessage);
        setState(() => _starting = false);
        return;
      }
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() => _starting = false);
        _showTimerFeedback(context, 'Could not start timer.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final duration = _duration;
    final tooLong = duration > const Duration(hours: 24);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final digits = _digits.padLeft(6, '0');
    final blank = 6 - _digits.length;
    final digitStyle = theme.textTheme.displayMedium!.copyWith(
      fontSize: 48,
      fontFeatures: _tabularFigures,
      fontWeight: FontWeight.w400,
    );
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 560,
        maxHeight: MediaQuery.sizeOf(context).height * .9,
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  key: const Key('new-timer-scroll'),
                  padding: EdgeInsets.only(
                    bottom: keyboard > 0 ? keyboard + 16 : 0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'New timer',
                        style: FaceliftTokens.sheetTitle(context),
                      ),
                      const SizedBox(height: 20),
                      Semantics(
                        key: const Key('new-timer-display'),
                        label:
                            '${int.parse(digits.substring(0, 2))} hours, ${int.parse(digits.substring(2, 4))} minutes, ${int.parse(digits.substring(4, 6))} seconds',
                        excludeSemantics: true,
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 12,
                          children: [
                            for (var group = 0; group < 3; group++)
                              Text.rich(
                                TextSpan(
                                  children: [
                                    for (
                                      var digit = group * 2;
                                      digit < group * 2 + 2;
                                      digit++
                                    )
                                      TextSpan(
                                        text: digits[digit],
                                        style: digitStyle.copyWith(
                                          color: digit < blank
                                              ? colors.onSurfaceVariant
                                                    .withValues(alpha: .5)
                                              : colors.onSurface,
                                        ),
                                      ),
                                    TextSpan(
                                      text: ['h', 'm', 's'][group],
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (tooLong)
                        Text(
                          'Up to 24 hours',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.error),
                        ),
                      const SizedBox(height: 16),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final minutes in [1, 5, 10, 15, 30])
                            OutlinedButton(
                              key: ValueKey('timer-preset-$minutes'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                backgroundColor:
                                    duration == Duration(minutes: minutes)
                                    ? colors.primaryContainer
                                    : null,
                                foregroundColor:
                                    duration == Duration(minutes: minutes)
                                    ? colors.onPrimaryContainer
                                    : colors.onSurfaceVariant,
                                side: duration == Duration(minutes: minutes)
                                    ? BorderSide.none
                                    : null,
                              ),
                              onPressed: _starting
                                  ? null
                                  : () => setState(
                                      () => _digits = '${minutes}00',
                                    ),
                              child: Text('$minutes min'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      for (final row in [
                        ['1', '2', '3'],
                        ['4', '5', '6'],
                        ['7', '8', '9'],
                        ['00', '0', 'backspace'],
                      ]) ...[
                        Row(
                          children: [
                            for (final (index, digit) in row.indexed) ...[
                              if (index > 0) const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton.tonal(
                                  key: ValueKey('timer-key-$digit'),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(48, 56),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 4,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    backgroundColor:
                                        colors.surfaceContainerHigh,
                                    foregroundColor: colors.onSurface,
                                    textStyle: theme.textTheme.headlineMedium,
                                  ),
                                  onPressed: _starting
                                      ? null
                                      : () {
                                          if (digit == 'backspace') {
                                            if (_digits.isNotEmpty) {
                                              setState(
                                                () =>
                                                    _digits = _digits.substring(
                                                      0,
                                                      _digits.length - 1,
                                                    ),
                                              );
                                            }
                                          } else {
                                            _type(digit);
                                          }
                                        },
                                  child: digit == 'backspace'
                                      ? const Tooltip(
                                          message: 'Backspace',
                                          child: Icon(
                                            Symbols.backspace,
                                            semanticLabel: 'Backspace',
                                          ),
                                        )
                                      : Text(digit),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('new-timer-name'),
                        controller: _name,
                        enabled: !_starting,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.done,
                        scrollPadding: EdgeInsets.only(bottom: keyboard + 24),
                        decoration: const InputDecoration(
                          labelText: 'Name (optional)',
                          hintText: 'Timer',
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                        ),
                        onSubmitted: (_) => FocusScope.of(context).unfocus(),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const Key('new-timer-start'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
                onPressed: _starting || duration == Duration.zero || tooLong
                    ? null
                    : _start,
                icon: const Icon(Symbols.timer),
                label: const Text('Start'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The app's alert queue owns this dialog's route, including native actions.
class TimerDoneDialog extends StatefulWidget {
  const TimerDoneDialog({
    super.key,
    required this.timers,
    required this.timer,
    this.currentRecipeId,
    this.onHandled,
  });
  final KitchenTimers timers;
  final KitchenTimer timer;
  final String? currentRecipeId;
  final VoidCallback? onHandled;

  @override
  State<TimerDoneDialog> createState() => _TimerDoneDialogState();
}

class _TimerDoneDialogState extends State<TimerDoneDialog> {
  bool _busy = false;

  Future<void> _handle(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) widget.onHandled?.call();
    } catch (_) {
      if (mounted) {
        _showTimerFeedback(context, 'Could not update timer.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final timer = widget.timer;
    final remainder = timer.rangeRemainder;
    return Dialog(
      key: const Key('timer-done-dialog'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 88,
                  height: 88,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: colors.tertiary.withValues(alpha: .35),
                      width: 2,
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.tertiaryContainer,
                    ),
                    child: Icon(
                      Symbols.notifications_active,
                      size: 34,
                      color: colors.onTertiaryContainer,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                namesRoute: true,
                child: Text(
                  '${timer.label} is done',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                timerSubtitle(timer, currentRecipeId: widget.currentRecipeId),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              LayoutBuilder(
                builder: (context, constraints) {
                  final extensions = [
                    const Duration(minutes: 1),
                    if (remainder != null &&
                        remainder > Duration.zero &&
                        remainder != const Duration(minutes: 1))
                      remainder,
                  ];
                  final stacked =
                      MediaQuery.textScalerOf(context).scale(16) > 24 ||
                      constraints.maxWidth < 230;
                  final children = [
                    for (final duration in extensions)
                      FilledButton.tonal(
                        key: ValueKey('timer-done-add-${duration.inSeconds}'),
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.surfaceContainerHighest,
                          foregroundColor: colors.primary,
                          minimumSize: const Size(48, 56),
                        ),
                        onPressed: _busy
                            ? null
                            : () => _handle(
                                () => widget.timers.addTime(timer.id, duration),
                              ),
                        child: Text(_extensionLabel(duration)),
                      ),
                  ];
                  if (stacked) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (index, child) in children.indexed) ...[
                          if (index > 0) const SizedBox(height: 8),
                          child,
                        ],
                      ],
                    );
                  }
                  return Row(
                    children: [
                      for (final (index, child) in children.indexed) ...[
                        if (index > 0) const SizedBox(width: 12),
                        Expanded(child: child),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('timer-done-stop'),
                style: FilledButton.styleFrom(
                  backgroundColor: colors.tertiary,
                  foregroundColor: colors.onTertiary,
                  minimumSize: const Size(48, 60),
                  textStyle: theme.textTheme.titleMedium,
                ),
                onPressed: _busy
                    ? null
                    : () => _handle(() => widget.timers.stop(timer.id)),
                child: const Text('Stop'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<bool> showWindowsTimerCloseDialog(
  BuildContext context,
  int count,
) async =>
    await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (context) => AlertDialog(
        title: const Text('Close cookdex?'),
        content: Text(
          count == 1
              ? '1 timer is running and will stop.'
              : '$count timers are running and will stop.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep open'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Close'),
          ),
        ],
      ),
    ) ??
    false;
