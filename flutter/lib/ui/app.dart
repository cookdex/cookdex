import 'app_navigation.dart';
import 'backup_feedback.dart';
import 'design_lab.dart';
import 'facelift_motion.dart';
import 'pixel_scroll.dart';
import 'phone_orientation.dart';
import 'retained_screen.dart';
import 'interaction_idle_scope.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../app_platform.dart';
import '../frame_performance_hints.dart';
import '../interaction_idle.dart';
import '../app_identity.dart';
import '../local_preferences.dart';
import '../sous_chef_protocol.dart';
import '../sous_chef_controller.dart';
import '../sous_chef_build.dart';
import '../sous_chef_gemini.dart';
import '../sous_chef_photos.dart';
import 'sous_chef_screen.dart';
import 'sous_chef_settings_screen.dart';
import 'sous_chef_camera_screen.dart';
import 'window_size.dart';
import '../src/rust/api.dart';
import 'components.dart';
import 'feedback.dart';
import '../cook_controller.dart';
import '../kitchen_timers.dart';
import '../timer_audio_settings.dart';
import 'timer_widgets.dart';
import '../draft_storage.dart';
import '../editor_controller.dart';
import '../editor_model.dart';
import '../import_controller.dart';
import '../import_service.dart';
import '../nutrition_estimator.dart';
import '../nutrition_coordinator.dart';
import 'nutrition_panel.dart';
import 'import_screen.dart';
import 'text_import_review.dart';
import '../incoming_share.dart';
import 'recipe_editor.dart';
import 'recipe_detail.dart';
import '../recipe_store.dart';
import 'recipes_screen.dart';
import 'theme.dart';
import 'navigation_feedback.dart';
import 'shopping_screen.dart';
import 'staples_screen.dart';
import '../export_service.dart';
import '../sync_controller.dart';
import '../settings_platform.dart';
import 'settings_screen.dart';
import 'library_screen.dart';
import 'tag_addition.dart';
import 'library_recipe_page.dart';
import 'snapshots_screen.dart' as snapshots;
import 'how_cookdex_works_screen.dart';
import '../sync_presentation.dart';
import 'sync_screen.dart';
import 'smart_settings_screen.dart';
import '../smart_create_controller.dart';
import 'smart_create_screen.dart';
import 'smart_create_review.dart';
import 'create_settings_screen.dart';
import '../update_checker.dart';
import 'update_controls.dart';

class CookdexApp extends StatefulWidget {
  const CookdexApp({
    super.key,
    required this.store,
    required this.platform,
    this.drafts,
    this.importDrafts,
    this.createDiagnostics,
    this.importService,
    this.exportService,
    this.updates,
    this.timers,
    this.sousChefModel,
    this.sousChefPrompts,
    this.sousChefExporter,
    this.captureFontFallback,
  });
  final RecipeStore store;
  final AppPlatform platform;
  final DraftStorage? drafts;
  final DraftStorage? importDrafts;
  final DraftStorage? createDiagnostics;
  final ImportService? importService;
  final ExportService? exportService;
  final UpdateController? updates;
  final KitchenTimers? timers;
  final SousChefModel? sousChefModel;
  final Future<SousChefPrompts>? sousChefPrompts;
  final Future<String> Function(Recipe)? sousChefExporter;

  /// flutter_tester disables platform font fallback. Host captures can supply
  /// an explicit equivalent; normal app construction leaves this unset.
  @visibleForTesting
  final List<String>? captureFontFallback;

  @override
  State<CookdexApp> createState() => _CookdexAppState();
}

class _CookdexAppState extends State<CookdexApp> with WidgetsBindingObserver {
  final _motion = isDevelopment ? MotionSettings() : null;
  final _navigator = GlobalKey<NavigatorState>();
  late final _timers = widget.timers ?? KitchenTimers.memory(automatic: false);
  late final _timerAudio = widget.platform.isAndroid
      ? TimerAudioSettings()
      : null;
  final _timerAlertQueue = <String>[];
  final _seenTimerAlerts = <String>{};
  DialogRoute<void>? _timerAlertRoute;
  String? _timerAlertId;
  bool _timerAlertScheduled = false;
  bool _timerCloseDialogOpen = false;
  final _recipesNavigator = GlobalKey<NavigatorState>();
  final _recipesScreen = GlobalKey<RecipesScreenState>();
  late final ExportService _exports = widget.exportService ?? ExportService();
  final _settingsPlatform = SettingsPlatform();
  late final _installedVersion = _settingsPlatform.appVersion();
  late final _updates =
      widget.updates ??
      UpdateController(
        preferences: widget.store.preferences,
        installedVersion: () => _installedVersion,
      );
  late final SyncController? _sync = syncForStore(
    widget.store,
    widget.platform.isAndroid,
    _settingsPlatform.requestLocalNetwork,
    _settingsPlatform.hasLocalNetwork,
  );
  late final ImportService _smart =
      widget.importService ??
      NativeImportService(
        preferences: widget.store.preferences,
        existingTags: () =>
            widget.store.summaries.expand((r) => r.tags).toSet().toList(),
      );
  SmartCreateController? _createSession;
  late final _sousChefPrompts =
      widget.sousChefPrompts ?? SousChefPrompts.load();
  late final _sousChef = SousChefSessions(
    store: widget.store,
    model: widget.sousChefModel ?? GeminiSousChefModel(),
    prompts: _sousChefPrompts,
    exporter: widget.sousChefExporter,
  );
  late final _nutrition = NutritionCoordinator(
    store: widget.store,
    estimator: NutritionEstimator(
      preferences: widget.store.preferences,
      platform: _smart.platform is NativeImportPlatform
          ? NativeImportPlatform(channelName: 'com.sylph.cookdex.dev/nutrition')
          : _smart.platform,
    ),
  );
  void _nutritionChanged() {
    if (mounted) setState(() {});
  }

  SmartCreateController get _create => _createSession ??= SmartCreateController(
    platform: _smart.platform,
    local: widget.store.preferences,
    diagnostics: widget.createDiagnostics,
    existingTags: () => widget.store.summaries.expand((r) => r.tags).toSet(),
  );
  CoreSession? get _session => widget.store.repository is RustRecipeRepository
      ? (widget.store.repository as RustRecipeRepository).session
      : null;
  late final ScrollController _recipesScroll;
  final _shoppingScroll = PixelScrollController();
  final _settingsScroll = PixelScrollController();
  late final CookController _cook;
  late final _OverlayObserver _observer;
  final _activeTab = ValueNotifier<int>(0);
  int get _tab => _activeTab.value;
  String? _selected;
  Set<String>? _selection;
  bool _selectionBusy = false;
  bool _importOpen = false;
  bool _returnToSender = false;
  late final IncomingShares _incoming = IncomingShares(onReady: _drainShares);

  bool _resumed = true;
  bool _obscured = false;
  bool _restoring = false;
  bool _snapshotsFailing = false;

  Future<void> _openGitHub(BuildContext context) async {
    try {
      await widget.platform.openSource(cookdexGitHubUrl);
    } catch (_) {
      if (context.mounted) {
        showFeedback(
          context,
          'Could not open GitHub. Please try again.',
          kind: FeedbackKind.error,
        );
      }
    }
  }

  Future<void> _shareCookdex(BuildContext context) async {
    try {
      final outcome = await _exports.shareApp(
        isAndroid: widget.platform.isAndroid,
      );
      if (context.mounted && outcome == ExportOutcome.copied) {
        showFeedback(context, 'Link copied');
      }
    } catch (_) {
      if (context.mounted) {
        showFeedback(
          context,
          'Could not share cookdex. Please try again.',
          kind: FeedbackKind.error,
        );
      }
    }
  }

  bool _snapshotCheckRunning = false;
  final _frameHints = FramePerformanceHints();
  Timer? _snapshotTimer;
  bool _openingEditor = false;
  late final DraftStorage _drafts = widget.drafts ?? MemoryDraftStorage();
  late final DraftStorage _importDrafts =
      widget.importDrafts ?? MemoryDraftStorage();
  ColorScheme? _wallpaper;
  ColorScheme? _lightWallpaper;
  bool _wallpaperEnabled = false;
  int _wallpaperRequest = 0;
  bool _keyboardVisible = false;
  double? _tabBackProgress;
  bool _backFromRight = false;
  bool _keyboardBack = false;
  int? _gestureTab;
  double _cookFooterHeight = 64;
  final _cookInset = ValueNotifier<double?>(null);
  final _themeCache = <(ColorScheme, bool), ThemeData>{};

