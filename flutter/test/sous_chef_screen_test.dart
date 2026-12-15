import 'dart:async';

import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/sous_chef_controller.dart';
import 'package:cookdex/sous_chef_preferences.dart';
import 'package:cookdex/sous_chef_protocol.dart';
import 'package:cookdex/ui/components.dart';
import 'package:cookdex/ui/pixel_scroll.dart';
import 'package:cookdex/ui/sous_chef_screen.dart';
import 'package:cookdex/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recipe_store_test.dart' show recipe;

class _Model implements SousChefModel {
  final replies = StreamController<SousChefEvent>.broadcast();
  final requests = <SousChefChatRequest>[];
  int sent = 0;

  @override
  Stream<SousChefEvent> chat(
    SousChefChatRequest request,
    SousChefCancel cancellation,
  ) {
    sent++;
    requests.add(request);
    return replies.stream;
  }

  @override
  Future<Map<String, dynamic>> build(
    SousChefBuildRequest request,
    SousChefCancel cancellation,
  ) => throw StateError('The screen does not build recipes.');
}

void main() {
  late LocalPreferences preferences;
  late SousChefSession session;
  late _Model model;
  late List<(SousChefMake, SousChefProposal?)> builds;
  int photos = 0, settings = 0, pasted = 0;

  setUp(() {
    preferences = LocalPreferences.memory();
    model = _Model();
    builds = [];
    photos = settings = pasted = 0;
    session = SousChefSession(
      recipeId: 'rolls',
      recipeTitle: 'Cinnamon Rolls',
      preferences: preferences,
      model: model,
      prompts: SynchronousFuture(
        const SousChefPrompts(chat: 'Chat', build: 'Build'),
      ),
      readRecipe: () async => recipe('rolls', title: 'Cinnamon Rolls'),
      exporter: (_) async => 'Cinnamon Rolls',
      scaleQuantities: (_, scale) async => [scale == 4 ? '2/3 cup' : '1/6 cup'],
    );
  });

  tearDown(() async {
    session.dispose();
    preferences.dispose();
    await model.replies.close();
  });

  Future<void> mount(
    WidgetTester tester, {
    double width = 390,
    double height = 780,
    double textScale = 1,
    bool windows = false,
    bool imagePaste = false,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: cookdexTheme().copyWith(
          platform: windows ? TargetPlatform.windows : TargetPlatform.android,
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: SousChefScreen(
          session: session,
          preferences: preferences,
          onPhotos: (_) {
            photos++;
          },
          onSettings: (_) {
            settings++;
          },
          onBuild: (_, make, {proposal}) {
            builds.add((make, proposal));
          },
          onPastePhotos: imagePaste
              ? () async {
                  pasted++;
                  return false;
                }
              : null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  testWidgets('reopened chat refreshes its context strip and next send', (
    tester,
  ) async {
    session.updateContext('Cinnamon Rolls', 4, 1);
    session.messages.add(
      SousChefMessage(
        id: 'retained-answer',
        role: SousChefRole.chef,
        text: 'A retained answer.',
      ),
    );
    await mount(tester);
    expect(find.text('Cinnamon Rolls · 2× · Step 2'), findsOneWidget);
    await finish(tester);
    session.updateContext('Cinnamon Rolls', 1, 0);
    await mount(tester);
    expect(find.text('Cinnamon Rolls · 0.5× · Step 1'), findsOneWidget);
    expect(find.text('Cinnamon Rolls · 2× · Step 2'), findsNothing);
    expect(find.text('A retained answer.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'What should I look for?');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    expect(model.requests, hasLength(1));
    final context =
        (model.requests.single.body['input'] as List)
                .first['content'][0]['text']
            as String;
    expect(context, contains('Viewing 0.5×'));
    expect(
      context,
      contains('Ingredients shown at 0.5×:\n- ⅙ cup cream [fresh]'),
    );
    expect(context, contains('Current step 1 of 2:\nMix'));
    model.replies.add(const SousChefCompleted());
    await tester.pumpAndSettle();
    await finish(tester);
  });

  testWidgets(
    'empty starters fill and focus without sending at narrow large text',
    (tester) async {
      preferences.setSousChef(
        const SousChefPreferences(kitchenNotes: 'Oven runs hot.'),
      );
      await mount(tester, width: 320, textScale: 1.5);
      expect(find.text('Kitchen notes on: Oven runs hot.'), findsOneWidget);
      await tester.tap(find.text('Edit'));
      await tester.tap(find.byTooltip('Add photos'));
      expect(settings, 1);
      expect(photos, 1);
      expect(model.sent, 0);
      await tester.ensureVisible(find.text('Explain a step'));
      await tester.tap(find.text('Explain a step'));
      await tester.pump();
      expect(session.composerText, 'Explain step ');
      expect(model.sent, 0);
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('sous-chef-composer')),
      );
      expect(field.focusNode!.hasFocus, isTrue);
      expect(field.controller!.selection.baseOffset, 'Explain step '.length);
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );

  testWidgets(
    'toolbar keeps latest proposal context without the suggestion header',
    (tester) async {
      const proposal = SousChefProposal(
        make: SousChefMake.newRecipe,
        suggestedTitle: 'Pumpkin Cinnamon Rolls',
        changes: ['Add pumpkin'],
      );
      session.messages.addAll([
        SousChefMessage(
          id: 'old',
          role: SousChefRole.chef,
          text: 'An old proposal.',
          proposal: proposal,
        ),
        SousChefMessage(
          id: 'new',
          role: SousChefRole.chef,
          text: 'Add **¾ cup pumpkin purée**.',
          proposal: proposal,
        ),
      ]);
      await mount(tester);
      expect(find.text('Make it a recipe'), findsOneWidget);
      await tester.tap(find.byTooltip('More choices'));
      await tester.pumpAndSettle();
      expect(find.text('Sous Chef suggests a new recipe'), findsOneWidget);
      expect(find.text('Pumpkin Cinnamon Rolls'), findsOneWidget);
      await tester.tap(find.text('Update this recipe'));
      await tester.pumpAndSettle();
      expect(builds.single, (SousChefMake.update, proposal));
      await tester.tap(find.byTooltip('Make it a recipe'));
      await tester.pumpAndSettle();
      expect(find.text('Sous Chef suggests a new recipe'), findsNothing);
      expect(find.text('Pumpkin Cinnamon Rolls'), findsOneWidget);
      await tester.tap(find.text('New recipe'));
      await tester.pumpAndSettle();
      expect(builds.last, (SousChefMake.newRecipe, proposal));
      await finish(tester);
    },
  );

  testWidgets('toolbar still builds without a proposal marker', (tester) async {
    session.messages.add(
      SousChefMessage(
        id: 'answer',
        role: SousChefRole.chef,
        text: 'Use less flour.',
      ),
    );
    await mount(tester);
    await tester.tap(find.byTooltip('Make it a recipe'));
    await tester.pumpAndSettle();
    expect(find.text('A separate recipe'), findsOneWidget);
    expect(find.text('Sous Chef suggests a new recipe'), findsNothing);
    await tester.tap(find.text('New recipe'));
    await tester.pumpAndSettle();
    expect(builds.single, (SousChefMake.newRecipe, null));
    await finish(tester);
  });

  testWidgets(
    'Windows Enter sends, Stop preserves text, and image paste falls back to text',
    (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.getData') {
            return {'text': 'maple syrup'};
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await mount(tester, windows: true, imagePaste: true);
      await tester.enterText(find.byType(TextField), 'Can I use ');
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
        isTrue,
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(pasted, 1);
      expect(session.composerText, 'Can I use maple syrup');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(model.sent, 1);
      expect(find.byTooltip('Stop'), findsOneWidget);
      model.replies.add(const SousChefDelta('Use **2 tbsp**.\nMore'));
      await tester.pump();
      await tester.tap(find.byTooltip('Stop'));
      await tester.pumpAndSettle();
      expect(session.messages.last.stopped, isTrue);
      expect(session.messages.last.text, 'Use **2 tbsp**.\nMore');
      expect(find.text('Stopped'), findsOneWidget);
      await finish(tester);
    },
  );

  testWidgets(
    'new chat requires confirmation and Cancel preserves the conversation',
    (tester) async {
      session.messages.add(
        SousChefMessage(
          id: 'answer',
          role: SousChefRole.chef,
          text: 'Try less flour.',
        ),
      );
      session.setComposerText('A follow-up');
      await mount(tester);
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New chat'));
      await tester.pumpAndSettle();
      expect(
        find.text('This clears the conversation about Cinnamon Rolls.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(session.messages, hasLength(1));
      expect(session.composerText, 'A follow-up');
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New chat'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New chat'));
      await tester.pumpAndSettle();
      expect(session.messages, isEmpty);
      expect(session.composerText, isEmpty);
      await finish(tester);
    },
  );

  testWidgets('streaming keeps a scrolled-up viewport until Jump to latest', (
    tester,
  ) async {
    await mount(tester);
    await tester.enterText(find.byType(TextField), 'Explain the recipe');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    expect(model.sent, 1);
    expect(session.busy, isTrue);
    model.replies.add(
      SousChefDelta(
        '${List.filled(36, 'A long cooking instruction with some useful detail.').join('\n')}\nTail',
      ),
    );
    await tester.pump();
    await tester.pump();
    final list = find.byType(PixelSingleChildScrollView);
    final controller = tester
        .widget<PixelSingleChildScrollView>(list)
        .controller!;
    expect(controller.position.extentAfter, lessThan(2));
    await tester.drag(list, const Offset(0, 320));
    await tester.pumpAndSettle();
    final before = controller.offset;
    expect(controller.position.extentAfter, greaterThan(64));
    model.replies.add(
      const SousChefDelta('\nAnother useful instruction.\nTail'),
    );
    await tester.pump();
    await tester.pump();
    expect(controller.offset, closeTo(before, 1));
    expect(find.text('Jump to latest'), findsOneWidget);
    await tester.tap(find.text('Jump to latest'));
    await tester.pumpAndSettle();
    expect(controller.position.extentAfter, lessThan(2));
    model.replies.add(const SousChefCompleted());
    await tester.pumpAndSettle();
    await finish(tester);
  });

  testWidgets(
    'build sheet keeps long summaries scrollable and Cancel reachable',
    (tester) async {
      var cancelled = false;
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: cookdexTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showCookdexSheet<void>(
                  context,
                  child: SousChefBuildSheet(
                    sourceTitle: 'Cinnamon Rolls',
                    targetTitle: 'Pumpkin Cinnamon Rolls',
                    make: SousChefMake.newRecipe,
                    changes: List.filled(
                      8,
                      'Add **¾ cup pumpkin purée** and preserve the remaining ingredients.',
                    ),
                    onCancel: () {
                      cancelled = true;
                      Navigator.of(context).pop();
                    },
                  ),
                ),
                child: const Text('Build'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Build'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.ensureVisible(find.text('Cancel'));
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(cancelled, isTrue);
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );
}
