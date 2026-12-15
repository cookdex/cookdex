import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../create_preferences.dart';
import '../import_service.dart';
import '../local_preferences.dart';
import '../sous_chef_preferences.dart';
import '../sous_chef_protocol.dart';
import 'gemini_model_dialog.dart';
import 'page_headings.dart';
import 'pixel_scroll.dart';
import 'window_size.dart';

class SousChefSettingsScreen extends StatefulWidget {
  const SousChefSettingsScreen({
    super.key,
    required this.preferences,
    required this.service,
    required this.onKey,
    required this.prompts,
  });

  final LocalPreferences preferences;
  final ImportService service;
  final Future<void> Function(BuildContext) onKey;
  final SousChefPrompts prompts;

  @override
  State<SousChefSettingsScreen> createState() => _SousChefSettingsScreenState();
}

class _SousChefSettingsScreenState extends State<SousChefSettingsScreen> {
  late final TextEditingController _notes;
  late Future<SmartImportSettings> _keyStatus;

  @override
  void initState() {
    super.initState();
    _notes = TextEditingController(
      text: widget.preferences.sousChef.kitchenNotes,
    );
    _keyStatus = Future.sync(widget.service.platform.settings);
    widget.preferences.addListener(_settingsChanged);
  }

  @override
  void didUpdateWidget(SousChefSettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preferences != widget.preferences) {
      oldWidget.preferences.removeListener(_settingsChanged);
      widget.preferences.addListener(_settingsChanged);
      _settingsChanged();
    }
    if (oldWidget.service != widget.service) {
      _keyStatus = Future.sync(widget.service.platform.settings);
    }
  }

  void _settingsChanged() {
    final text = widget.preferences.sousChef.kitchenNotes;
    if (_notes.text == text) return;
    _notes.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  void dispose() {
    widget.preferences.removeListener(_settingsChanged);
    _notes.dispose();
    super.dispose();
  }

  Future<void> _openKey() async {
    await widget.onKey(context);
    if (!mounted) return;
    setState(() {
      _keyStatus = Future.sync(widget.service.platform.settings);
    });
  }

  Future<void> _model({required bool chat}) async {
    final selected = widget.preferences.sousChef;
    final result = await showDialog<GeminiModelSelection>(
      context: context,
      builder: (_) => GeminiModelDialog(
        title: chat ? 'Chat' : 'Make it a recipe',
        model: chat ? selected.chatModel : selected.buildModel,
        thinking: chat ? selected.chatThinking : selected.buildThinking,
        recommendedModel: SousChefPreferences.recommendedModel,
        recommendedThinking: SousChefPreferences.recommendedThinking,
        useRecommended: chat
            ? selected.chatRecommended
            : selected.buildRecommended,
      ),
    );
    if (!mounted || result == null) return;
    final latest = widget.preferences.sousChef;
    widget.preferences.setSousChef(
      chat
          ? latest.copyWith(
              chatModel: result.model,
              chatThinking: result.thinking,
              chatRecommended: result.useRecommended,
            )
          : latest.copyWith(
              buildModel: result.model,
              buildThinking: result.thinking,
              buildRecommended: result.useRecommended,
            ),
    );
  }

  Future<void> _viewPrompts() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const Text('View prompts'),
      content: SizedBox(
        width: 640,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final entry in [
              ('Chat', widget.prompts.chat),
              ('Make it a recipe', widget.prompts.build),
            ]) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 6),
                child: Text(
                  entry.$1,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              SelectableText(entry.$2),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageHeadingBar(context, title: 'Sous Chef settings'),
    body: SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side = widePageSideInset(context, constraints.maxWidth);
          return ListenableBuilder(
            listenable: widget.preferences,
            builder: (context, _) {
              final selected = widget.preferences.sousChef;
              final theme = Theme.of(context);
              return PixelSingleChildScrollView(
                padding: EdgeInsets.fromLTRB(side, 16, side, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: FutureBuilder<SmartImportSettings>(
                        future: _keyStatus,
                        builder: (_, state) => ListTile(
                          leading: const Icon(Symbols.key),
                          title: const Text('Gemini key'),
                          subtitle: Text(
                            state.hasData
                                ? state.data!.hasKey
                                      ? 'Key saved on this device'
                                      : 'No key saved'
                                : state.hasError
                                ? 'Key status unavailable'
                                : 'Checking key status…',
                          ),
                          trailing: const Icon(Symbols.chevron_right),
                          minVerticalPadding: 12,
                          onTap: _openKey,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: SwitchListTile(
                        title: const Text('Show Sous Chef'),
                        subtitle: const Text(
                          "Adds Ask Sous Chef to a recipe's ⋮ menu and to press and hold in your recipe list.",
                        ),
                        value: selected.show,
                        onChanged: (value) => widget.preferences.setSousChef(
                          widget.preferences.sousChef.copyWith(show: value),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text('Kitchen notes', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _notes,
                      minLines: 4,
                      maxLines: 5,
                      maxLength: 500,
                      maxLengthEnforcement: MaxLengthEnforcement.enforced,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (value) => widget.preferences.setSousChef(
                        widget.preferences.sousChef.copyWith(
                          kitchenNotes: value,
                        ),
                      ),
                      decoration: const InputDecoration(
                        labelText: 'About your kitchen',
                        alignLabelWithHint: true,
                        helperText: 'Every chat starts with these. Saved on this device only.',
                        helperMaxLines: 8,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Model and thinking',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Card(
                      child: Column(
                        children: [
                          for (final chat in [true, false]) ...[
                            if (!chat) const Divider(indent: 16, endIndent: 16),
                            ListTile(
                              title: Text(chat ? 'Chat' : 'Make it a recipe'),
                              subtitle: Text(
                                '${CreatePreferences.modelName(chat ? selected.chatModel : selected.buildModel)} · '
                                '${CreatePreferences.thinkingName(chat ? selected.chatThinking : selected.buildThinking)}',
                              ),
                              trailing: const Icon(Symbols.edit),
                              minVerticalPadding: 12,
                              onTap: () => _model(chat: chat),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                      child: Text(
                        'Photos and tricky questions gain the most from a smarter Chat model.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: ListTile(
                        leading: const Icon(Symbols.description),
                        title: const Text('View prompts'),
                        onTap: _viewPrompts,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    ),
  );
}