  ThemeData _theme(ColorScheme colors, {bool wide = false}) {
    final key = (colors, wide);
    final cached = _themeCache[key];
    if (cached != null) return cached;
    if (_themeCache.length >= 6) _themeCache.remove(_themeCache.keys.first);
    var theme = cookdexTheme(colors: colors, largerBody: wide);
    final fallback = widget.captureFontFallback;
    if (fallback != null) {
      theme = theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamilyFallback: fallback),
        primaryTextTheme: theme.primaryTextTheme.apply(
          fontFamilyFallback: fallback,
        ),
      );
    }
    return _themeCache[key] = theme;
  }

  void _updateCookInset() {
    _cookInset.value = _tab == 0 && _selected != null && _cook.active
        ? _cookFooterHeight
        : null;
  }

  @override
  void initState() {
    super.initState();
    _timers.addListener(_timersChanged);
    _timers.onCloseRequested = _confirmTimerClose;
    _timers.onNotificationOpen = _openNotificationTimer;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _timers.deliverPendingNotification();
        _timersChanged();
      }
    });
    _nutrition.addListener(_nutritionChanged);
    unawaited(_frameHints.setActive(true));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updates.afterFirstFrame();
    });
    if (widget.platform.isAndroid) _incoming.start();
    unawaited(_maintainSnapshots());
    _snapshotTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_resumed) unawaited(_maintainSnapshots());
    });
    unawaited(_sync?.lifecycle(true));
    _recipesScroll = PixelScrollController(
      initialScrollOffset: widget.store.preferences.scrollOffset,
    );
    WidgetsBinding.instance.addObserver(this);
    _cook = CookController(
      preferences: widget.store.preferences,
      setWake: widget.platform.setKeepScreenOn,
    );
    _cook.addListener(_updateCookInset);
    _activeTab.addListener(_updateCookInset);
    _observer = _OverlayObserver((obscured) {
      _obscured = obscured;
      _updateVisibility();
      if (!obscured) _drainShares();
    });
    widget.store.preferences.addListener(_preferencesChanged);
    _preferencesChanged();
  }

  void _openHelp(BuildContext context) {
    Navigator.of(context, rootNavigator: true).push<void>(
      cookdexRoute<void>(
        context,
        builder: (_) => HowCookdexWorksScreen(
          loadAppInfo: _settingsPlatform.appInfo,
          openUrl: widget.platform.openSource,
        ),
      ),
    );
  }

  void _openSyncIndicator(BuildContext context) {
    final sync = _sync;
    if (sync != null &&
        syncPresentation(sync, widget.store.conflicts.length).label ==
            'Sync conflict') {
      Navigator.of(context, rootNavigator: true).push<void>(
        cookdexRoute<void>(
          context,
          builder: (_) =>
              ConflictsScreen(controller: sync, store: widget.store),
        ),
      );
    } else {
      _openSync(context);
    }
  }

  void _openSync(BuildContext context) {
    if (_sync != null) {
      Navigator.of(context, rootNavigator: true).push<void>(
        cookdexRoute<void>(
          context,
          builder: (_) => SyncScreen(controller: _sync, store: widget.store),
        ),
      );
    }
  }

  Future<void> _manualSync(BuildContext context) async {
    if (_sync == null || _sync.status?.enabled != true) {
      _openSync(context);
      return;
    }
    await _sync.manual();
    if (context.mounted && _sync.error != null) {
      showFeedback(context, _sync.error!, kind: FeedbackKind.error);
    }
  }

  void _preferencesChanged() {
    final enabled =
        widget.platform.isAndroid && widget.store.preferences.wallpaperColors;
    if (enabled != _wallpaperEnabled) {
      _wallpaperEnabled = enabled;
      if (enabled) {
        unawaited(_refreshWallpaper());
      } else {
        ++_wallpaperRequest;
      }
    }
    _updateVisibility();
    if (mounted) setState(() {});
  }

  Future<void> _refreshWallpaper() async {
    if (!_wallpaperEnabled) return;
    final request = ++_wallpaperRequest;
    try {
      final values = await Future.wait([
        widget.platform.wallpaperColorScheme(),
        widget.platform.wallpaperColorScheme(brightness: Brightness.light),
      ]);
      if (!mounted || request != _wallpaperRequest) return;
      setState(() {
        _wallpaper = values[0];
        _lightWallpaper = values[1];
      });
    } catch (_) {
      // Keep the last usable palette; resume or re-enabling retries the read.
    }
  }

  @override
  void didChangeMetrics() {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final visible = view.viewInsets.bottom > 0;
    if (_keyboardVisible && !visible) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _keyboardVisible = visible;
    if (mounted) setState(() {});
  }

  @override
  Future<bool> didPopRoute() async {
    if (!_keyboardVisible) return false;
    FocusManager.instance.primaryFocus?.unfocus();
    await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    return true;
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    _keyboardBack = _keyboardVisible;
    if (_keyboardBack) return true;
    if (_tab == 0 || _obscured) return false;
    _gestureTab = _tab;
    setState(() {
      _tabBackProgress = event.progress;
      _backFromRight = event.swipeEdge == SwipeEdge.right;
    });
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (_gestureTab != null && _gestureTab == _tab && !_obscured) {
      setState(() => _tabBackProgress = event.progress);
    }
  }

  @override
  void handleCancelBackGesture() {
    _keyboardBack = false;
    _gestureTab = null;
    setState(() => _tabBackProgress = null);
  }

  @override
  void handleCommitBackGesture() {
    final keyboard = _keyboardBack;
    final tab = _gestureTab;
    handleCancelBackGesture();
    if (keyboard) {
      unawaited(didPopRoute());
    } else if (tab != null && tab == _tab && !_obscured) {
      unawaited(_back());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    if (_resumed && _tab == 2) unawaited(_timerAudio?.load());
    _timers.setForeground(_resumed);
    if (_resumed) _timersChanged();
    unawaited(_frameHints.setActive(_resumed));
    _updates.setActive(_resumed);
    if (_resumed) {
      _drainShares();
      unawaited(_refreshWallpaper());
      unawaited(_maintainSnapshots());
    }
    unawaited(_sync?.lifecycle(_resumed));
    _updateVisibility();
  }

  void _updateVisibility() {
    if (!_resumed || _obscured || _tab != 2) {
      unawaited(_timerAudio?.stopPreview());
    }
    _cook.setShoppingVisible(
      _tab == 1 && widget.store.preferences.shoppingKeepAwake,
    );
    _cook.setVisibility(
      visible: _tab == 0 && _selected != null,
      resumed: _resumed,
      obscured: _obscured,
    );
  }

  Future<bool> _confirmTimerClose() async {
    final count = _timers.timers
        .where((timer) => timer.state != KitchenTimerState.done)
        .length;
    if (count == 0) return true;
    final context = _navigator.currentState?.overlay?.context;
    if (context == null || _timerCloseDialogOpen) return false;
    _timerCloseDialogOpen = true;
    try {
      return await showWindowsTimerCloseDialog(context, count);
    } finally {
      _timerCloseDialogOpen = false;
    }
  }

  void _openNotificationTimer(String id) {
    final context = _navigator.currentState?.overlay?.context;
    final timer = _timers.byId(id);
    if (context == null || timer == null) return;
    unawaited(
      showTimersSheet(
        context,
        _timers,
        currentRecipeId: _selected,
        currentRecipeName: widget.store.summaries
            .where((r) => r.id == _selected)
            .firstOrNull
            ?.title,
        focusTimerId: id,
      ),
    );
  }

  void _timersChanged() {
    if (!mounted) return;
    final now = _timers.now;
    for (final timer in _timers.timers) {
      if (timer.state != KitchenTimerState.done || !timer.isRinging(now)) {
        continue;
      }
      final occurrence =
          '${timer.id}/${timer.doneAt?.millisecondsSinceEpoch ?? 0}';
      if (_seenTimerAlerts.add(occurrence)) _timerAlertQueue.add(timer.id);
    }
    if (_timerAlertScheduled) return;
    _timerAlertScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _timerAlertScheduled = false;
      if (!mounted) return;
      final shown = _timerAlertId == null ? null : _timers.byId(_timerAlertId!);
      if (_timerAlertRoute != null && shown?.state != KitchenTimerState.done) {
        final route = _timerAlertRoute!;
        _timerAlertRoute = null;
        _timerAlertId = null;
        if (route.isActive) route.navigator?.removeRoute(route);
      }
      if (!_resumed || _timerAlertRoute != null) return;
      _timerAlertQueue.removeWhere(
        (id) => _timers.byId(id)?.state != KitchenTimerState.done,
      );
      if (_timerAlertQueue.isEmpty) return;
      final context = _navigator.currentState?.overlay?.context;
      if (context == null) return;
      final timer = _timers.byId(_timerAlertQueue.removeAt(0))!;
      final route = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: TimerDoneDialog(
            timers: _timers,
            timer: timer,
            currentRecipeId: _selected,
          ),
        ),
      );
      _timerAlertRoute = route;
      _timerAlertId = timer.id;
      unawaited(
        _navigator.currentState!.push(route).then((_) {
          if (!mounted) return;
          if (identical(_timerAlertRoute, route)) {
            _timerAlertRoute = null;
            _timerAlertId = null;
          }
          _timersChanged();
        }),
      );
    });
    if (_resumed) WidgetsBinding.instance.ensureVisualUpdate();
  }

  Widget _libraryRecipe(
    BuildContext recipeContext,
    String id, {
    required bool fromIdeas,
    String? backTooltip,
  }) => ListenableBuilder(
    listenable: _nutrition,
    builder: (_, _) => LibraryRecipePage(
      timers: _timers,
      store: widget.store,
      recipeId: id,
      backTooltip:
          backTooltip ?? (fromIdeas ? 'Back to ideas' : 'Back to Library'),
      onDestinationSelected: fromIdeas ? _leaveIdeasForTab : null,
      platform: widget.platform,
      onActions: (_) {},
      onActionsWithContext: (scale, step) {
        final recipe = widget.store.summaries
            .where((r) => r.id == id)
            .firstOrNull;
        if (recipe != null) {
          _recipeActions(
            recipeContext,
            recipe,
            insideRecipe: true,
            shoppingScale: scale,
            sousChefStep: step,
            onDeleted: fromIdeas
                ? () {
                    if (recipeContext.mounted &&
                        ModalRoute.of(recipeContext)?.isCurrent == true) {
                      Navigator.of(recipeContext).pop();
                    }
                  }
                : null,
            onSelect: () {
              Navigator.of(
                recipeContext,
                rootNavigator: true,
              ).popUntil((route) => route.isFirst);
              _recipeAction(recipeContext, id, 'select');
            },
          );
        }
      },
      onEdit: () => _openEditor(recipeContext, recipeId: id),
      onEstimateNutrition: () =>
          _estimateNutrition(recipeContext, recipeId: id),
      nutritionStatus: _nutrition.status(id),
      onCancelNutrition: () => _nutrition.cancel(id),
      onEditNutrition: () => _openEditor(
        recipeContext,
        recipeId: id,
        initialNutritionFocus: 'nutrition',
      ),
      onSetNutritionServings: () => _openEditor(
        recipeContext,
        recipeId: id,
        initialNutritionFocus: 'servings',
      ),
      onAddToShopping: (scale) =>
          _recipeAction(recipeContext, id, 'shopping', shoppingScale: scale),
    ),
  );

  Future<void> _pushRecipe(
    BuildContext context,
    String id, {
    bool fromIdeas = false,
  }) async {
    if (fromIdeas && !widget.store.summaries.any((recipe) => recipe.id == id)) {
      _createSession?.forgetSavedRecipe(id);
      return;
    }
    await Navigator.of(context).push<void>(
      cookdexRoute<void>(
        context,
        builder: (ctx) => _libraryRecipe(ctx, id, fromIdeas: fromIdeas),
      ),
    );
  }

  PageRoute<void> _savedRecipeRoute(
    BuildContext context,
    Recipe recipe,
    double sheetProgress,
  ) {
    return savedSmartCreateRecipeRoute(
      context,
      builder: (ctx) => _libraryRecipe(ctx, recipe.id, fromIdeas: true),
      recipe: recipe,
      sheetProgress: sheetProgress,
    );
  }

  void _leaveIdeasForTab(int index) {
    // Reveal the retained Recipes list at its current position. Only a
    // subsequent tap on that list is a request to scroll to the top.
    _navigator.currentState!.popUntil((route) => route.isFirst);
    if (_selected != null) _closeRecipe();
    if (index != 0 || _tab != 0) _selectTab(index);
  }

  void _openRecipe(String id) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _selected = id);
    _updateVisibility();
  }

  void _closeRecipe() {
    setState(() => _selected = null);
    _cook.setRecipe(null);
    _updateVisibility();
  }

  void _selectTab(int index) {
    if (index == 2 && (_tab != 2 || _timerAudio?.loadFailed == true)) {
      unawaited(_timerAudio?.load());
    }
    final resetGesture = _gestureTab != null || _tabBackProgress != null;
    _gestureTab = null;
    _tabBackProgress = null;
    FocusManager.instance.primaryFocus?.unfocus();
    if (index == 2 && _settingsScroll.hasClients) {
      _settingsScroll.jumpTo(0);
    } else if (index == 1 && _tab == 1 && _shoppingScroll.hasClients) {
      _shoppingScroll.jumpTo(0);
    } else if (index == 0 && _tab == 0) {
      if (_selected != null) {
        _closeRecipe();
      } else {
        _recipesScreen.currentState?.scrollToTop();
      }
    }
    _activeTab.value = index;
    if (resetGesture) setState(() {});
    _updateVisibility();
  }

  Future<void> _back() async {
    if (FocusManager.instance.primaryFocus?.hasFocus == true &&
        _navigator.currentContext != null &&
        MediaQuery.viewInsetsOf(_navigator.currentContext!).bottom > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    if (_tab != 0) {
      _selectTab(0);
    } else if (_selection != null) {
      setState(() => _selection = null);
    } else if (_selected != null) {
      await _recipesNavigator.currentState?.maybePop();
    } else if (widget.store.preferences.query.isNotEmpty) {
      widget.store.preferences.setQuery('');
    } else if (widget.platform.isAndroid) {
      await widget.platform.backgroundTask();
    }
  }

  Future<void> _add(BuildContext context) async {
    final choice = await showCookdexSheet<String>(
      context,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      child: const AddRecipeChoices(),
    );
    if (choice != null && context.mounted) {
      if (choice == 'Recipe editing') {
        await _openEditor(context);
      } else if (choice == 'Smart Create') {
        await _openCreate(context);
      } else {
        await _openImport(context);
      }
    }
  }

  Future<Recipe?> _openEditor(
    BuildContext context, {
    String? recipeId,
    Candidate? imported,
    String importSourceLine = '',
    bool exactTextImport = false,
    bool smartCreated = false,
    String? createWarning,
    ValueChanged<Recipe>? markCreated,
    String? initialNutritionFocus,
    int? ideaKcal,
  }) async {
    if (recipeId != null &&
        widget.store.conflicts.any((c) => c.recipeId == recipeId)) {
      _openSync(context);
      showFeedback(
        context,
        'Resolve this recipe’s conflict before editing.',
        kind: FeedbackKind.error,
      );
      return null;
    }
    if (_openingEditor) return null;
    _openingEditor = true;
    EditorController? controller;
    NutritionDraftSession? nutritionDraft;
    try {
      Map<String, dynamic>? savedDraft;
      try {
        savedDraft = await _drafts.read();
        if (savedDraft != null) EditorDraft.fromJson(savedDraft);
      } catch (_) {
        if (!context.mounted) return null;
        if (!await confirmCookdex(
          context,
          title: 'Discard unreadable draft?',
          action: 'Discard',
          destructive: true,
        )) {
          return null;
        }
        await _drafts.clear();
        savedDraft = null;
      }
      if (!context.mounted) return null;
      Map<String, dynamic>? recovered;
      if (savedDraft != null) {
        final choice = await showDialog<String>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Resume draft?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(dialogContext).colorScheme.error,
                ),
                onPressed: () => Navigator.pop(dialogContext, 'discard'),
                child: const Text('Discard'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, 'resume'),
                child: const Text('Resume'),
              ),
            ],
          ),
        );
        if (choice == null || !context.mounted) return null;
        if (choice == 'resume') {
          recovered = savedDraft;
        } else {
          await _drafts.clear();
        }
      }
      Recipe? base;
      if (recovered == null && recipeId != null) {
        base = await widget.store.detail(recipeId);
        if (base == null) {
          throw StateError('This recipe is no longer available.');
        }
      }
      controller = await EditorController.create(
        store: widget.store,
        storage: _drafts,
        base: base,
        recovered: recovered,
        imported: recovered == null ? imported : null,
        importSourceLine: importSourceLine,
        exactTextImport: exactTextImport,
        smartCreated: smartCreated,
        createWarning: createWarning,
      );
      if (!context.mounted) return null;
      BuildContext? reviewContext;
      nutritionDraft = NutritionDraftSession(
        controller: controller,
        coordinator: _nutrition,
        estimateAfterSave: controller.draft.smartCreated,
        confirm: (fields, proposed) async {
          final currentContext = reviewContext;
          return currentContext != null &&
              currentContext.mounted &&
              await _confirmNutrition(currentContext, fields, proposed);
        },
      );
      final draftSession = nutritionDraft;
      var reviewOpened = false;
      Widget buildEditor(ValueChanged<Recipe>? onSaved) => Builder(
        builder: (editorContext) {
          reviewContext = editorContext;
          if (!reviewOpened) {
            reviewOpened = true;
            if (recovered == null &&
                imported != null &&
                !exactTextImport &&
                !smartCreated) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                unawaited(draftSession.start(automatic: true));
              });
            }
          }
          return ListenableBuilder(
            listenable: draftSession,
            builder: (_, _) => RecipeEditor(
              controller: controller!,
              onSmartCreateSaved: onSaved,
              initialNutritionFocus: initialNutritionFocus,
              ideaKcal: ideaKcal,
              nutritionEstimateStatus: draftSession.status,
              onEstimateNutrition: () =>
                  _estimateNutrition(editorContext, draft: draftSession),
              onRetryNutrition: () =>
                  _estimateNutrition(editorContext, draft: draftSession),
              onCancelNutrition: draftSession.cancel,
              tagSuggestions: widget.store.summaries
                  .expand((r) => r.tags)
                  .toSet()
                  .toList(),
              ingredientSuggestions: widget.store.summaries
                  .expand((r) => r.ingredients)
                  .toSet()
                  .toList(),
            ),
          );
        },
      );
      final editorRoute = smartCreated && recovered == null
          ? smartCreateReviewRoute(
              context,
              buildEditor: buildEditor,
              onLeave: (recipe) => markCreated?.call(recipe),
              buildRecipeRoute: _savedRecipeRoute,
            )
          : cookdexRoute<Recipe>(context, builder: (_) => buildEditor(null));
      final saved = await Navigator.of(
        context,
        rootNavigator: true,
      ).push<Recipe>(editorRoute);
      if (smartCreated) {
        await editorRoute.completed;
      }
      if (saved != null && mounted) {
        if (imported == null) _openRecipe(saved.id);
      }
      // Resuming an older draft is independent of the pending import input.
      // Return to Import without clearing its text/photos after that save.
      return imported != null && recovered != null ? null : saved;
    } catch (error) {
      if (context.mounted) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Could not open editor'),
            content: Text(
              error is ServiceError ? error.message : error.toString(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      }
    } finally {
      nutritionDraft?.dispose();
      controller?.dispose();
      _openingEditor = false;
      _drainShares();
    }
    return null;
  }

  Future<void> _createSettings(BuildContext context) => openCreateSettings(
    context,
    preferences: widget.store.preferences,
    service: _smart,
    lastDiagnostic: _create.lastDiagnostic,
    clearDiagnostic: _create.clearDiagnostic,
    onStaples: (c) => openStaples(c, store: widget.store),
  );

  Future<void> _openKey(BuildContext context) => openGeminiKey(
    context,
    service: _smart,
    openUrl: widget.platform.openSource,
  );

  Future<bool> _confirmNutrition(
    BuildContext context,
    RecipeFields fields,
    Nutrition proposed,
  ) async {
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final current = fields.nutrition;
    if (current == null || current.source == 'ai') return true;
    final before = await nutritionPresentation(
      nutrition: current,
      ingredients: fields.ingredients,
      makes: fields.servings,
      scaleHalfSteps: 2,
    );
    final after = await nutritionPresentation(
      nutrition: proposed,
      ingredients: fields.ingredients,
      makes: fields.servings,
      scaleHalfSteps: 2,
    );
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    return showNutritionReplaceSheet(
      context,
      current: current,
      currentPresentation: before,
      proposed: proposed,
      proposedPresentation: after,
      source: fields.source,
    );
  }

  Future<void> _estimateNutrition(
    BuildContext context, {
    String? recipeId,
    NutritionDraftSession? draft,
  }) async {
    try {
      final settings = await _smart.platform.settings();
      if (!context.mounted) return;
      if (!settings.hasKey) {
        await _openKey(context);
        return;
      }
      if (draft != null) {
        await draft.start();
      } else if (recipeId != null) {
        await _nutrition.estimate(
          recipeId,
          confirm: (fields, proposed) =>
              _confirmNutrition(context, fields, proposed),
        );
      }
    } catch (_) {
      if (context.mounted) {
        showFeedback(
          context,
          'Could not read Gemini settings.',
          kind: FeedbackKind.error,
        );
      }
    }
  }

  Future<void> _openCreate(BuildContext context) async {
    if (_importOpen) return;
    _importOpen = true;
    try {
      await Navigator.of(context, rootNavigator: true).push<void>(
        cookdexRoute<void>(
          context,
          builder: (routeContext) => SmartCreateScreen(
            controller: _create,
            onKey: _openKey,
            onSettings: _createSettings,
            onStaples: (c) => openStaples(c, store: widget.store),
            onViewRecipe: (id) =>
                _pushRecipe(routeContext, id, fromIdeas: true),
            onReview: (c, candidate) async {
              final idea = _create.reviewIdeaTitle;
              await _openEditor(
                c,
                imported: candidate,
                smartCreated: true,
                createWarning: _create.recipeWarning,
                ideaKcal: _create.ideas
                    .where((entry) => entry.title == idea)
                    .firstOrNull
                    ?.caloriesPerServing,
                markCreated: (recipe) {
                  if (idea != null) _create.markSaved(idea, recipe.id);
                },
              );
            },
          ),
        ),
      );
    } finally {
      _importOpen = false;
      _drainShares();
    }
  }

  Future<void> _openImport(
    BuildContext context, {
    IncomingShare? incoming,
  }) async {
    if (_importOpen) return;
    _importOpen = true;
    _returnToSender |= incoming?.coldStart == true;
    final controller = ImportController(
      service:
          widget.importService ??
          NativeImportService(
            preferences: widget.store.preferences,
            existingTags: () =>
                widget.store.summaries.expand((r) => r.tags).toSet().toList(),
          ),
      storage: incoming == null ? _importDrafts : MemoryDraftStorage(),
      preferences: widget.store.preferences,
    );
    try {
      final saved = await Navigator.of(context, rootNavigator: true)
          .push<Recipe>(
            cookdexRoute<Recipe>(
              context,
              builder: (_) => ImportScreen(
                controller: controller,
                openUrl: widget.platform.openSource,
                initialInput: incoming == null
                    ? null
                    : (c) => incoming.apply(c),
                onReview: (context, candidate) => _openEditor(
                  context,
                  imported: candidate,
                  importSourceLine: controller.reviewSourceLine,
                ),
                onTextReview: (context, candidate) => _openEditor(
                  context,
                  imported: candidate,
                  exactTextImport: true,
                ),
                onTextBatch: (context, blocks) =>
                    Navigator.of(context).push<Recipe>(
                      cookdexRoute<Recipe>(
                        context,
                        builder: (_) => TextImportReview(
                          blocks: blocks,
                          store: widget.store,
                          service: controller.service,
                          onReview: (context, candidate) => _openEditor(
                            context,
                            imported: candidate,
                            exactTextImport: true,
                          ),
                        ),
                      ),
                    ),
              ),
            ),
          );
      if (saved != null && mounted) {
        _returnToSender = false;
        _openRecipe(saved.id);
      }
      if (saved == null &&
          _returnToSender &&
          mounted &&
          await _incoming.finishIfEmpty()) {
        _returnToSender = false;
      }
    } finally {
      controller.dispose();
      _importOpen = false;
      _drainShares();
    }
  }

  void _drainShares() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _openingEditor || _importOpen || _obscured || !_resumed) {
        return;
      }
      final incoming = _incoming.take();
      final context = _navigator.currentState?.overlay?.context;
      if (incoming != null && context != null) {
        await _openImport(context, incoming: incoming);
      } else if (_returnToSender && await _incoming.finishIfEmpty()) {
        _returnToSender = false;
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _deleteSelection(BuildContext context) async {
    if (_selectionBusy || _selection?.isNotEmpty != true) return;
    final ids = _selection!.toList(growable: false);
    final generation = widget.store.generation;
    setState(() => _selectionBusy = true);
    try {
      if (!await confirmCookdex(
            context,
            title:
                'Delete ${ids.length} ${ids.length == 1 ? 'recipe' : 'recipes'}?',
            action: 'Delete',
            destructive: true,
            content: const Text(
              'A snapshot will be saved first. Deletions also reach your synced devices.',
            ),
          ) ||
          !context.mounted) {
        return;
      }
      final navigator = Navigator.of(context, rootNavigator: true);
      final progress = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text('Deleting recipes'),
            content: Row(
              children: [
                CircularProgressIndicator(),
                SizedBox(width: 24),
                Expanded(child: Text('Saving a snapshot and deleting…')),
              ],
            ),
          ),
        ),
      );
      unawaited(navigator.push(progress));
      try {
        await widget.store.deleteRecipes(generation, ids);
      } finally {
        if (progress.isActive) navigator.removeRoute(progress);
      }
      if (mounted) setState(() => _selection = null);
      if (context.mounted) {
        showFeedback(
          context,
          'Deleted ${ids.length} ${ids.length == 1 ? 'recipe' : 'recipes'}',
        );
      }
    } catch (_) {
      if (context.mounted) {
        showFeedback(
          context,
          'Could not delete recipes. Nothing was deleted. Please try again.',
          kind: FeedbackKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _selectionBusy = false);
    }
  }

  Future<void> _tagSelection(BuildContext context) async {
    if (_selectionBusy || _selection?.isNotEmpty != true) return;
    final ids = Set<String>.of(_selection!);
    setState(() => _selectionBusy = true);
    try {
      final result = await addTagToRecipes(
        context,
        widget.store,
        recipeIds: ids,
      );
      if (mounted && result != null) setState(() => _selection = null);
    } finally {
      if (mounted) setState(() => _selectionBusy = false);
    }
  }

  Future<void> _selectionAction(
    BuildContext context, {
    bool shopping = false,
  }) async {
    if (_selectionBusy || _selection?.isNotEmpty != true) return;
    setState(() => _selectionBusy = true);
    final ids = _selection!.toList();
    try {
      final generation = widget.store.generation;
      final recipes = <Recipe>[];
      for (final id in ids) {
        final recipe = await widget.store.detail(id);
        if (recipe == null || generation != widget.store.generation) {
          throw StateError('Recipes changed. Select them again.');
        }
        recipes.add(recipe);
      }
      if (!context.mounted) return;
      if (shopping) {
        await showBatchShoppingSelection(context, widget.store, recipes);
        if (mounted) setState(() => _selection = null);
      } else {
        final action = await showShareOptions(
          context,
          isAndroid: widget.platform.isAndroid,
        );
        if (action != null && context.mounted) {
          await _export(context, () => _exports.recipes(recipes, action));
        }
      }
    } catch (error) {
      if (context.mounted) {
        showFeedback(
          context,
          error is StateError
              ? error.message.toString()
              : 'Could not complete this action.',
          kind: FeedbackKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _selectionBusy = false);
    }
  }

  Future<void> _recipeActions(
    BuildContext context,
    RecipeSummary recipe, {
    int? shoppingScale,
    VoidCallback? onSelect,
    VoidCallback? onDeleted,
    bool insideRecipe = false,
    int? sousChefStep,
  }) async {
    var showSousChef = false;
    if (widget.store.preferences.sousChef.show) {
      try {
        showSousChef = (await _smart.platform.settings()).hasKey;
      } catch (_) {
        /* Keep ordinary actions available. */
      }
    }
    if (!context.mounted) return;
    await showRecipeActions(
      context: context,
      store: widget.store,
      recipe: recipe,
      onSousChef: showSousChef
          ? () => _openSousChef(
              context,
              recipe.id,
              scale: insideRecipe ? (shoppingScale ?? _cook.scale) : 2,
              step: !insideRecipe
                  ? null
                  : shoppingScale != null
                  ? sousChefStep
                  : _cook.active
                  ? _cook.step
                  : null,
            )
          : null,
      chatOpen: _sousChef.hasChat(recipe.id),
      onAddTimer: insideRecipe
          ? () => showNewTimer(
              context,
              _timers,
              recipeId: recipe.id,
              recipeName: recipe.title,
            )
          : null,
      onDeleted: () {
        if (!mounted) return;
        _createSession?.forgetSavedRecipe(recipe.id);
        if (_selected == recipe.id) _closeRecipe();
        onDeleted?.call();
      },
      onEdit: () => _openEditor(context, recipeId: recipe.id),
      onAction: (action) async {
        if (action == 'select' && onSelect != null) {
          onSelect();
        } else {
          await _recipeAction(
            context,
            recipe.id,
            action,
            shoppingScale: shoppingScale,
          );
        }
      },
    );
  }

  Future<void> _sousChefSettings(BuildContext context) async {
    final prompts = await _sousChefPrompts;
    if (!context.mounted) return;
    await Navigator.of(context, rootNavigator: true).push<void>(
      cookdexRoute<void>(
        context,
        builder: (_) => SousChefSettingsScreen(
          preferences: widget.store.preferences,
          service: _smart,
          onKey: _openKey,
          prompts: prompts,
        ),
      ),
    );
  }

  Future<void> _openSousChef(
    BuildContext context,
    String id, {
    required int scale,
    int? step,
  }) async {
    final recipe = await widget.store.repository.detail(id);
    if (!context.mounted || recipe == null) return;
    final session = _sousChef.open(
      recipe,
      scaleHalfSteps: scale,
      stepIndex: step,
    );
    await Navigator.of(context, rootNavigator: true).push<void>(
      cookdexRoute<void>(
        context,
        builder: (chatContext) => SousChefScreen(
          session: session,
          preferences: widget.store.preferences,
          onSettings: _sousChefSettings,
          onPhotos: (c) => _sousChefPhotos(c, session),
          onPastePhotos: widget.platform.isAndroid
              ? null
              : () => _pasteSousChefPhoto(chatContext, session),
          onBuild: (c, make, {proposal}) =>
              _buildSousChef(c, session, make, proposal: proposal),
        ),
      ),
    );
  }

  Future<void> _sousChefPhotos(
    BuildContext context,
    SousChefSession session,
  ) async {
    if (session.pendingPhotos.length >= 3) {
      showFeedback(context, 'Up to 3 photos per message');
      return;
    }
    var camera = false;
    if (widget.platform.isAndroid) {
      final choice = await showCookdexSheet<bool>(
        context,
        child: Builder(
          builder: (sheet) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Symbols.photo_camera),
                title: const Text('Camera'),
                onTap: () => Navigator.pop(sheet, true),
              ),
              ListTile(
                leading: const Icon(Symbols.photo_library),
                title: const Text('Gallery'),
                onTap: () => Navigator.pop(sheet, false),
              ),
            ],
          ),
        ),
      );
      if (choice == null || !context.mounted) return;
      camera = choice;
    }
    try {
      if (camera) {
        final bytes = await Navigator.of(context).push<Uint8List>(
          cookdexRoute<Uint8List>(
            context,
            builder: (_) => const SousChefCameraScreen(),
          ),
        );
        if (bytes != null && context.mounted) {
          session.addPhoto(
            SousChefPhoto(
              id: 'photo-${DateTime.now().microsecondsSinceEpoch}',
              bytes: bytes,
            ),
          );
        }
      } else {
        final platform = _smart.platform;
        final selection = platform is NativeImportPlatform
            ? await platform.pickCreatePhotos(camera: false, maxCount: 4)
            : await platform.pickPhotos(camera: false, maxCount: 4);
        if (!context.mounted) return;
        if (selection.photos.length + session.pendingPhotos.length > 3) {
          showFeedback(context, 'Up to 3 photos per message');
          return;
        }
        for (final photo in selection.photos) {
          final bytes = await prepareSousChefPhoto(photo.jpeg);
          if (!context.mounted) return;
          session.addPhoto(SousChefPhoto(id: photo.id, bytes: bytes));
        }
        if (selection.errors.isNotEmpty && context.mounted) {
          showFeedback(
            context,
            selection.errors.first,
            kind: FeedbackKind.error,
          );
        }
      }
    } catch (_) {
      if (context.mounted) {
        showFeedback(
          context,
          'Could not open the photo. Try another photo.',
          kind: FeedbackKind.error,
        );
      }
    }
  }

  Future<bool> _pasteSousChefPhoto(
    BuildContext context,
    SousChefSession session,
  ) async {
    try {
      final raw = await const MethodChannel('com.sylph.cookdex.dev/import')
          .invokeMethod<Uint8List>('pasteSousChefPhoto');
      if (raw == null || !context.mounted) return false;
      if (session.pendingPhotos.length >= 3) {
        showFeedback(context, 'Up to 3 photos per message');
        return true;
      }
      final bytes = await prepareSousChefPhoto(raw);
      if (context.mounted) {
        session.addPhoto(
          SousChefPhoto(
            id: 'paste-${DateTime.now().microsecondsSinceEpoch}',
            bytes: bytes,
          ),
        );
      }
      return true;
    } catch (_) {
      if (context.mounted) {
        showFeedback(
          context,
          'Could not open the photo. Try another photo.',
          kind: FeedbackKind.error,
        );
      }
      return false;
    }
  }

  Future<void> _buildSousChef(
    BuildContext context,
    SousChefSession session,
    SousChefMake make, {
    SousChefProposal? proposal,
  }) async {
    if (_openingEditor || session.busy) return;
    final cancellation = SousChefCancel();
    BuildContext? sheetContext;
    var completed = false;
    final closed =
        showCookdexSheet<void>(
          context,
          child: Builder(
            builder: (sheet) {
              sheetContext = sheet;
              return SousChefBuildSheet(
                sourceTitle: session.recipeTitle,
                make: make,
                targetTitle: proposal?.suggestedTitle,
                changes: proposal?.changes ?? const [],
                onCancel: () => Navigator.pop(sheet),
              );
            },
          ),
        ).whenComplete(() {
          if (!completed) cancellation.cancel();
        });
    SousChefBuildResult? result;
    var failed = false;
    String? transportFailure;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (cancellation.cancelled) return;
      final request = await session.buildRequest(make, proposal: proposal);
      if (cancellation.cancelled) return;
      final output = await session.model.build(request, cancellation);
      if (cancellation.cancelled) return;
      result = await validateSousChefBuild(output, request);
    } catch (error) {
      failed = !cancellation.cancelled;
      if (error is SousChefFailure) {
        transportFailure = sousChefErrorMessage(error);
      } else if (error is SousChefNothingToChange) {
        transportFailure = sousChefNothingToChangeMessage;
      }
    } finally {
      completed = true;
      final sheet = sheetContext;
      if (!cancellation.cancelled && sheet != null && sheet.mounted) {
        Navigator.pop(sheet);
      }
      await closed;
    }
    if (!context.mounted || cancellation.cancelled) return;
    if (failed || result == null) {
      showFeedback(
        context,
        transportFailure ?? "Couldn't write the recipe. Try again.",
        kind: FeedbackKind.error,
      );
      return;
    }
    await _reviewSousChef(context, result);
  }

  Future<void> _reviewSousChef(
    BuildContext context,
    SousChefBuildResult result,
  ) async {
    if (_openingEditor) return;
    _openingEditor = true;
    EditorController? controller;
    NutritionDraftSession? nutrition;
    Recipe? undoBase;
    final earlyAttachments = <({Recipe before, Recipe saved})>[];
    bool matchesUndo(Recipe current) =>
        undoBase != null &&
        jsonEncode(recipeToJson(current)) ==
            jsonEncode(recipeToJson(undoBase!));
    void nutritionSaved(Recipe before, Recipe saved) {
      if (undoBase == null) {
        earlyAttachments.add((before: before, saved: saved));
      } else if (matchesUndo(before)) {
        undoBase = saved;
      }
    }

    try {
      controller = await EditorController.reviewSousChef(
        store: widget.store,
        result: result,
      );
      if (!context.mounted) return;
      BuildContext? reviewContext;
      nutrition = NutritionDraftSession(
        controller: controller,
        coordinator: _nutrition,
        estimateAfterSave: false,
        onSaved: nutritionSaved,
        confirm: (fields, proposed) async =>
            reviewContext != null &&
            reviewContext!.mounted &&
            await _confirmNutrition(reviewContext!, fields, proposed),
      );
      final editor = controller, draft = nutrition;
      final saved = await Navigator.of(context, rootNavigator: true)
          .push<Recipe>(
            cookdexRoute<Recipe>(
              context,
              builder: (c) {
                reviewContext = c;
                return ListenableBuilder(
                  listenable: draft,
                  builder: (_, _) => RecipeEditor(
                    controller: editor,
                    nutritionEstimateStatus: draft.status,
                    onEstimateNutrition: () =>
                        _estimateNutrition(c, draft: draft),
                    onRetryNutrition: () => _estimateNutrition(c, draft: draft),
                    onCancelNutrition: draft.cancel,
                  ),
                );
              },
            ),
          );
      if (saved == null || !context.mounted) return;
      undoBase = saved;
      for (final attachment in earlyAttachments) {
        nutritionSaved(attachment.before, attachment.saved);
      }
      earlyAttachments.clear();
      _openingEditor = false;
      if (widget.store.preferences.estimateNutrition &&
          !draft.status.pending &&
          (saved.fields.nutrition == null ||
              saved.fields.nutrition == result.fields.nutrition) &&
          (saved.fields.nutrition == null ||
              saved.fields.nutrition!.source == 'ai')) {
        unawaited(
          _nutrition.estimateSavedCreate(saved, onSaved: nutritionSaved),
        );
      }
      var announced = false;
      await Navigator.of(context, rootNavigator: true).push<void>(
        cookdexRoute<void>(
          context,
          builder: (recipeContext) {
            if (!announced && result.make == SousChefMake.update) {
              announced = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!recipeContext.mounted) return;
                showFeedback(
                  recipeContext,
                  '${result.original.fields.title} updated',
                  onUndo: () async {
                    try {
                      final restored = await widget.store.undoRecipeEdit(
                        previous: result.original,
                        matches: (current) {
                          if (!matchesUndo(current)) return false;
                          _nutrition.cancel(saved.id);
                          return true;
                        },
                      );
                      if (restored == null && recipeContext.mounted) {
                        showFeedback(
                          recipeContext,
                          'The recipe changed. Could not undo this update.',
                          kind: FeedbackKind.error,
                        );
                      }
                    } catch (_) {
                      if (recipeContext.mounted) {
                        showFeedback(
                          recipeContext,
                          'Could not undo this update. Try again.',
                          kind: FeedbackKind.error,
                        );
                      }
                    }
                  },
                );
              });
            }
            return _libraryRecipe(
              recipeContext,
              saved.id,
              fromIdeas: false,
              backTooltip: 'Back to Sous Chef',
            );
          },
        ),
      );
    } finally {
      nutrition?.dispose();
      controller?.dispose();
      _openingEditor = false;
    }
  }

  Future<void> _recipeAction(
    BuildContext context,
    String id,
    String action, {
    int? shoppingScale,
  }) async {
    if (action == 'select') {
      _closeRecipe();
      setState(() {
        _activeTab.value = 0;
        _selection = {id};
      });
      return;
    }
    try {
      final recipe = await widget.store.detail(id);
      if (recipe == null || !context.mounted) return;
      if (action == 'shopping') {
        await showShoppingSelection(
          context,
          widget.store,
          recipe,
          scale: shoppingScale ?? (_selected == id ? _cook.scale : 2),
        );
        return;
      }
      final exportAction = await showShareOptions(
        context,
        isAndroid: widget.platform.isAndroid,
      );
      if (exportAction == null || !context.mounted) return;
      await _export(context, () => _exports.recipe(recipe, exportAction));
    } catch (error) {
      if (context.mounted) {
        showFeedback(
          context,
          error is ServiceError
              ? error.message
              : 'Could not complete this action.',
          kind: FeedbackKind.error,
        );
      }
    }
  }

  Future<void> _export(
    BuildContext context,
    Future<ExportOutcome> Function() run, {
    Future<void> Function()? onSaved,
  }) async {
    try {
      final result = await run();
      if (!context.mounted ||
          result == ExportOutcome.cancelled ||
          result == ExportOutcome.shareOpened) {
        return;
      }
      if (result == ExportOutcome.saved && onSaved != null) {
        await onSaved();
        return;
      }
      showFeedback(context, switch (result) {
        ExportOutcome.copied => 'Copied text',
        ExportOutcome.copiedFallback => 'Sharing unavailable; copied text',
        _ => 'Text saved',
      });
    } catch (error) {
      if (context.mounted) {
        final message = error is StateError
            ? error.message.toString()
            : error is PlatformException
            ? error.message ?? 'Could not export text. Try again.'
            : 'Could not export text. Try again.';
        showFeedback(context, message, kind: FeedbackKind.error);
      }
    }
  }

  Future<void> _saveCookbook(BuildContext context) async {
    final generation = widget.store.generation;
    final omitted = widget.store.setAsideCount;
    final summaries = List.of(widget.store.summaries);
    await _export(context, () async {
      final recipes = <Recipe>[];
      for (final summary in summaries) {
        final recipe = await widget.store.detail(summary.id);
        if (widget.store.generation != generation || recipe == null) {
          throw StateError('Recipes changed. Try saving the cookbook again.');
        }
        recipes.add(recipe);
      }
      return _exports.cookbook(recipes);
    }, onSaved: () => showCookbookSaved(context, omitted));
  }

  Future<void> _settingsAction(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    setState(() => _restoring = true);
    try {
      await action();
      await widget.store.refresh();
    } catch (e) {
      if (context.mounted) {
        showFeedback(
          context,
          e is ServiceError
              ? e.message
              : 'The action could not finish. Refresh and try again.',
          kind: FeedbackKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _maintainSnapshots() async {
    if (_snapshotCheckRunning || _session == null) return;
    if (InteractionIdle.instance.busy) {
      InteractionIdle.instance.runWhenIdle(this, () {
        if (mounted && _resumed) unawaited(_maintainSnapshots());
      });
      return;
    }
    _snapshotCheckRunning = true;
    try {
      final failing = await InteractionIdle.asynchronous(
        'snapshot-maintenance',
        _session!.rollingSnapshotMaintenance,
      );
      if (mounted && _snapshotsFailing != failing) {
        setState(() => _snapshotsFailing = failing);
      }
    } catch (_) {
      // Background backup errors must never interfere with recipe actions.
    } finally {
      _snapshotCheckRunning = false;
    }
  }

  Future<void> _openSnapshots(BuildContext context) async {
    await Navigator.of(context, rootNavigator: true).push<void>(
      cookdexRoute<void>(
        context,
        builder: (snapshotContext) => snapshots.SnapshotsScreen(
          load: () async {
            final listing = await _session!.rollingSnapshots();
            return snapshots.SnapshotListing(
              repeatedlyFailing: listing.repeatedlyFailing,
              entries: listing.entries
                  .map(
                    (e) => snapshots.LocalSnapshotEntry(
                      id: e.id,
                      createdAt: DateTime.parse(e.createdAt),
                      recipeCount: e.recipeCount,
                      omittedCount: e.omittedCount,
                      reason: e.reason,
                    ),
                  )
                  .toList(),
            );
          },
          onRestore: (entry) async {
            final bytes = await _session!.rollingSnapshotRestoreBytes(
              id: entry.id,
            );
            if (snapshotContext.mounted) {
              await _restore(snapshotContext, snapshotBytes: bytes);
            }
          },
          onExport: (entry) async {
            final bytes = await _session!.rollingSnapshotBytes(id: entry.id);
            final saved = await _settingsPlatform.saveZip(bytes);
            if (saved && snapshotContext.mounted) {
              await showBackupSaved(snapshotContext, entry.omittedCount);
            }
          },
        ),
      ),
    );
  }

  Future<void> _backup(BuildContext context) =>
      _settingsAction(context, () async {
        final report = await _session!.backupReport(operation: Operation());
        final saved = await _settingsPlatform.saveZip(report.bytes);
        if (!saved || !context.mounted) return;
        await showBackupSaved(context, report.omitted);
      });
  Future<void> _recover(BuildContext context) =>
      _settingsAction(context, () async {
        final generation = widget.store.generation;
        if (!await confirmCookdex(
          context,
          title: 'Recover previous save?',
          action: 'Recover',
          content: const Text(
            'Restore the previous Flutter recipe collection and shopping list.',
          ),
        )) {
          return;
        }
        await _session!.recover(generation: generation, operation: Operation());
      });
  Future<void> _restore(
    BuildContext context, {
    Uint8List? snapshotBytes,
  }) async {
    if (_restoring) return;
    setState(() => _restoring = true);
    try {
      final bytes = snapshotBytes ?? await widget.platform.pickRecipeZip();
      if (bytes == null) return;
      final issues = await widget.store.nutritionIssues(bytes);
      if (!context.mounted) return;
      if (issues.isNotEmpty &&
          !await confirmImportWithoutNutrition(context, issues.length)) {
        return;
      }
      final preview = issues.isEmpty
          ? await widget.store.previewRestore(bytes)
          : await widget.store.previewWithoutNutrition(
              bytes,
              issues.map((issue) => issue.recipeId).toList(),
            );
      if (!context.mounted) return;
      final report = preview.report;
      if (!await confirmRestore(context, report)) return;
      final restored = await widget.store.restoreBackup(preview);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Recipes restored'),
          content: Text(
            '${restored.added} added · ${restored.updated} updated · ${restored.skipped} skipped'
            '${restored.preservedNutrition.isEmpty ? '' : '\nExisting nutrition for ${restored.preservedNutrition.length} ${restored.preservedNutrition.length == 1 ? 'recipe' : 'recipes'} kept.'}'
            '${restored.conflicts.isEmpty ? '' : '\n${restored.conflicts.length} ${restored.conflicts.length == 1 ? 'conflict' : 'conflicts'} kept unchanged.'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (context.mounted) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Could not restore ZIP'),
            content: Text(
              error is ServiceError
                  ? error.message
                  : 'The recipe backup could not be opened or restored.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  @override
  void dispose() {
    _timers.removeListener(_timersChanged);
    _timers.onCloseRequested = null;
    _timers.onNotificationOpen = null;
    if (widget.timers == null) _timers.dispose();
    _timerAudio?.dispose();
    _nutrition.removeListener(_nutritionChanged);
    _nutrition.dispose();
    _frameHints.dispose();
    _cook.removeListener(_updateCookInset);
    _activeTab.removeListener(_updateCookInset);
    _cookInset.dispose();
    _activeTab.dispose();
    _motion?.dispose();
    _updates.dispose();
    _incoming.dispose();
    _snapshotTimer?.cancel();
    InteractionIdle.instance.cancel(this);
    _sync?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    widget.store.preferences.removeListener(_preferencesChanged);
    _recipesScroll.dispose();
    _shoppingScroll.dispose();
    _settingsScroll.dispose();
    _cook.dispose();
    _createSession?.dispose();
    _sousChef.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PhoneOrientation(
    isAndroid: widget.platform.isAndroid,
    child: isDevelopment
        ? FaceliftMotion(settings: _motion!, child: _app())
        : _app(),
  );

  Widget _app() => MaterialApp(
    scrollBehavior: const CookdexScrollBehavior(),
    title: appName,
    debugShowCheckedModeBanner: false,
    navigatorKey: _navigator,
    navigatorObservers: [_observer],
    themeMode: widget.store.preferences.themeMode,
    theme: _theme(
      widget.platform.isAndroid && widget.store.preferences.wallpaperColors
          ? _lightWallpaper ?? cookdexLightColors
          : cookdexLightColors,
    ),
    darkTheme: _theme(
      widget.platform.isAndroid && widget.store.preferences.wallpaperColors
          ? _wallpaper ?? cookdexColors
          : cookdexColors,
    ),
    themeAnimationDuration:
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations
        ? Duration.zero
        : FaceliftMotion.themeFade,
    builder: (context, child) => Theme(
      data: _theme(
        Theme.of(context).colorScheme,
        wide: WindowSizeClass.of(context) != WindowSizeClass.compact,
      ),
      child: Actions(
        actions: {
          EditableTextTapOutsideIntent:
              CallbackAction<EditableTextTapOutsideIntent>(
                onInvoke: (intent) {
                  intent.focusNode.unfocus();
                  return null;
                },
              ),
        },
        child: InteractionIdleScope(
          onScrollWorkload: (increased) =>
              unawaited(_frameHints.scrollWorkload(increased)),
          child: child!,
        ),
      ),
    ),
    home: RetainedScreen(
      child: Builder(
        builder: (context) {
          final pages = _buildTabPages(context);
          return ValueListenableBuilder<int>(
            valueListenable: _activeTab,
            builder: (context, index, _) => PopScope(
              canPop:
                  _tab == 0 &&
                  _selected == null &&
                  _selection == null &&
                  widget.store.preferences.query.isEmpty &&
                  !_keyboardVisible,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop) unawaited(_back());
              },
              child: Shortcuts(
                shortcuts: const {
                  SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
                },
                child: Actions(
                  actions: {
                    DismissIntent: CallbackAction<DismissIntent>(
                      onInvoke: (_) {
                        unawaited(_navigator.currentState!.maybePop());
                        return null;
                      },
                    ),
                  },
                  child: Scaffold(
                    // Scaffold positions floating snackbars above this slot.
                    // Reserving the pill's height here avoids broadcasting a
                    // new Theme to every retained page on cook entry and exit.
                    floatingActionButton: ValueListenableBuilder<double?>(
                      valueListenable: _cookInset,
                      builder: (_, height, _) =>
                          SizedBox(width: 0, height: height ?? 0),
                    ),
                    body: Row(
                      children: [
                        if (WindowSizeClass.of(context) !=
                            WindowSizeClass.compact)
                          AppNavigation(
                            store: widget.store,
                            selected: _tab,
                            onSelect: _selectTab,
                            rail: true,
                          ),
                        Expanded(
                          child: RetainedTabTransition(
                            index: _tab,
                            readyToWarm: !widget.store.loading,
                            backProgress: _tabBackProgress,
                            backFromRight: _backFromRight,
                            children: pages,
                          ),
                        ),
                      ],
                    ),
                    bottomNavigationBar: ListenableBuilder(
                      listenable: Listenable.merge([_cook, widget.store]),
                      builder: (context, _) => Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_tab == 0 &&
                              _selected == null &&
                              _selection == null &&
                              !_obscured &&
                              !_keyboardVisible)
                            UpdateNotice(
                              controller: _updates,
                              openPage: widget.platform.openSource,
                            ),
                          if (WindowSizeClass.of(context) ==
                                  WindowSizeClass.compact &&
                              MediaQuery.viewInsetsOf(context).bottom == 0)
                            AppNavigation(
                              store: widget.store,
                              selected: _tab,
                              onSelect: _selectTab,
                              cooking:
                                  _tab == 0 &&
                                  _selected != null &&
                                  _cook.active,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  List<Widget> _buildTabPages(BuildContext context) => [
    Navigator(
      key: _recipesNavigator,
      onDidRemovePage: (page) {
        if (page.name == _selected) _closeRecipe();
      },
      pages: [
        OpaqueMaterialPage<void>(
          key: const ValueKey('recipes-root'),
          child: SafeArea(
            bottom: false,
            child: RecipesScreen(
              key: _recipesScreen,
              selectedIds: _selection,
              onToggleSelection: _selectionBusy
                  ? null
                  : (id) => setState(() {
                      if (!_selection!.remove(id)) {
                        _selection!.add(id);
                      }
                    }),
              onCloseSelection: _selectionBusy
                  ? null
                  : () => setState(() => _selection = null),
              onSelectAll: _selectionBusy
                  ? null
                  : () => setState(
                      () => _selection = widget.store.visibleRecipes
                          .map((r) => r.id)
                          .toSet(),
                    ),
              onShareSelection: _selectionBusy
                  ? null
                  : () => _selectionAction(context),
              onShoppingSelection: _selectionBusy
                  ? null
                  : () => _selectionAction(context, shopping: true),
              onTagSelection: _selectionBusy
                  ? null
                  : () => _tagSelection(context),
              onDeleteSelection: _selectionBusy
                  ? null
                  : () => _deleteSelection(context),
              store: widget.store,
              preferences: widget.store.preferences,
              controller: _recipesScroll,
              onOpenRecipe: _openRecipe,
              onAdd: () => _add(context),
              keyboardVisible: _keyboardVisible,
              onDesignLab: isDevelopment ? () => showDesignLab(context) : null,
              onWrite: () => _openEditor(context),
              onImport: () => _openImport(context),
              onCreate: () => _openCreate(context),
              onSync: () => _manualSync(context),
              syncController: _sync,
              onSyncStatus: () => _openSyncIndicator(context),
              onHelp: () => _openHelp(context),
              onRestore: () => _restore(context),
              onActions: (recipe) => _recipeActions(context, recipe),
            ),
          ),
        ),
        if (_selected != null)
          OpaqueMaterialPage<void>(
            key: ValueKey(_selected),
            recipeOpening: true,
            name: _selected,
            child: _RecipeBackScope(
              tab: _activeTab,
              child: SafeArea(
                bottom: false,
                child: RecipeTextScale(
                  factor: widget.store.preferences.recipeTextSize.factor,
                  child: RecipeDetail(
                    timers: _timers,
                    key: ValueKey(_selected),
                    store: widget.store,
                    recipeId: _selected!,
                    cook: _cook,
                    onControlsHeight: (height) {
                      if (mounted && _cookFooterHeight != height) {
                        _cookFooterHeight = height;
                        _updateCookInset();
                      }
                    },
                    showControls: true,
                    systemBottomInset: MediaQuery.viewPaddingOf(context).bottom,
                    onBack: () => _recipesNavigator.currentState?.maybePop(),
                    onActions: () {
                      final recipe = widget.store.summaries
                          .where((r) => r.id == _selected)
                          .firstOrNull;
                      if (recipe != null) {
                        _recipeActions(context, recipe, insideRecipe: true);
                      }
                    },
                    onEdit: () => _openEditor(context, recipeId: _selected),
                    onEditNutrition: () => _openEditor(
                      context,
                      recipeId: _selected,
                      initialNutritionFocus: 'nutrition',
                    ),
                    onSetNutritionServings: () => _openEditor(
                      context,
                      recipeId: _selected,
                      initialNutritionFocus: 'servings',
                    ),
                    onEstimateNutrition: () =>
                        _estimateNutrition(context, recipeId: _selected),
                    nutritionStatus: _nutrition.status(_selected!),
                    onCancelNutrition: () => _nutrition.cancel(_selected!),
                    onSource: widget.platform.openSource,
                    onAddToShopping: () =>
                        _recipeAction(context, _selected!, 'shopping'),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
    ShoppingScreen(
      controller: _shoppingScroll,
      store: widget.store,
      onSaveText: (shoppingContext) => _export(
        shoppingContext,
        () => _exports.shopping(widget.store.shopping, widget.store.summaries),
      ),
    ),
    SettingsScreen(
      controller: _settingsScroll,
      onLibrary: () => Navigator.of(context, rootNavigator: true).push<void>(
        cookdexRoute<void>(
          context,
          builder: (_) => LibraryScreen(
            store: widget.store,
            onOpenRecipe: (libraryContext, id) =>
                _pushRecipe(libraryContext, id),
          ),
        ),
      ),
      onGitHub: () => _openGitHub(context),
      onShareCookdex: () => _shareCookdex(context),
      readHasPrevious: () => widget.store.hasPrevious,
      recoveryChanges: widget.store,
      busy: _restoring,
      syncSummary:
          '${_sync?.summary ?? 'Off'}${widget.store.conflicts.isEmpty ? '' : ' · ${widget.store.conflicts.length} conflicts'}',
      syncChanges: _sync,
      readSyncSummary: () =>
          '${_sync?.summary ?? 'Off'}${widget.store.conflicts.isEmpty ? '' : ' · ${widget.store.conflicts.length} conflicts'}',
      onSync: _sync == null ? null : () => _openSync(context),
      onDownloadRecipeZip: _session == null ? null : () => _backup(context),
      onRestoreRecipeZip: () => _restore(context),
      onSnapshots: _session == null ? null : () => _openSnapshots(context),
      snapshotsFailing: _snapshotsFailing,
      onRecoverPreviousSave: _session == null ? null : () => _recover(context),
      onSaveReadableCookbook: () => _saveCookbook(context),
      onSmartImportSettings: () => openSmartSettings(
        context,
        service: _smart,
        preferences: widget.store.preferences,
        openUrl: widget.platform.openSource,
      ),
      onGeminiKey: () => _openKey(context),
      onSmartCreateSettings: () => _createSettings(context),
      onSousChefSettings: () => _sousChefSettings(context),
      onStaples: () => openStaples(context, store: widget.store),
      shoppingKeepAwake: widget.store.preferences.shoppingKeepAwake,
      onShoppingKeepAwake: widget.store.preferences.setShoppingKeepAwake,
      stepTimers: widget.store.preferences.stepTimers,
      onStepTimers: widget.store.preferences.setStepTimers,
      timerAudio: _timerAudio,
      recipeTextScale: widget.store.preferences.recipeTextSize.factor,
      onRecipeTextScale: (factor) => widget.store.preferences.setRecipeTextSize(
        RecipeTextSize.values.firstWhere((s) => s.factor == factor),
      ),
      isAndroid: widget.platform.isAndroid,
      themeMode: widget.store.preferences.themeMode,
      onThemeMode: widget.store.preferences.setThemeMode,
      wallpaperColors: widget.store.preferences.wallpaperColors,
      onWallpaperColors: widget.store.preferences.setWallpaperColors,
      version: 'Version unavailable',
      installedVersion: _installedVersion,
      updateSettings: UpdateSettingsPanel(
        controller: _updates,
        openPage: widget.platform.openSource,
      ),
      onHowCookdexWorks: () => _openHelp(context),
    ),
  ];
}

class _RecipeBackScope extends StatelessWidget {
  const _RecipeBackScope({required this.tab, required this.child});
  final ValueNotifier<int> tab;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: tab,
    child: child,
    builder: (context, index, child) =>
        PopScope(canPop: index == 0, child: child!),
  );
}

class _OverlayObserver extends NavigatorObserver {
  _OverlayObserver(this.changed);
  final void Function(bool) changed;
  final Set<Route<dynamic>> _routes = {};
  void _notify() => scheduleMicrotask(() => changed(_routes.length > 1));
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    _notify();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _notify();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _notify();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _routes.remove(oldRoute);
    if (newRoute != null) _routes.add(newRoute);
    _notify();
  }
}
