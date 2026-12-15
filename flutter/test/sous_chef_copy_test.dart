import 'dart:async';

import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/sous_chef_controller.dart';
import 'package:cookdex/sous_chef_protocol.dart';
import 'package:cookdex/ui/sous_chef_screen.dart';
import 'package:cookdex/ui/sous_chef_widgets.dart';
import 'package:cookdex/ui/theme.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recipe_store_test.dart' show recipe;

const _marker = '[[cookdex {"make":"update","changes":["Use less milk"]}]]';
const _question = 'Can I use less milk?\nKeep the eggs.';
const _reply = 'Use **½ cup** milk.\n- Keep the eggs.';
final _composer = find.byKey(const ValueKey('sous-chef-composer'));

class _Model implements SousChefModel {
  final requests = <SousChefChatRequest>[];
  final replies = StreamController<SousChefEvent>.broadcast(sync: true);

  @override
  Stream<SousChefEvent> chat(
    SousChefChatRequest request,
    SousChefCancel cancel,
  ) {
    requests.add(request);
    return replies.stream;
  }

  @override
  Future<Map<String, dynamic>> build(
    SousChefBuildRequest request,
    SousChefCancel cancel,
  ) => throw StateError('Copy and keyboard tests never build recipes.');
}

class _Screen {
  _Screen(this.tester, {this.windows = false}) {
    final original = recipe('synthetic-copy', title: 'Synthetic rolls');
    session = SousChefSession(
      recipeId: original.id,
      recipeTitle: original.fields.title,
      preferences: preferences,
      model: model,
      prompts: SynchronousFuture(
        const SousChefPrompts(
          chat: 'Synthetic rules',
          build: 'Synthetic build rules',
        ),
      ),
      readRecipe: () async => original,
      exporter: (_) async => 'Synthetic exported recipe',
      scaleQuantities: (_, _) async => ['2/3 cup'],
    );
  }

  final WidgetTester tester;
  final bool windows;
  final preferences = LocalPreferences.memory();
  final model = _Model();
  late final SousChefSession session;
  final clipboard = <String>[];
  final announcements = <Map<dynamic, dynamic>>[];

  Future<void> mount() async {
    await tester.binding.setSurfaceSize(
      windows ? const Size(1100, 800) : const Size(390, 844),
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      (message) async {
        if (message is Map && message['type'] == 'announce') {
          announcements.add(Map<dynamic, dynamic>.from(message));
        }
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: cookdexTheme().copyWith(
          platform: windows ? TargetPlatform.windows : TargetPlatform.android,
        ),
        home: SousChefScreen(
          session: session,
          preferences: preferences,
          onPhotos: (_) {},
          onSettings: (_) {},
          onBuild: (_, _, {proposal}) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    session.dispose();
    preferences.dispose();
    await model.replies.close();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    messenger.setMockDecodedMessageHandler<dynamic>(
      SystemChannels.accessibility,
      null,
    );
    await tester.binding.setSurfaceSize(null);
  }

  Future<void> send(String text) async {
    final before = model.requests.length;
    await tester.enterText(_composer, text);
    await tester.pump();
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == 'Send',
            ),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    expect(model.requests, hasLength(before + 1));
    expect(session.busy, isTrue);
  }

  Future<void> delta(String text) async {
    model.replies.add(SousChefDelta(text));
    await tester.pump();
  }

  Future<void> complete() async {
    model.replies.add(const SousChefCompleted());
    await tester.pumpAndSettle();
    expect(session.busy, isFalse);
  }

  Future<void> copyMessage(SousChefMessage message) async {
    final target = find.descendant(
      of: find.byKey(ValueKey('message-${message.id}')),
      matching: message.role == SousChefRole.cook
          ? find.text(message.text)
          : find.byType(SousChefReplyText),
    );
    expect(target, findsOneWidget);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.longPress(
      find.ancestor(of: target, matching: find.byType(GestureDetector)).first,
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SnackBar, 'Message copied'), findsOneWidget);
  }

  Future<void> copyConversation() async {
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy conversation'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(SnackBar, 'Conversation copied'),
      findsOneWidget,
    );
  }

  List<String> get replyAnnouncements => announcements
      .map((event) => (event['data'] as Map)['message'])
      .whereType<String>()
      .where((message) => message == 'Sous Chef replied')
      .toList();
}

void _screenTest(
  String name,
  Future<void> Function(WidgetTester, _Screen) body, {
  bool windows = false,
}) {
  testWidgets(name, (tester) async {
    final screen = _Screen(tester, windows: windows);
    try {
      await screen.mount();
      await body(tester, screen);
      expect(tester.takeException(), isNull);
    } finally {
      await screen.close();
    }
  });
}

