import 'package:cookdex/kitchen_timers.dart';
import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/recipe_store.dart';
import 'package:cookdex/timer_audio_settings.dart';
import 'package:cookdex/ui/app.dart';
import 'package:cookdex/ui/app_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../final_pass_screenshots_test.dart' show ScreenshotPlatform;
import '../round3_device_frame.dart';
import '../timers_capture.dart';

/// Actual app shell and Settings, with an in-memory repository and a synthetic
/// Android channel peer standing in for the OS picker and alarm player.
class TimerAudioFixture {
  TimerAudioFixture(this.tester);
  final WidgetTester tester;
  final frame = GlobalKey();
  final preferences = LocalPreferences.memory();
  final calls = <MethodCall>[];
  String? customName, nextPick, failingMethod;
  double volume = 1;
  static const _channel = MethodChannel(KitchenTimers.channelName);

  Iterable<String> get methods => calls.map((call) => call.method);
  Finder get soundRow => find.byKey(const Key('timer-sound-row'));
  Finder get slider => find.byKey(const Key('timer-volume-slider'));

  Future<Object?> _handle(MethodCall call) async {
    calls.add(call);
    if (call.method == failingMethod) throw PlatformException(code: 'failed');
    switch (call.method) {
      case 'audioSettings':
        break;
      case 'pickTimerSound':
        if (nextPick == null) return null;
        customName = nextPick;
      case 'resetTimerSound':
        customName = null;
      case 'setTimerVolume':
        volume = call.arguments['volume'] as double;
      case 'stopTimerPreview':
        return null;
      default:
        throw StateError('Unexpected timer method ${call.method}');
    }
    return {
      'soundName': customName ?? TimerAudioSettings.chimeName,
      'custom': customName != null,
      'volume': volume,
    };
  }

  Future<void> mount({
    bool android = true,
    bool dark = false,
    bool tablet = false,
    bool large = false,
  }) async {
    preferences.themeMode = dark ? ThemeMode.dark : ThemeMode.light;
    if (large) preferences.recipeTextSize = RecipeTextSize.large;
    final store = RecipeStore(TimerCaptureRepository(), preferences);
    await store.initialize();
    final timers = KitchenTimers.memory(automatic: false);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, _handle);
    addTearDown(() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      messenger.setMockMethodCallHandler(_channel, null);
      timers.dispose();
      store.dispose();
      preferences.dispose();
    });
    await tester.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: round3DeviceFrame(
          CookdexApp(
            store: store,
            platform: ScreenshotPlatform(android),
            timers: timers,
          ),
          dark: dark,
          tablet: tablet,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(Finder finder) async {
    if (finder.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
    }
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> tab(String label) => tap(
    find
        .descendant(of: find.byType(AppNavigation), matching: find.text(label))
        .hitTestable()
        .last,
  );

  Future<void> openSettings() => tab('Settings');

  Future<void> openSound() => tap(soundRow);
}
