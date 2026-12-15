import 'package:cookdex/timer_audio_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';

import 'support/timer_audio_fixture.dart';

Future<TimerAudioFixture> _app(
  WidgetTester tester, {
  bool android = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final fixture = TimerAudioFixture(tester);
  await fixture.mount(android: android);
  expect(fixture.methods, isEmpty);
  return fixture;
}

void main() {
  testWidgets(
    'timer volume uses the outline track and 20 intervals without tick marks in both themes',
    (tester) async {
      final fixture = await _app(tester);
      fixture.volume = .5;
      await fixture.openSettings();
      for (final (mode, brightness) in [
        (ThemeMode.light, Brightness.light),
        (ThemeMode.dark, Brightness.dark),
      ]) {
        fixture.preferences.setThemeMode(mode);
        await tester.pumpAndSettle();
        final slider = tester.widget<Slider>(fixture.slider);
        final context = tester.element(fixture.slider);
        final colors = Theme.of(context).colorScheme;
        final track = SliderTheme.of(context);
        expect(colors.brightness, brightness);
        expect(slider.value, .5);
        expect(slider.divisions, 20);
        expect(track.inactiveTrackColor, colors.outline);
        expect(track.tickMarkShape, same(SliderTickMarkShape.noTickMark));
      }
    },
  );

  testWidgets('Android shows native sound and volume under Step timers', (
    tester,
  ) async {
    final fixture = await _app(tester);
    await fixture.openSettings();
    expect(fixture.methods, ['audioSettings']);
    expect(find.text(TimerAudioSettings.chimeName), findsOneWidget);
    expect(tester.widget<Slider>(fixture.slider).value, 1);
    expect(
      tester.widget<Slider>(fixture.slider).semanticFormatterCallback!(0),
      'Quiet',
    );
    expect(
      find.text(
        'Compared with your phone’s alarm volume. Timers still ring on silent.',
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(find.text('Step timers')).dy,
      lessThan(tester.getTopLeft(fixture.soundRow).dy),
    );
    expect(
      tester.getBottomLeft(fixture.soundRow).dy,
      lessThan(tester.getTopLeft(fixture.slider).dy),
    );
    await fixture.tap(find.text('Step timers'));
    expect(fixture.preferences.stepTimers, isFalse);
    expect(fixture.methods, ['audioSettings']);
    expect(tester.widget<Slider>(fixture.slider).onChanged, isNotNull);
  });

  testWidgets('Android picker cancellation, phone name, and return to chime', (
    tester,
  ) async {
    final fixture = await _app(tester);
    await fixture.openSettings();
    await fixture.openSound();
    final sheet = find.byType(BottomSheet);
    Finder choice(String name) =>
        find.descendant(of: sheet, matching: find.text(name));
    expect(choice(TimerAudioSettings.chimeName), findsOneWidget);
    await fixture.tap(choice('Choose from phone'));
    expect(fixture.methods, ['audioSettings', 'pickTimerSound']);
    expect(find.text(TimerAudioSettings.chimeName), findsOneWidget);

    fixture.nextPick = 'Morning bells';
    await fixture.openSound();
    await fixture.tap(choice('Choose from phone'));
    expect(
      find.descendant(
        of: fixture.soundRow,
        matching: find.text('Morning bells'),
      ),
      findsOneWidget,
    );
    await fixture.openSound();
    expect(choice('Morning bells'), findsOneWidget);
    await fixture.tap(choice(TimerAudioSettings.chimeName));
    expect(fixture.methods.last, 'resetTimerSound');
    expect(find.text(TimerAudioSettings.chimeName), findsOneWidget);
    expect(find.text('Morning bells'), findsNothing);
  });

  testWidgets(
    'slider drags stay local until release and preview stops on leaving Settings',
    (tester) async {
      final fixture = await _app(tester);
      await fixture.openSettings();
      await tester.ensureVisible(fixture.slider);
      await tester.pumpAndSettle();
      final rect = tester.getRect(fixture.slider);
      final drag = await tester.startGesture(rect.center);
      await drag.moveTo(rect.centerLeft - const Offset(20, 0));
      await tester.pump();
      expect(tester.widget<Slider>(fixture.slider).value, 0);
      expect(fixture.methods, ['audioSettings']);
      await drag.up();
      await tester.pumpAndSettle();
      expect(fixture.calls.last.arguments, {'volume': 0.0});
      await fixture.tab('Recipes');
      expect(fixture.methods, [
        'audioSettings',
        'setTimerVolume',
        'stopTimerPreview',
      ]);
      await fixture.openSettings();
      expect(tester.widget<Slider>(fixture.slider).value, 0);
      expect(fixture.methods.last, 'audioSettings');
    },
  );

  testWidgets(
    'background and disposal stop previews, and failed saves restore the slider',
    (tester) async {
      final fixture = await _app(tester);
      await fixture.openSettings();
      Future<void> releaseAt(double value) async {
        final slider = tester.widget<Slider>(fixture.slider);
        slider.onChanged!(value);
        slider.onChangeEnd!(value);
        await tester.pumpAndSettle();
      }

      await releaseAt(.5);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(fixture.methods.last, 'stopTimerPreview');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      fixture.failingMethod = 'setTimerVolume';
      await releaseAt(.75);
      expect(tester.widget<Slider>(fixture.slider).value, .5);
      expect(find.text('Could not set timer volume.'), findsOneWidget);
      fixture.failingMethod = null;
      await releaseAt(1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(fixture.methods.last, 'stopTimerPreview');
    },
  );

  testWidgets(
    'failed audio read can be retried; refreshed native fallback reaches the row',
    (tester) async {
      final fixture = await _app(tester);
      fixture.failingMethod = 'audioSettings';
      await fixture.openSettings();
      expect(find.text('Could not load. Tap to retry.'), findsOneWidget);
      expect(tester.widget<Slider>(fixture.slider).onChanged, isNull);
      fixture.failingMethod = null;
      fixture.customName = 'Bell';
      await fixture.tap(fixture.soundRow);
      expect(find.text('Bell'), findsOneWidget);
      await fixture.tab('Recipes');
      fixture.customName = null;
      await fixture.openSettings();
      expect(find.text(TimerAudioSettings.chimeName), findsOneWidget);
      expect(fixture.methods, [
        'audioSettings',
        'audioSettings',
        'audioSettings',
      ]);
    },
  );

  testWidgets(
    'Windows Settings omits the audio rows and makes no audio calls',
    (tester) async {
      final fixture = await _app(tester, android: false);
      await fixture.openSettings();
      expect(find.text('Step timers'), findsOneWidget);
      expect(find.text('Timer sound'), findsNothing);
      expect(find.text('Timer volume'), findsNothing);
      expect(fixture.methods, isEmpty);
    },
  );

  testWidgets(
    '320 dp at double text keeps long phone names, sheet actions and slider reachable',
    (tester) async {
      await tester.runAsync(() async {
        final font = FontLoader('Roboto')
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Medium.ttf'));
        await font.load();
      });
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final fixture = await _app(tester);
      tester.view.physicalSize = const Size(320, 800);
      fixture.customName = 'Early morning bells in the garden';
      await tester.pumpAndSettle();
      await fixture.openSettings();
      await tester.ensureVisible(fixture.slider);
      await tester.pumpAndSettle();
      expect(fixture.slider.hitTestable(), findsOneWidget);
      expect(tester.getSize(fixture.slider).height, greaterThanOrEqualTo(48));
      await fixture.openSound();
      final choice = find.text('Choose from phone');
      expect(choice.hitTestable(), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(fixture.customName!),
        ),
        findsOneWidget,
      );
      await fixture.tap(choice);
      expect(tester.takeException(), isNull);
    },
  );
}
