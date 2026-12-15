import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../local_preferences.dart';
import '../sous_chef_controller.dart';
import '../sous_chef_protocol.dart';
import 'components.dart';
import 'feedback.dart';
import 'page_headings.dart';
import 'pixel_scroll.dart';
import 'sous_chef_widgets.dart';

export 'sous_chef_widgets.dart' show SousChefBuildSheet, SousChefIcon;

typedef SousChefBuildAction = FutureOr<void> Function(
  BuildContext context,
  SousChefMake make, {
  SousChefProposal? proposal,
});

class SousChefScreen extends StatefulWidget {
  const SousChefScreen({
    super.key,
    required this.session,
    required this.preferences,
    required this.onPhotos,
    required this.onSettings,
    required this.onBuild,
    this.onPastePhotos,
  });
  final SousChefSession session;
  final LocalPreferences preferences;
  final FutureOr<void> Function(BuildContext) onPhotos, onSettings;
  final SousChefBuildAction onBuild;

  /// True means an image was consumed; false keeps normal text paste available.
  final Future<bool> Function()? onPastePhotos;

  @override
  State<SousChefScreen> createState() => _SousChefScreenState();
}

class _SousChefScreenState extends State<SousChefScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = PixelScrollController();
  final _streaming = <String>{};
  bool _following = true,
      _jump = false,
      _scheduled = false,
      _openingBuild = false;
  SousChefSession get session => widget.session;
  bool get _windows => Theme.of(context).platform == TargetPlatform.windows;

  @override
  void initState() {
    super.initState();
    _input.text = session.composerText;
    _streaming.addAll(
      session.messages.where((m) => m.streaming).map((m) => m.id),
    );
    session.addListener(_changed);
    widget.preferences.addListener(_preferencesChanged);
    _scroll.addListener(_scrollChanged);
    _scheduleScroll();
  }

  @override
  void didUpdateWidget(SousChefScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != session) {
      oldWidget.session.removeListener(_changed);
      session.addListener(_changed);
      _streaming.clear();
      _following = true;
      _changed();
    }
    if (oldWidget.preferences != widget.preferences) {
      oldWidget.preferences.removeListener(_preferencesChanged);
      widget.preferences.addListener(_preferencesChanged);
    }
  }

  void _preferencesChanged() {
    if (mounted) setState(() {});
  }

  void _changed() {
    if (!mounted) return;
    if (_input.text != session.composerText) {
      _input.value = TextEditingValue(
        text: session.composerText,
        selection: TextSelection.collapsed(offset: session.composerText.length),
      );
    }
    var completed = false;
    for (final message in session.messages) {
      if (message.streaming) {
        _streaming.add(message.id);
      } else if (_streaming.remove(message.id) &&
          !message.stopped &&
          message.text.isNotEmpty) {
        completed = true;
      }
    }
    setState(() {});
    _scheduleScroll();
    if (completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(
            SemanticsService.sendAnnouncement(
              View.of(context),
              'Sous Chef replied',
              Directionality.of(context),
            ),
          );
        }
      });
    }
  }

  void _scrollChanged() {
    if (!mounted || !_scroll.hasClients) return;
    final show = !_following && _scroll.position.extentAfter > 64;
    if (_jump != show) setState(() => _jump = show);
  }

  void _scheduleScroll() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || !_scroll.hasClients) return;
      if (_following) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      _scrollChanged();
    });
  }

  bool _onScroll(UserScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification.direction == ScrollDirection.forward) _following = false;
    if (notification.direction == ScrollDirection.reverse &&
        _scroll.position.extentAfter < 64) {
      _following = true;
    }
    _scrollChanged();
    return false;
  }

  void _latest() {
    _following = true;
    setState(() => _jump = false);
    _scheduleScroll();
  }

  void _send() {
    if (session.busy) return;
    _following = true;
    unawaited(session.send());
  }

  void _starter(String value) {
    session.setComposerText(value);
    _input.selection = TextSelection.collapsed(offset: value.length);
    _focus.requestFocus();
  }

  Future<void> _paste() async {
    final consumed = await widget.onPastePhotos?.call() ?? false;
    if (!mounted || consumed) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || data?.text == null) return;
    final selection = _input.selection;
    final start = selection.isValid ? selection.start : _input.text.length;
    final end = selection.isValid ? selection.end : start;
    final text = _input.text.replaceRange(start, end, data!.text!);
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + data.text!.length),
    );
    session.setComposerText(text);
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (!_windows || event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (event.logicalKey == LogicalKeyboardKey.enter &&
        !keys.isShiftPressed &&
        !keys.isControlPressed &&
        !keys.isAltPressed) {
      if (_input.value.composing.isValid &&
          !_input.value.composing.isCollapsed) {
        return KeyEventResult.ignored;
      }
      _send();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _copy(String text, String confirmation) async {
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showFeedback(context, confirmation);
  }

  Future<void> _newChat() async {
    final confirmed = await confirmCookdex(
      context,
      title: 'Start a new chat?',
      action: 'New chat',
      content: Text(
        'This clears the conversation about ${session.recipeTitle}.',
      ),
    );
    if (!mounted || !confirmed) return;
    _streaming.clear();
    _following = true;
    session.clear();
  }

  Future<void> _buildRecipe(
    SousChefMake make, {
    SousChefProposal? proposal,
  }) async {
    if (_openingBuild || session.busy) return;
    _focus.unfocus();
    setState(() => _openingBuild = true);
    try {
      await widget.onBuild(context, make, proposal: proposal);
    } finally {
      if (mounted) setState(() => _openingBuild = false);
    }
  }

  @override
  void dispose() {
    session.removeListener(_changed);
    widget.preferences.removeListener(_preferencesChanged);
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Widget _empty(double availableHeight) {
    final colors = Theme.of(context).colorScheme;
    const starters = [
      ('Make it…', 'Make it '),
      ('Swap an ingredient', 'What can I use instead of '),
      ('Make ahead', 'Can I make this ahead? '),
      ("Something's off", "Something's off: "),
      ('Explain a step', 'Explain step '),
    ];
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: math.max(0, availableHeight - 32)),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: colors.surfaceContainerHighest,
            child: Icon(Symbols.auto_awesome, size: 28, color: colors.tertiary),
          ),
          const SizedBox(height: 20),
          Text(
            'Ask anything about ${session.recipeTitle}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            'Swaps, timing, storage, or what went wrong. Photos welcome.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (label, value) in starters)
                ActionChip(
                  label: Text(label),
                  onPressed: () => _starter(value),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _photo(
    SousChefPhoto photo, {
    required double width,
    required double height,
  }) => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: Image.memory(
      photo.bytes,
      width: width,
      height: height,
      fit: BoxFit.cover,
      semanticLabel: 'Attached photo',
      errorBuilder: (_, _, _) => SizedBox(
        width: width,
        height: height,
        child: const Center(child: Icon(Symbols.image_not_supported)),
      ),
    ),
  );

  Widget _message(SousChefMessage message, {required bool proposalVisible}) {
    final colors = Theme.of(context).colorScheme;
    final isCook = message.role == SousChefRole.cook;
    final text = message.text;
    final content = isCook
        ? LayoutBuilder(
            builder: (context, constraints) => Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .88,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (message.photos.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          alignment: WrapAlignment.end,
                          children: [
                            for (final photo in message.photos)
                              _photo(
                                photo,
                                width: math.min(
                                  200,
                                  constraints.maxWidth * .72,
                                ),
                                height: 150,
                              ),
                          ],
                        ),
                      ),
                    if (text.isNotEmpty)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(18),
                            topRight: Radius.circular(18),
                            bottomLeft: Radius.circular(18),
                            bottomRight: Radius.circular(6),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Text(
                            text,
                            style: Theme.of(context).textTheme.bodyLarge
                                ?.copyWith(height: 1.5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Symbols.auto_awesome, size: 16, color: colors.tertiary),
                  const SizedBox(width: 6),
                  Text(
                    'Sous Chef',
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (text.isNotEmpty) SousChefReplyText(text),
              if (message.streaming && text.isEmpty) const SousChefThinking(),
              if (message.stopped)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Stopped',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
              if (proposalVisible &&
                  message.proposal != null &&
                  !message.streaming)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SousChefRecipeChoices(
                      originalTitle: session.recipeTitle,
                      proposal: message.proposal,
                      enabled: !session.busy && !_openingBuild,
                      onSelected: (make) =>
                          _buildRecipe(make, proposal: message.proposal),
                    ),
                  ),
                ),
            ],
          );
    return Padding(
      key: ValueKey('message-${message.id}'),
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: text.isEmpty
                ? null
                : () => _copy(text, 'Message copied'),
            onSecondaryTap: text.isEmpty
                ? null
                : () => _copy(text, 'Message copied'),
            child: content,
          ),
          if (message.error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(error, style: TextStyle(color: colors.error)),
                  ),
                  TextButton(
                    onPressed: session.busy
                        ? null
                        : () {
                            _following = true;
                            unawaited(session.retry(message.id));
                          },
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _composer(double side, {required double availableHeight}) {
    final colors = Theme.of(context).colorScheme;
    final notes = widget.preferences.sousChef.kitchenNotes.trim().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(side - 4, 0, side - 4, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (session.messages.isEmpty && notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 8, right: 4),
              child: Row(
                children: [
                  Icon(
                    Symbols.skillet,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Kitchen notes on: $notes',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ),
                  TextButton(
                    onPressed: () => widget.onSettings(context),
                    child: const Text('Edit'),
                  ),
                ],
              ),
            ),
          if (session.pendingPhotos.isNotEmpty)
            SizedBox(
              height: availableHeight < 360 ? 76 : 100,
              child: PixelSingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final photo in session.pendingPhotos)
                      SizedBox(
                        width: 94,
                        child: Stack(
                          children: [
                            Positioned(
                              left: 6,
                              bottom: 8,
                              child: _photo(
                                photo,
                                width: 76,
                                height: availableHeight < 360 ? 56 : 76,
                              ),
                            ),
                            Positioned(
                              right: 0,
                              top: 0,
                              child: IconButton.filledTonal(
                                tooltip: 'Remove photo',
                                onPressed: () => session.removePhoto(photo.id),
                                icon: const Icon(Symbols.close, size: 20),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          TextFieldTapRegion(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton.filledTonal(
                  tooltip: 'Add photos',
                  onPressed: () => widget.onPhotos(context),
                  icon: const Icon(Symbols.image),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Actions(
                    actions: {
                      if (_windows && widget.onPastePhotos != null)
                        PasteTextIntent: CallbackAction<PasteTextIntent>(
                          onInvoke: (_) {
                            unawaited(_paste());
                            return null;
                          },
                        ),
                    },
                    child: Focus(
                      onKeyEvent: _key,
                      child: TextField(
                        key: const ValueKey('sous-chef-composer'),
                        controller: _input,
                        focusNode: _focus,
                        minLines: 1,
                        maxLines: availableHeight < 360
                            ? 1
                            : availableHeight < 500
                            ? 3
                            : 5,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: session.setComposerText,
                        onTapOutside: (_) => _focus.unfocus(),
                        decoration: InputDecoration(
                          hintText: 'Ask about this recipe',
                          hintMaxLines: 2,
                          filled: true,
                          fillColor: colors.surfaceContainerHigh,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(28),
                            borderSide: BorderSide(color: colors.primary),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: session.busy ? 'Stop' : 'Send',
                  onPressed: session.busy
                      ? session.stop
                      : session.composerText.trim().isNotEmpty ||
                            session.pendingPhotos.isNotEmpty
                      ? _send
                      : null,
                  icon: Icon(
                    session.busy ? Symbols.stop : Symbols.arrow_upward,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final latestProposal = session.messages
        .where((m) => m.proposal != null)
        .lastOrNull;
    final bar = pageHeadingBar(
      context,
      title: 'Sous Chef',
      leading: const BackButton(),
      actions: [
        SousChefRecipeChoices(
          originalTitle: session.recipeTitle,
          proposal: latestProposal?.proposal,
          iconOnly: true,
          enabled: session.hasReply && !session.busy && !_openingBuild,
          onSelected: (make) =>
              _buildRecipe(make, proposal: latestProposal?.proposal),
        ),
        PopupMenuButton<String>(
          tooltip: 'More options',
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'new', child: Text('New chat')),
            PopupMenuItem(
              value: 'copy',
              enabled: session.copyText.isNotEmpty,
              child: const Text('Copy conversation'),
            ),
          ],
          onSelected: (choice) {
            if (choice == 'new') {
              unawaited(_newChat());
            } else {
              unawaited(_copy(session.copyText, 'Conversation copied'));
            }
          },
        ),
      ],
    );
    final scale = session.scaleHalfSteps.isEven
        ? '${session.scaleHalfSteps ~/ 2}'
        : '${session.scaleHalfSteps / 2}';
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: bar.preferredSize,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: math.max(0, (width - 752) / 2),
          ),
          child: bar,
        ),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = math.max(16.0, (constraints.maxWidth - 720) / 2);
            return Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 8, side, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Symbols.menu_book,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${session.recipeTitle} · $scale×${session.stepIndex == null ? '' : ' · Step ${session.stepIndex! + 1}'}',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      LayoutBuilder(
                        builder: (context, viewport) =>
                            NotificationListener<ScrollMetricsNotification>(
                              onNotification: (_) {
                                _scheduleScroll();
                                return false;
                              },
                              child:
                                  NotificationListener<UserScrollNotification>(
                                    onNotification: _onScroll,
                                    child: PixelSingleChildScrollView(
                                      controller: _scroll,
                                      padding: EdgeInsets.fromLTRB(
                                        side,
                                        16,
                                        side,
                                        16,
                                      ),
                                      keyboardDismissBehavior:
                                          ScrollViewKeyboardDismissBehavior
                                              .onDrag,
                                      child: session.messages.isEmpty
                                          ? _empty(viewport.maxHeight)
                                          : Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                for (final message
                                                    in session.messages)
                                                  _message(
                                                    message,
                                                    proposalVisible: identical(
                                                      message,
                                                      latestProposal,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                    ),
                                  ),
                            ),
                      ),
                      if (_jump)
                        Positioned(
                          left: side,
                          right: side,
                          bottom: 8,
                          child: Center(
                            child: FilledButton.tonalIcon(
                              onPressed: _latest,
                              icon: const Icon(
                                Symbols.arrow_downward,
                                size: 18,
                              ),
                              label: const Text('Jump to latest'),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                _composer(side, availableHeight: constraints.maxHeight),
              ],
            );
          },
        ),
      ),
    );
  }
}
