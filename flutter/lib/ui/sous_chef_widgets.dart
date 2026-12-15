import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../sous_chef_protocol.dart';
import 'facelift_tokens.dart';

/// The same small mark is used by the recipe menu and the chat entry points.
class SousChefIcon extends StatelessWidget {
  const SousChefIcon({super.key, this.size = 24});
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final theme = IconTheme.of(context);
    final opacity = theme.opacity ?? 1;
    final outline = theme.color ?? colors.onSurface;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _SousChefIconPainter(
          outline.withValues(alpha: outline.a * opacity),
          colors.tertiary.withValues(alpha: colors.tertiary.a * opacity),
        ),
      ),
    );
  }
}

class _SousChefIconPainter extends CustomPainter {
  const _SousChefIconPainter(this.outline, this.gold);
  final Color outline, gold;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    // Material-sized outline with rounded body corners and a lower-left tail.
    final bubble = Path()
      ..moveTo(6, 3)
      ..lineTo(18, 3)
      ..quadraticBezierTo(21, 3, 21, 6)
      ..lineTo(21, 15)
      ..quadraticBezierTo(21, 18, 18, 18)
      ..lineTo(7, 18)
      ..lineTo(3, 21)
      ..lineTo(3, 6)
      ..quadraticBezierTo(3, 3, 6, 3)
      ..close();
    canvas.drawPath(
      bubble,
      Paint()
        ..color = outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
    // One solid four-point sparkle, matching the reply label's main sparkle.
    final sparkle = Path()
      ..moveTo(12, 6.5)
      ..lineTo(13.1, 9.4)
      ..lineTo(16, 10.5)
      ..lineTo(13.1, 11.6)
      ..lineTo(12, 14.5)
      ..lineTo(10.9, 11.6)
      ..lineTo(8, 10.5)
      ..lineTo(10.9, 9.4)
      ..close();
    canvas.drawPath(sparkle, Paint()..color = gold);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SousChefIconPainter oldDelegate) =>
      outline != oldDelegate.outline || gold != oldDelegate.gold;
}

/// Deliberately supports only the reply's bold, italics and bullet lists.
/// Model text is never interpreted as HTML, links, or executable content.
class SousChefReplyText extends StatelessWidget {
  const SousChefReplyText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;

  static List<InlineSpan> _spans(String text) {
    final spans = <InlineSpan>[];
    var start = 0;
    for (final match in RegExp(
      r'\*\*(.+?)\*\*|(?<!\*)\*([^*]+?)\*(?!\*)',
    ).allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(1) ?? match.group(2),
          style: match.group(1) != null
              ? const TextStyle(fontWeight: FontWeight.w700)
              : const TextStyle(fontStyle: FontStyle.italic),
        ),
      );
      start = match.end;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final effective =
        style ?? Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5);
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, line) in lines.indexed)
          if (line.trim().isEmpty)
            const SizedBox(height: 10)
          else
            Padding(
              padding: EdgeInsets.only(
                bottom: index == lines.length - 1 ? 0 : 4,
              ),
              child: Builder(
                builder: (context) {
                  final bullet = RegExp(r'^\s*[-*•]\s+').firstMatch(line);
                  final content = Text.rich(
                    TextSpan(
                      children: _spans(
                        bullet == null ? line : line.substring(bullet.end),
                      ),
                    ),
                    style: effective,
                  );
                  if (bullet == null) return content;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('•  ', style: effective),
                      Expanded(child: content),
                    ],
                  );
                },
              ),
            ),
      ],
    );
  }
}

/// A split proposal pill, or the toolbar's icon-only version of its choices.
class SousChefRecipeChoices extends StatefulWidget {
  const SousChefRecipeChoices({
    super.key,
    required this.originalTitle,
    required this.onSelected,
    this.proposal,
    this.enabled = true,
    this.iconOnly = false,
  });
  final String originalTitle;
  final ValueChanged<SousChefMake> onSelected;
  final SousChefProposal? proposal;
  final bool enabled, iconOnly;

  @override
  State<SousChefRecipeChoices> createState() => _SousChefRecipeChoicesState();
}

class _SousChefRecipeChoicesState extends State<SousChefRecipeChoices> {
  final _menu = MenuController();