void main() {
  _screenTest(
    'long-press copies exact cook and reply text without the action marker',
    (tester, screen) async {
      await screen.send(_question);
      await screen.delta('$_reply\n$_marker');
      await screen.complete();
      expect(screen.session.messages.last.proposal, isNotNull);
      expect(screen.clipboard, isEmpty);
      await screen.copyMessage(screen.session.messages.first);
      expect(screen.clipboard, [_question]);
      await screen.copyMessage(screen.session.messages.last);
      expect(screen.clipboard, [_question, _reply]);
      expect(
        screen.clipboard.any((text) => text.contains('[[cookdex')),
        isFalse,
      );
    },
  );

  _screenTest(
    'Copy conversation includes exact role labels and text with its confirmation',
    (tester, screen) async {
      await screen.send(_question);
      await screen.delta('$_reply\n$_marker');
      await screen.complete();
      await screen.copyConversation();
      expect(screen.clipboard, ['You\n$_question\n\nSous Chef\n$_reply']);
      expect(screen.clipboard.single, isNot(contains('[[cookdex')));
      expect(screen.clipboard.single, isNot(contains('Use less milk')));
    },
  );

  _screenTest(
    'copying a stopped reply or conversation excludes its partial marker',
    (tester, screen) async {
      await screen.send('Can I prepare this ahead?');
      await screen.delta('Prepare the dough first.\n[[co');
      await tester.tap(find.byTooltip('Stop'));
      await tester.pumpAndSettle();
      expect(screen.session.messages.last.stopped, isTrue);
      await screen.copyMessage(screen.session.messages.last);
      expect(screen.clipboard.single, 'Prepare the dough first.');
      await screen.copyConversation();
      expect(
        screen.clipboard.last,
        'You\nCan I prepare this ahead?\n\nSous Chef\nPrepare the dough first.\nStopped',
      );
      expect(screen.clipboard.any((text) => text.contains('[[co')), isFalse);
      expect(screen.replyAnnouncements, isEmpty);
    },
  );

  _screenTest(
    'Windows Shift+Enter reaches multiline input without sending and Enter sends it',
    (tester, screen) async {
      await tester.enterText(_composer, 'First lineSecond line');
      final field = tester.widget<TextField>(_composer);
      field.controller!.selection = const TextSelection.collapsed(offset: 10);
      expect(field.keyboardType, TextInputType.multiline);
      expect(field.textInputAction, TextInputAction.newline);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      try {
        expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isFalse);
        expect(screen.model.requests, isEmpty);
        // The native text-input client inserts the newline after the unhandled
        // key. Deliver that platform editing update at the selected caret.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'First line\nSecond line',
            selection: TextSelection.collapsed(offset: 11),
          ),
        );
        await tester.pump();
      } finally {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      }
      expect(screen.session.composerText, 'First line\nSecond line');
      expect(field.controller!.text, 'First line\nSecond line');
      expect(screen.model.requests, isEmpty);
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isTrue);
      await tester.pump();
      expect(screen.model.requests, hasLength(1));
      expect(screen.session.messages.first.text, 'First line\nSecond line');
      expect(field.controller!.text, isEmpty);
      final input = screen.model.requests.single.body['input'] as List;
      expect(input.last['content'], [
        {'type': 'text', 'text': 'First line\nSecond line'},
      ]);
      screen.session.stop();
      await tester.pumpAndSettle();
    },
    windows: true,
  );

  _screenTest(
    'only completion announces a reply once, never individual streamed tokens',
    (tester, screen) async {
      await screen.send('Explain the next step.');
      for (final chunk in ['Mix ', 'gently.\n', 'Then rest.\n', _marker]) {
        await screen.delta(chunk);
        expect(screen.replyAnnouncements, isEmpty);
      }
      await screen.complete();
      expect(screen.replyAnnouncements, ['Sous Chef replied']);
      final first = screen.announcements.singleWhere(
        (event) => (event['data'] as Map)['message'] == 'Sous Chef replied',
      );
      expect((first['data'] as Map)['viewId'], tester.view.viewId);
      screen.model.replies.add(const SousChefCompleted());
      screen.preferences.setSousChef(
        screen.preferences.sousChef.copyWith(kitchenNotes: 'Small oven'),
      );
      screen.session.updateContext('Synthetic rolls', 4, null);
      await tester.pumpAndSettle();
      expect(screen.replyAnnouncements, hasLength(1));
      await screen.send('And after that?');
      await screen.delta('Bake until ready.');
      expect(screen.replyAnnouncements, hasLength(1));
      await screen.complete();
      expect(screen.replyAnnouncements, [
        'Sous Chef replied',
        'Sous Chef replied',
      ]);
    },
  );
}
