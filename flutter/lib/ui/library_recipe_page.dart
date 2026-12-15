import 'package:flutter/material.dart';

import '../app_platform.dart';
import '../cook_controller.dart';
import '../kitchen_timers.dart';
import '../recipe_store.dart';
import '../nutrition_presentation.dart';
import 'app_navigation.dart';
import 'recipe_detail.dart';
import 'window_size.dart';

/// An ordinary recipe route above Library, with its own cooking state.
class LibraryRecipePage extends StatefulWidget {
  const LibraryRecipePage({
    super.key,
    required this.store,
    required this.recipeId,
    this.backTooltip = 'Back to Library',
    this.onDestinationSelected,
    required this.platform,
    required this.onEdit,
    required this.onActions,
    this.onActionsWithContext,
    required this.onAddToShopping,
    this.onEstimateNutrition,
    this.onEditNutrition,
    this.onSetNutritionServings,
    this.nutritionStatus = const NutritionEstimateStatus.idle(),
    this.onCancelNutrition,
    this.timers,
  });
  final RecipeStore store;
  final KitchenTimers? timers;
  final String recipeId;
  final String backTooltip;
  final ValueChanged<int>? onDestinationSelected;
  final AppPlatform platform;
  final VoidCallback onEdit;
  final VoidCallback? onEstimateNutrition,
      onEditNutrition,
      onSetNutritionServings,
      onCancelNutrition;
  final NutritionEstimateStatus nutritionStatus;
  final ValueChanged<int> onActions, onAddToShopping;
  final void Function(int scale, int? step)? onActionsWithContext;
  @override
  State<LibraryRecipePage> createState() => _LibraryRecipePageState();
}

class _LibraryRecipePageState extends State<LibraryRecipePage>
    with WidgetsBindingObserver {
  late final _cook = CookController(
    preferences: widget.store.preferences,
    setWake: widget.platform.setKeepScreenOn,
  );
  bool _resumed = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _visibility();
  }

  void _visibility() => _cook.setVisibility(
    visible: true,
    resumed: _resumed,
    obscured: ModalRoute.of(context)?.isCurrent != true,
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visibility();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cook.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onSelect = widget.onDestinationSelected;
    final compact = WindowSizeClass.of(context) == WindowSizeClass.compact;
    final detail = SafeArea(
      bottom: onSelect == null,
      child: RecipeTextScale(
        factor: widget.store.preferences.recipeTextSize.factor,
        child: RecipeDetail(
          timers: widget.timers,
          backTooltip: widget.backTooltip,
          store: widget.store,
          recipeId: widget.recipeId,
          cook: _cook,
          systemBottomInset: onSelect == null
              ? 0
              : MediaQuery.viewPaddingOf(context).bottom,
          onBack: () => Navigator.of(context).maybePop(),
          onActions: () => widget.onActionsWithContext != null
              ? widget.onActionsWithContext!(
                  _cook.scale,
                  _cook.active ? _cook.step : null,
                )
              : widget.onActions(_cook.scale),
          onEdit: widget.onEdit,
          onEstimateNutrition: widget.onEstimateNutrition,
          nutritionStatus: widget.nutritionStatus,
          onCancelNutrition: widget.onCancelNutrition,
          onEditNutrition: widget.onEditNutrition,
          onSetNutritionServings: widget.onSetNutritionServings,
          onSource: widget.platform.openSource,
          onAddToShopping: () => widget.onAddToShopping(_cook.scale),
        ),
      ),
    );
    if (onSelect == null) return Scaffold(body: detail);
    return Scaffold(
      body: Row(
        children: [
          if (!compact)
            AppNavigation(
              store: widget.store,
              selected: 0,
              onSelect: onSelect,
              rail: true,
            ),
          Expanded(child: detail),
        ],
      ),
      bottomNavigationBar:
          compact && MediaQuery.viewInsetsOf(context).bottom == 0
          ? ListenableBuilder(
              listenable: _cook,
              builder: (_, _) => AppNavigation(
                store: widget.store,
                selected: 0,
                onSelect: onSelect,
                cooking: _cook.active,
              ),
            )
          : null,
    );
  }
}
