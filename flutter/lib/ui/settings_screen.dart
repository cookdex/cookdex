import 'page_headings.dart';
import 'pixel_scroll.dart';
import 'retained_screen.dart';
import 'window_size.dart';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../help_content.dart';
import '../timer_audio_settings.dart';
import 'components.dart';
import 'facelift_tokens.dart';
import 'feedback.dart';
import 'sous_chef_widgets.dart';

/// Presentation only: the shell owns persistence, services and confirmations.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.readHasPrevious,
    this.controller,
    this.recoveryChanges,
    this.busy = false,
    required this.syncSummary,
    this.syncChanges,
    this.readSyncSummary,
    this.onSync,
    this.onDownloadRecipeZip,
    this.onSaveReadableCookbook,
    this.onRestoreRecipeZip,
    this.onRecoverPreviousSave,
    this.onSnapshots,
    this.snapshotsFailing = false,
    this.onLibrary,
    this.stepTimers = true,
    this.onStepTimers,
    this.timerAudio,
    this.onGeminiKey,
    this.onSmartCreateSettings,
    this.onSousChefSettings,
    this.onSmartImportSettings,
    this.onStaples,
    this.onHowCookdexWorks,
    this.onGitHub,
    this.onShareCookdex,
    required this.shoppingKeepAwake,
    required this.onShoppingKeepAwake,
    required this.recipeTextScale,
    required this.onRecipeTextScale,
    required this.isAndroid,
    this.themeMode = ThemeMode.system,
    this.onThemeMode,
    required this.wallpaperColors,
    required this.onWallpaperColors,
    required this.version,
    this.installedVersion,
    this.updateSettings,
  });

  final ValueGetter<bool> readHasPrevious;
  final ScrollController? controller;
  final Listenable? recoveryChanges;
  final bool busy;
  final String syncSummary;
  final Listenable? syncChanges;
  final String Function()? readSyncSummary;
  final VoidCallback? onSync;
  final VoidCallback? onDownloadRecipeZip;
  final VoidCallback? onSaveReadableCookbook;
  final VoidCallback? onRestoreRecipeZip;
  final VoidCallback? onRecoverPreviousSave;
  final VoidCallback? onSnapshots;
  final bool snapshotsFailing;
  final VoidCallback? onLibrary;
  final bool stepTimers;
  final ValueChanged<bool>? onStepTimers;
  final TimerAudioSettings? timerAudio;
  final VoidCallback? onGeminiKey;
  final VoidCallback? onSmartCreateSettings;
  final VoidCallback? onSousChefSettings;
  final VoidCallback? onSmartImportSettings;
  final VoidCallback? onStaples;
  final VoidCallback? onHowCookdexWorks;
  final VoidCallback? onGitHub;
  final VoidCallback? onShareCookdex;
  final bool shoppingKeepAwake;
  final ValueChanged<bool> onShoppingKeepAwake;
  final double recipeTextScale;
  final ValueChanged<double> onRecipeTextScale;
  final bool isAndroid;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeMode;
  final bool wallpaperColors;
  final ValueChanged<bool> onWallpaperColors;
  final String version;
  final Future<String>? installedVersion;
  final Widget? updateSettings;

  static final _textSizes = <double, String>{
    1.0: 'Default',
    1.15: 'Large',
    1.3: 'Extra large',
  };

  static const _themes = {
    ThemeMode.system: 'System',
    ThemeMode.light: 'Light',
    ThemeMode.dark: 'Dark',
  };

  Future<void> _chooseTheme(BuildContext context) async {
    final choice = await showCookdexSheet<ThemeMode>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text('Theme', style: FaceliftTokens.sheetTitle(context)),
          ),
          const SizedBox(height: 8),
          for (final entry in _themes.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(entry.value),
              selected: themeMode == entry.key,
              trailing: themeMode == entry.key
                  ? const Icon(Symbols.check)
                  : null,
              minVerticalPadding: 12,
              onTap: () => Navigator.of(context).pop(entry.key),
            ),
        ],
      ),
    );
    if (choice != null) onThemeMode?.call(choice);
  }

  Future<void> _chooseTextSize(BuildContext context) async {
    final choice = await showCookdexSheet<double>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'Recipe text size',
              style: FaceliftTokens.sheetTitle(context),
            ),
          ),
          const SizedBox(height: 8),
          for (final entry in _textSizes.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(entry.value),
              selected: recipeTextScale == entry.key,
              trailing: recipeTextScale == entry.key
                  ? const Icon(Symbols.check)
                  : null,
              minVerticalPadding: 12,
              onTap: () => Navigator.of(context).pop(entry.key),
            ),
        ],
      ),
    );
    if (choice != null && context.mounted) onRecipeTextScale(choice);
  }

  Widget _action(
    String label,
    IconData icon,
    VoidCallback? callback, {
    String? summary,
    bool available = true,
    Widget? leading,
  }) {
    final enabled = !busy && available && callback != null;
    return ListTile(
      leading: leading ?? Icon(icon),
      title: Text(label),
      subtitle: summary == null ? null : Text(summary),
      trailing: const Icon(Symbols.chevron_right),
      minVerticalPadding: 12,
      enabled: enabled,
      onTap: enabled ? callback : null,
    );
  }

  Widget _group(BuildContext context, String title, List<Widget> children) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 16, bottom: 8),
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0) const Divider(),
                    children[i],
                  ],
                ],
              ),
            ),
          ],
        ),
      );

  Widget _preferenceToggle({
    required String label,
    required IconData icon,
    required bool value,
    required ValueChanged<bool>? onChanged,
    String? summary,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      );
      var longestWord = 0.0;
      for (final word in label.split(' ')) {
        painter.text = TextSpan(
          text: word,
          style: Theme.of(context).textTheme.bodyLarge,
        );
        painter.layout();
        if (painter.width > longestWord) longestWord = painter.width;
      }
      painter.dispose();
      // Keep the native switch tile's semantics and whole-row tap. Omit only
      // the decorative icon when its 56dp slot would split a complete word.
      // Remaining space reserves 32dp padding and the 60dp switch + 16dp gap.
      final showIcon = longestWord <= constraints.maxWidth - 32 - 76 - 56;
      return SwitchListTile(
        secondary: showIcon ? Icon(icon) : null,
        title: Text(label),
        subtitle: summary == null ? null : Text(summary),
        value: value,
        onChanged: busy ? null : onChanged,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      );
    },
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side = widePageSideInset(context, constraints.maxWidth);
          return Column(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: side - 16),
                child: const TabHeading(title: Text('Settings')),
              ),
              Expanded(child: _settingsList(context, side: side)),
            ],
          );
        },
      ),
    ),
  );

  Widget _settingsList(
    BuildContext context, {
    required double side,
  }) => PixelListView(
    key: const PageStorageKey('settings'),
    controller: controller,
    padding: EdgeInsets.fromLTRB(side, 0, side, 16),
    children: [
      _group(context, 'Sync', [
        VisibleListenableBuilder(
          listenable: syncChanges,
          builder: (_) => _action(
            'Sync settings',
            Symbols.sync,
            onSync,
            summary: readSyncSummary?.call() ?? syncSummary,
          ),
        ),
      ]),
      _group(context, 'Recipes', [
        _action(
          'Library',
          Symbols.menu_book,
          onLibrary,
          summary: 'Tidy up ingredient names and tags',
        ),
      ]),
      _group(context, 'Cook mode', [
        _preferenceToggle(
          icon: Symbols.timer,
          label: 'Step timers',
          summary: 'Tap times in Cook mode steps to start timers',
          value: stepTimers,
          onChanged: onStepTimers,
        ),
        if (isAndroid && timerAudio != null)
          _TimerAudioRows(audio: timerAudio!, busy: busy),
      ]),
      _group(context, 'Backup & restore', [
        _action('Download recipe ZIP', Symbols.folder_zip, onDownloadRecipeZip),
        _action(
          'Save readable cookbook',
          Symbols.menu_book,
          onSaveReadableCookbook,
        ),
        _action('Restore recipe ZIP', Symbols.upload_file, onRestoreRecipeZip),
        VisibleListenableBuilder(
          listenable: recoveryChanges,
          builder: (_) {
            final available = readHasPrevious();
            return _action(
              'Recover previous save',
              Symbols.history,
              onRecoverPreviousSave,
              available: available,
              summary: available ? null : 'No previous save',
            );
          },
        ),
        _action(
          'Snapshots',
          Symbols.history,
          onSnapshots,
          summary: snapshotsFailing
              ? 'Automatic snapshots have not been saving'
              : 'Automatic backups on this device',
        ),
      ]),
      _group(context, 'Smart features', [
        _action('Gemini key', Symbols.key, onGeminiKey),
        _action(
          'Smart Import settings',
          Symbols.auto_awesome,
          onSmartImportSettings,
        ),
        _action(
          'Smart Create settings',
          Symbols.lightbulb,
          onSmartCreateSettings,
        ),
        _action(
          'Sous Chef settings',
          Symbols.chat_bubble_rounded,
          onSousChefSettings,
          leading: const SousChefIcon(),
        ),
      ]),
      _group(context, 'Shopping list', [
        _action('Staples', Symbols.kitchen, onStaples),
        _preferenceToggle(
          icon: Symbols.light_mode,
          label: 'Keep shopping screen awake',
          value: shoppingKeepAwake,
          onChanged: onShoppingKeepAwake,
        ),
      ]),
      _group(context, 'Appearance', [
        _action(
          'Recipe text size',
          Symbols.text_fields,
          () => _chooseTextSize(context),
          summary: _textSizes[recipeTextScale] ?? 'Default',
        ),
        _action(
          'Theme',
          Symbols.brightness_6,
          () => _chooseTheme(context),
          summary: _themes[themeMode],
        ),
        if (isAndroid)
          _preferenceToggle(
            icon: Symbols.palette,
            label: 'Wallpaper colors',
            value: wallpaperColors,
            onChanged: onWallpaperColors,
          ),
      ]),
      _group(context, 'Help', [
        _action(helpTitle, Symbols.help, onHowCookdexWorks),
      ]),
      _group(context, 'About', [
        _action(
          'cookdex on GitHub',
          Symbols.open_in_new,
          onGitHub,
          summary: 'Updates, source code and help',
        ),
        _action('Share cookdex', Symbols.share, onShareCookdex),
        ListTile(
          leading: const Icon(Symbols.info),
          title: const Text('cookdex'),
          subtitle: installedVersion == null
              ? Text(version)
              : FutureBuilder<String>(
                  future: installedVersion,
                  builder: (context, snapshot) => Text(
                    snapshot.hasError
                        ? 'Version unavailable'
                        : snapshot.data ?? 'Loading version…',
                  ),
                ),
          minVerticalPadding: 12,
        ),
        ?updateSettings,
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '${isAndroid ? 'Android can back up your recipes to your Google account with encryption.' : 'Recipes are stored on this device.'} Optional encrypted LAN sync '
            'connects paired devices. Smart Import with AI, Smart Create, Sous Chef, '
            'nutrition estimates and Test key contact Google’s Gemini. '
            'Link imports contact recipe websites. Update checks contact GitHub.',
          ),
        ),
      ]),
    ],
  );
}

