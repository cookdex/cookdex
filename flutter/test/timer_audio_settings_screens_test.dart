// Opt-in actual-app gallery. Only the Android audio channel peer is simulated
// for these interactions. No native picker or playback is represented here.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cookdex/timer_audio_settings.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'round3_device_frame.dart';
import 'support/timer_audio_fixture.dart';
import 'timers_capture.dart' show loadTimerCaptureFonts;

void main() {
  final enabled = Platform.environment['TIMER_AUDIO_SCREENS'] == '1';
  final output = Directory(
    Platform.environment['TIMER_AUDIO_OUTPUT'] ??
        '../artifacts/round-e/timer-audio-screens-01',
  );
  setUpAll(() async {
    if (!enabled) return;
    expect(
      await output.exists(),
      isFalse,
      reason: 'Select a fresh output folder.',
    );
    await output.create(recursive: true);
  });
  for (final dark in [false, true]) {
    for (final (profile, size, scale) in [
      ('small-320', const Size(320, 800), 1.0),
      ('phone-390', const Size(390, 844), 1.0),
      ('large-390', const Size(390, 844), 1.5),
      ('tablet-landscape', const Size(1280, 800), 1.0),
    ]) {
      final prefix = '${dark ? 'dark' : 'light'}-$profile';
      testWidgets('Timer audio gallery $prefix', (tester) async {
        await loadTimerCaptureFonts(tester, windows: false);
        final oldPlatform = debugDefaultTargetPlatformOverride;
        final oldShadows = debugDisableShadows;
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        debugDisableShadows = false;
        try {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          final tablet = size.width >= 600;
          round3SystemInsets(tester, tablet: tablet);
          final fixture = TimerAudioFixture(tester);
          await fixture.mount(dark: dark, tablet: tablet, large: scale > 1);
          await fixture.openSettings();
          await Scrollable.ensureVisible(
            tester.element(find.text('Cook mode')),
            alignment: .12,
          );
          await tester.pumpAndSettle();

          Future<void> capture(String state, {required bool sheet}) async {
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: state);
            final content = sheet
                ? find.byType(BottomSheet)
                : find.byKey(const PageStorageKey('settings'));
            final names = sheet
                ? [
                    'Timer sound',
                    TimerAudioSettings.chimeName,
                    'Choose from phone',
                    if (fixture.customName != null) fixture.customName!,
                  ]
                : [
                    'Cook mode',
                    'Step timers',
                    'Timer sound',
                    fixture.customName ?? TimerAudioSettings.chimeName,
                    'Timer volume',
                    'Compared with your phone’s alarm volume. Timers still ring on silent.',
                    'Quiet',
                    'Full',
                  ];
            final bounds = tester.getRect(content).inflate(.5);
            for (final name in names) {
              final finder = find.descendant(
                of: content,
                matching: find.text(name),
              );
              // Labels can span a row. Its center may be under the sheet
              // handle's transparent tap target while all glyphs remain visible.
              expect(finder, findsOneWidget, reason: '$state $name');
              final rect = tester.getRect(finder);
              expect(
                bounds.contains(rect.topLeft) &&
                    bounds.contains(rect.bottomRight),
                isTrue,
                reason: name,
              );
            }
            final targets = sheet
                ? find
                      .descendant(of: content, matching: find.byType(ListTile))
                      .evaluate()
                      .map(
                        (element) =>
                            find.byElementPredicate((e) => e == element),
                      )
                : [fixture.soundRow, fixture.slider];
            for (final target in targets) {
              expect(target.hitTestable(), findsOneWidget, reason: state);
              final rect = tester.getRect(target);
              expect(rect.width, greaterThanOrEqualTo(48));
              expect(rect.height, greaterThanOrEqualTo(48));
            }
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(fixture.frame),
            );
            expect(boundary.size, size);
            await tester.runAsync(() async {
              final file = File('${output.path}/$prefix-$state.png');
              expect(await file.exists(), isFalse);
              final image = await boundary.toImage();
              try {
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await file.writeAsBytes(
                  bytes!.buffer.asUint8List(),
                  flush: true,
                );
              } finally {
                image.dispose();
              }
            });
          }

          expect(tester.widget<Slider>(fixture.slider).value, 1);
          await capture('settings-chime-full', sheet: false);
          await fixture.openSound();
          await capture('choose-chime', sheet: true);
          if (profile == 'phone-390' || tablet) {
            fixture.nextPick = 'Morning bells';
            await fixture.tap(find.text('Choose from phone'));
            await tester.tap(fixture.slider);
            await tester.pumpAndSettle();
            expect(fixture.volume, .5);
            await capture('settings-phone-mid', sheet: false);
            await fixture.openSound();
            await capture('choose-phone', sheet: true);
          }
        } finally {
          debugDefaultTargetPlatformOverride = oldPlatform;
          debugDisableShadows = oldShadows;
          tester.view.reset();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        }
      }, skip: !enabled);
    }
  }
}
