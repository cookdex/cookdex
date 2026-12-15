import 'package:cookdex/import_service.dart';
import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/sous_chef_preferences.dart';
import 'package:cookdex/sous_chef_protocol.dart';
import 'package:cookdex/ui/sous_chef_settings_screen.dart';
import 'package:cookdex/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Service implements ImportService {
  @override
  final _Platform platform = _Platform();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Platform implements ImportPlatform {
  bool hasKey = false;
  int settingsReads = 0;
  bool settingsFail = false;
  @override
  Future<SmartImportSettings> settings() async {
    settingsReads++;
    if (settingsFail) throw StateError('Synthetic key status failure');
    return SmartImportSettings(hasKey: hasKey, model: 'synthetic-import-model');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _prompts = SousChefPrompts(
  chat: 'Synthetic chat rules.\nKeep the original recipe as context.',
  build: 'Synthetic build rules.\nReturn the reviewed recipe.',
);

Future<void> _mount(
  WidgetTester tester,
  LocalPreferences preferences, {
  _Service? service,
  Future<void> Function(BuildContext)? onKey,
  Size size = const Size(390, 844),
  double textScale = 1,
  bool light = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: cookdexTheme(colors: light ? cookdexLightColors : cookdexColors)
          .copyWith(platform: TargetPlatform.android),
      home: SousChefSettingsScreen(
        preferences: preferences,
        service: service ?? _Service(),
        onKey: onKey ?? (_) async {},
        prompts: _prompts,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

void main() {
  testWidgets(
    'visibility and kitchen notes save independently with a grapheme limit',
    (tester) async {
      final preferences = LocalPreferences.memory();
      addTearDown(preferences.dispose);
      await _mount(tester, preferences);
      expect(find.text('No key saved'), findsOneWidget);
      expect(
        find.text(
          "Adds Ask Sous Chef to a recipe's ⋮ menu and to press and hold in your recipe list.",
        ),
        findsOneWidget,
      );
      final notes = _field('About your kitchen');
      await tester.enterText(notes, 'A small oven. Cooking for two.');
      await tester.pump();
      expect(
        preferences.sousChef.kitchenNotes,
        'A small oven. Cooking for two.',
      );
      final text = '${List.filled(499, 'a').join()}👨‍👩‍👧‍👦Z';
      await tester.enterText(notes, text);
      await tester.pump();
      expect(preferences.sousChef.kitchenNotes.characters.length, 500);
      expect(preferences.sousChef.kitchenNotes, endsWith('👨‍👩‍👧‍👦'));
      expect(find.text('500/500'), findsOneWidget);
      await _tap(tester, 'Show Sous Chef');
      expect(preferences.sousChef.show, isFalse);
      expect(preferences.sousChef.kitchenNotes.characters.length, 500);
      expect(
        preferences.sousChef.chatModel,
        SousChefPreferences.recommendedModel,
      );
      expect(preferences.sousChef.buildThinking, 'high');
      preferences.setSousChef(
        preferences.sousChef.copyWith(kitchenNotes: 'New notes'),
      );
      await tester.pump();
      expect(tester.widget<TextField>(notes).controller!.text, 'New notes');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('model choices are independent and reset waits for Save', (
    tester,
  ) async {
    final preferences = LocalPreferences.memory();
    addTearDown(preferences.dispose);
    preferences.setSousChef(
      preferences.sousChef.copyWith(
        kitchenNotes: 'A small oven.',
        chatModel: 'synthetic-chat',
        chatThinking: 'medium',
        chatRecommended: false,
        buildModel: 'synthetic-build',
        buildThinking: 'low',
        buildRecommended: false,
      ),
    );
    await _mount(tester, preferences, size: const Size(320, 800), textScale: 2);
    await _tap(tester, 'Chat');
    await _tap(tester, 'Reset to default');
    expect(preferences.sousChef.chatModel, 'synthetic-chat');
    await _tap(tester, 'Cancel');
    expect(preferences.sousChef.chatThinking, 'medium');
    await _tap(tester, 'Chat');
    await _tap(tester, 'Reset to default');
    await _tap(tester, 'Save');
    expect(
      preferences.sousChef.chatModel,
      SousChefPreferences.recommendedModel,
    );
    expect(preferences.sousChef.chatThinking, 'high');
    expect(preferences.sousChef.chatRecommended, isTrue);
    expect(preferences.sousChef.buildModel, 'synthetic-build');
    expect(preferences.sousChef.buildThinking, 'low');
    await _tap(tester, 'Make it a recipe');
    final custom = _field('Model ID');
    await tester.ensureVisible(custom);
    await tester.pumpAndSettle();
    await tester.enterText(custom, ' another-build-model ');
    await _tap(tester, 'Save');
    expect(preferences.sousChef.buildModel, 'another-build-model');
    expect(preferences.sousChef.buildRecommended, isFalse);
    expect(preferences.sousChef.chatRecommended, isTrue);
    expect(preferences.sousChef.kitchenNotes, 'A small oven.');
    expect(tester.takeException(), isNull);
  });

  testWidgets('key route refreshes status and View prompts is read-only', (
    tester,
  ) async {
    final preferences = LocalPreferences.memory();
    addTearDown(preferences.dispose);
    final service = _Service();
    service.platform.settingsFail = true;
    var opens = 0;
    await _mount(
      tester,
      preferences,
      service: service,
      onKey: (_) async {
        opens++;
        service.platform.settingsFail = false;
        service.platform.hasKey = true;
      },
    );
    expect(find.text('Key status unavailable'), findsOneWidget);
    await _tap(tester, 'Gemini key');
    expect(opens, 1);
    expect(service.platform.settingsReads, 2);
    expect(find.text('Key saved on this device'), findsOneWidget);
    final before = preferences.sousChef.toJson();
    await _tap(tester, 'View prompts');
    expect(find.byType(SelectableText), findsNWidgets(2));
    expect(find.text(_prompts.chat), findsOneWidget);
    expect(find.text(_prompts.build), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      findsNothing,
    );
    await _tap(tester, 'Close');
    expect(preferences.sousChef.toJson(), before);
    expect(service.platform.settingsReads, 2);
    expect(tester.takeException(), isNull);
  });

  for (final light in [false, true]) {
    for (final profile in [
      (const Size(320, 740), 1.0),
      (const Size(390, 844), 1.5),
      (const Size(1280, 800), 1.0),
    ]) {
      testWidgets('settings remain reachable at $profile, light=$light', (
        tester,
      ) async {
        final preferences = LocalPreferences.memory();
        addTearDown(preferences.dispose);
        preferences.setSousChef(
          preferences.sousChef.copyWith(
            kitchenNotes: 'Small oven. No microwave. Cooking for two.',
            chatModel: 'synthetic-custom-chat-model-with-a-long-name',
            chatRecommended: false,
          ),
        );
        await _mount(
          tester,
          preferences,
          size: profile.$1,
          textScale: profile.$2,
          light: light,
        );
        await _tap(tester, 'View prompts');
        await _tap(tester, 'Close');
        await _tap(tester, 'Show Sous Chef');
        expect(preferences.sousChef.show, isFalse);
        final viewport = find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .first;
        expect(tester.getRect(viewport).width, profile.$1.width);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