enum _TimerSoundChoice { chime, phone }

class _TimerAudioRows extends StatefulWidget {
  const _TimerAudioRows({required this.audio, required this.busy});
  final TimerAudioSettings audio;
  final bool busy;

  @override
  State<_TimerAudioRows> createState() => _TimerAudioRowsState();
}

class _TimerAudioRowsState extends State<_TimerAudioRows> {
  double? _dragVolume;

  Future<void> _chooseSound(TimerAudioSelection selection) async {
    final choice = await showCookdexSheet<_TimerSoundChoice>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Timer sound', style: FaceliftTokens.sheetTitle(context)),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(TimerAudioSettings.chimeName),
            selected: !selection.custom,
            trailing: selection.custom ? null : const Icon(Symbols.check),
            minVerticalPadding: 12,
            onTap: () => Navigator.of(context).pop(_TimerSoundChoice.chime),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Choose from phone'),
            subtitle: selection.custom ? Text(selection.soundName) : null,
            selected: selection.custom,
            trailing: selection.custom ? const Icon(Symbols.check) : null,
            minVerticalPadding: 12,
            onTap: () => Navigator.of(context).pop(_TimerSoundChoice.phone),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    try {
      if (choice == _TimerSoundChoice.phone) {
        await widget.audio.chooseFromPhone();
      } else if (selection.custom) {
        await widget.audio.useChime();
      }
    } catch (_) {
      if (mounted) {
        showFeedback(
          context,
          'Could not change timer sound.',
          kind: FeedbackKind.error,
        );
      }
    }
  }