  void _toggle() => _menu.isOpen ? _menu.close() : _menu.open();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final proposal = widget.proposal;
    final width = math.min(360.0, MediaQuery.sizeOf(context).width - 32);
    Widget choice(
      SousChefMake make,
      String title,
      String subtitle,
      IconData icon,
    ) => MenuItemButton(
      onPressed: widget.enabled ? () => widget.onSelected(make) : null,
      leadingIcon: Icon(
        icon,
        color: make == SousChefMake.newRecipe ? colors.tertiary : null,
      ),
      trailingIcon: proposal?.make == make && !widget.iconOnly
          ? Icon(Symbols.check, color: colors.primary)
          : const SizedBox(width: 24),
      child: SizedBox(
        width: math.max(80, width - 112),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
    return MenuAnchor(
      controller: _menu,
      consumeOutsideTap: true,
      style: MenuStyle(
        maximumSize: WidgetStatePropertyAll(Size(width, double.infinity)),
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHighest),
      ),
      menuChildren: [
        if (proposal != null && !widget.iconOnly)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SizedBox(
              width: math.max(80, width - 32),
              child: Text(
                proposal.make == SousChefMake.newRecipe
                    ? 'Sous Chef suggests a new recipe'
                    : 'Sous Chef suggests updating this recipe',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
          ),
        choice(
          SousChefMake.newRecipe,
          'New recipe',
          proposal?.suggestedTitle ?? 'A separate recipe',
          Symbols.auto_awesome,
        ),
        choice(
          SousChefMake.update,
          'Update this recipe',
          'Changes ${widget.originalTitle} after review',
          Symbols.edit_document,
        ),
      ],
      builder: (context, controller, child) {
        if (widget.iconOnly) {
          return IconButton(
            tooltip: 'Make it a recipe',
            onPressed: widget.enabled ? _toggle : null,
            icon: const Icon(Symbols.note_add),
          );
        }
        final make = proposal?.make ?? SousChefMake.newRecipe;
        final ink = widget.enabled
            ? colors.onTertiary
            : colors.onSurface.withValues(alpha: .38);
        return Material(
          color: widget.enabled
              ? colors.tertiary
              : colors.onSurface.withValues(alpha: .12),
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: InkWell(
                  onTap: widget.enabled ? () => widget.onSelected(make) : null,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Symbols.auto_awesome,
                              size: 20,
                              color: ink,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              proposal?.label(widget.originalTitle) ??
                                  'Make it a recipe',
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(color: ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Container(width: 1, height: 24, color: ink.withValues(alpha: .3)),
              IconButton(
                tooltip: 'More choices',
                onPressed: widget.enabled ? _toggle : null,
                icon: Icon(Symbols.expand_more, color: ink),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Sheet body only: its caller owns the build and route cancellation lifecycle.
class SousChefBuildSheet extends StatelessWidget {
  const SousChefBuildSheet({
    super.key,
    required this.sourceTitle,
    required this.make,
    required this.onCancel,
    this.targetTitle,
    this.changes = const [],
  });
  final String sourceTitle;
  final String? targetTitle;
  final SousChefMake make;
  final List<String> changes;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final title = make == SousChefMake.update
        ? 'Updating $sourceTitle…'
        : targetTitle == null || targetTitle!.trim().isEmpty
        ? 'Writing your recipe…'
        : 'Writing $targetTitle…';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const ExcludeSemantics(
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(title, style: FaceliftTokens.sheetTitle(context)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Starting from $sourceTitle and applying what you agreed on:',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        if (changes.isNotEmpty) ...[
          const SizedBox(height: 16),
          SousChefReplyText(changes.map((line) => '• $line').join('\n')),
        ],
        const SizedBox(height: 24),
        OutlinedButton(onPressed: onCancel, child: const Text('Cancel')),
      ],
    );
  }
}

class SousChefThinking extends StatefulWidget {
  const SousChefThinking({super.key});

  @override
  State<SousChefThinking> createState() => _SousChefThinkingState();
}

class _SousChefThinkingState extends State<SousChefThinking>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
      _pulse.value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Sous Chef is thinking',
    child: ExcludeSemantics(
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (_, _) => Opacity(
            opacity: .35 + .65 * _pulse.value,
            child: Container(
              width: 48,
              height: 4,
              margin: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.tertiary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