  Future<void> _saveVolume(double value) async {
    try {
      await widget.audio.setVolume(value);
    } catch (_) {
      if (mounted) {
        showFeedback(
          context,
          'Could not set timer volume.',
          kind: FeedbackKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _dragVolume = null);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.audio,
    builder: (context, _) {
      final audio = widget.audio;
      final selection = audio.selection;
      final enabled = !widget.busy && !audio.busy;
      final canAdjust = enabled && selection != null;
      final value = _dragVolume ?? selection?.volume ?? 1.0;
      return Column(
        children: [
          ListTile(
            key: const Key('timer-sound-row'),
            leading: const Icon(Symbols.music_note),
            title: const Text('Timer sound'),
            subtitle: Text(
              selection?.soundName ??
                  (audio.loadFailed
                      ? 'Could not load. Tap to retry.'
                      : 'Loading…'),
            ),
            trailing: Icon(
              audio.loadFailed ? Symbols.refresh : Symbols.chevron_right,
            ),
            minVerticalPadding: 12,
            enabled: canAdjust || (enabled && audio.loadFailed),
            onTap: selection != null && enabled
                ? () => _chooseSound(selection)
                : (enabled && audio.loadFailed ? audio.load : null),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Symbols.volume_up),
            titleAlignment: ListTileTitleAlignment.top,
            title: const Text('Timer volume'),
            minVerticalPadding: 12,
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Compared with your phone’s alarm volume. Timers still ring on silent.',
                ),
                Row(
                  children: [
                    const Text('Quiet'),
                    Expanded(
                      child: Semantics(
                        label: 'Timer volume',
                        child: SizedBox(
                          height: kMinInteractiveDimension,
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              inactiveTrackColor: Theme.of(context)
                                  .colorScheme
                                  .outline,
                              tickMarkShape: SliderTickMarkShape.noTickMark,
                            ),
                            child: Slider(
                              key: const Key('timer-volume-slider'),
                              value: value,
                              divisions: 20,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              semanticFormatterCallback: (v) => v == 0
                                  ? 'Quiet'
                                  : v == 1
                                  ? 'Full'
                                  : '${(v * 100).round()}%',
                              onChanged: canAdjust
                                  ? (v) => setState(() => _dragVolume = v)
                                  : null,
                              onChangeEnd: canAdjust ? _saveVolume : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Text('Full'),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
