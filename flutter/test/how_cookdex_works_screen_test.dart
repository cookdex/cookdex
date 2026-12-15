import 'package:cookdex/help_content.dart';
import 'package:cookdex/ui/how_cookdex_works_screen.dart';
import 'package:cookdex/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(
  WidgetTester tester, {
  Future<String> Function()? loadAppInfo,
  Future<void> Function(String)? openUrl,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      theme: cookdexTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: HowCookdexWorksScreen(
        loadAppInfo: loadAppInfo ?? () async => 'cookdex 0.9.0\nBuild: 9002',
        openUrl: openUrl ?? (_) async {},
      ),
    ),
  );
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    180,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

Future<void> _expand(WidgetTester tester, String id) async {
  final tile = find.byKey(PageStorageKey('help-$id'));
  await _reveal(tester, tile);
  await tester.tap(find.descendant(of: tile, matching: find.byType(ListTile)));
  await tester.pumpAndSettle();
}

void main() {
  test(
    'model guidance distinguishes paid recommendations, defaults and video',
    () {
      final groups = modelHelp.groups;
      expect(groups.first.paragraphs, hasLength(2));
      expect(
        groups.first.paragraphs.first,
        startsWith('• Gemini 3.5 Flash-Lite'),
      );
      expect(groups.first.paragraphs.last, startsWith('• Gemini 4 Hydrogen'));
      expect(groups[1].paragraphs[1], startsWith('• Default thinking asks'));
      expect(
        groups[1].paragraphs,
        contains(
          '• Minimal thinking: almost none. Fastest. Only Flash-Lite has it.',
        ),
      );
      expect(
        groups[2].paragraphs.first,
        '• Recipe import: Gemini 4 Hydrogen, Low thinking. Importing is mostly careful copying, and Hydrogen reads photos and handwriting better. Watching a YouTube video always uses Gemini 3.8 Flash, whatever Recipe import is set to.',
      );
      expect(
        groups.last.paragraphs.first,
        "Both models work with a free key, but Google's free limits are tight. In testing, Hydrogen ran into them after a few requests, so you'd see Try again a lot. Flash-Lite stays usable.",
      );
      expect(
        groups.last.paragraphs[1],
        "A paid key isn't a subscription: there's no monthly fee, and you pay only for what you use. To start, Google usually asks for a prepayment of at least \$5, and your use comes out of that credit. Unused credit expires after a year and usually can't be refunded. Rough costs per use (December 2026):",
      );
      expect(
        groups.last.paragraphs.last,
        endsWith('cookdex is tested with the two listed models.'),
      );
      final copy = helpSections
          .expand(
            (s) => [...s.paragraphs, ...s.groups.expand((g) => g.paragraphs)],
          )
          .join('\n');
      expect(copy, isNot(contains('Reset to recommended')));
      expect(copy, contains('Reset to default, then Save'));
      expect(copy, isNot(contains('Gemini 3.1 Pro')));
      expect(copy, isNot(contains('A paid key unlocks')));
      expect(copy, contains('Watching YouTube videos may need a paid key.'));
      expect(copy, contains('Hydrogen reaches them quickly.'));
      expect(
        copy,
        contains('The same switch controls automatic estimates for Sous Chef.'),
      );
    },
  );

  test('help follows the reviewed section and subheading order', () {
    expect(helpSections.map((section) => section.title), [
      'Getting started',
      'Adding and editing recipes',
      'Smart Import',
      'Smart Create',
      'Your Gemini key',
      'Choosing models and thinking',
      'Finding recipes',
      'Reading and cooking',
      'Sous Chef',
      'Nutrition',
      'Shopping list',
      'Sharing recipes',
      'Syncing your devices',
      'Backups and moving phones',
      'Ingredients and tags',
      'Appearance and settings',
      'What’s kept and what’s sent',
      'Coming later',
      'Problems and feedback',
    ]);
    expect(helpSections.expand((s) => s.groups).map((group) => group.title), [
      'Websites',
      'YouTube',
      'Photos',
      'Text',
      'Social apps',
      'Smart Create settings',
      'Models',
      'Thinking',
      'Recommended with a paid key',
      'Free and paid keys',
      'On your device',
      'What Smart Import sends',
      'What Smart Create sends',
      'What nutrition estimates send',
      'How Google uses what you send',
      'Other connections and copies',
      'Removing your data',
    ]);
  });

  test('privacy explains separate requests and what travels with them', () {
    final overview = dataHelp.paragraphs.join(' ');
    expect(overview, contains('Sous Chef, nutrition estimates and Test key'));
    expect(overview, contains('up to four of the latest chat photos'));
    expect(
      overview,
      contains('Photos and kitchen notes aren’t attached separately'),
    );
    final website = dataHelp.groups
        .singleWhere((g) => g.title == 'What Smart Import sends')
        .paragraphs
        .singleWhere((p) => p.startsWith('• Websites'));
    expect(website, contains('With Use AI for this link off'));
    expect(website, contains('Estimate nutrition can still send the recipe'));
    final timing = dataHelp.groups
        .singleWhere((g) => g.title == 'What nutrition estimates send')
        .paragraphs
        .first;
    expect(timing, contains('during Smart Import review'));
    expect(timing, contains('After you save a Sous Chef recipe'));
    expect(timing, contains('even with the switch off'));
  });

  test('Help covers timer access, sharing and moving between versions', () {
    String guide(String id) =>
        helpSections.singleWhere((s) => s.id == id).paragraphs.join(' ');
    expect(guide('cooking'), contains('notifications and exact alarms'));
    expect(guide('cooking'), contains('follow Do Not Disturb’s alarm setting'));
    expect(guide('sharing'), contains('a line of nutrition information'));
    expect(guide('smart'), contains('Sous Chef settings stay on this device'));
    expect(
      guide('backups'),
      contains('may not restore an Android backup made by a newer one'),
    );
    expect(guide('backups'), contains('drop newer details, like nutrition'));
  });

  test(
    'nutrition help explains estimates, serving counts and stale values',
    () {
      final paragraphs = helpSections
          .singleWhere((section) => section.id == 'nutrition')
          .paragraphs;
      final listed = paragraphs.indexWhere(
        (paragraph) => paragraph.startsWith('• All listed ingredients count'),
      );
      expect(listed, greaterThanOrEqualTo(0));
      expect(
        paragraphs[listed + 1],
        '• Gemini estimates how much of the brine, cooking water, frying oil or breading stays in the food.',
      );
      expect(paragraphs.join(' '), contains('only if you enter a number'));
      expect(paragraphs.join(' '), contains('Review, Estimate or Re-estimate'));
    },
  );

  test('Sous Chef help states the exact Gemini data disclosure', () {
    final guide = helpSections.singleWhere(
      (section) => section.id == 'sous-chef',
    );
    expect(guide.paragraphs, [
      'Choose Ask Sous Chef from a recipe’s menu to start with that recipe, the scale you’re viewing and, in Cook mode, your current step. Press and hold a recipe in your library and choose Ask Sous Chef to start at 1× with no step. It needs a saved Gemini key and Show Sous Chef turned on. Both are in Settings > Smart features > Sous Chef settings, along with your kitchen notes.',
      'Each message sends Gemini this recipe, your kitchen notes, the conversation and up to four recent photos, using your key. Make it a recipe sends the recipe and chat text, without attaching photos or kitchen notes separately. Nothing else from your library is sent, and cookdex doesn’t keep the chat.',
      'Make it a recipe lets you review a new recipe or an update in the editor. Nothing is saved until Save, and an update offers Undo. Leaving the chat keeps it until cookdex closes; New chat clears it.',
    ]);
    final allHelp = [
      for (final section in helpSections) ...[
        ...section.paragraphs,
        for (final group in section.groups) ...group.paragraphs,
      ],
    ].join('\n');
    for (final retiredCopy in [
      'Sous Chef is a preview',
      'scripted examples made on your device',
      'Chat and recipe builds do not contact Gemini',
    ]) {
      expect(allHelp, isNot(contains(retiredCopy)));
    }
  });

  test(
    'Smart Create help covers options, estimates and both food settings',
    () {
      final guide = helpSections.singleWhere(
        (section) => section.id == 'create',
      );
      final wording = [
        ...guide.paragraphs,
        ...guide.groups.single.paragraphs,
      ].join(' ');
      for (final phrase in [
        'What you have',
        'Options',
        'per serving',
        'It isn’t saved with the recipe',
        'Foods to avoid',
        'Other preferences',
      ]) {
        expect(wording, contains(phrase));
      }
      final data = dataHelp.groups.singleWhere(
        (g) => g.title == 'What Smart Create sends',
      );
      expect(
        data.paragraphs.where((p) => p.contains('other preferences')),
        hasLength(2),
      );
    },
  );

  testWidgets('help starts with quick steps and expands only chosen sections', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text(helpTitle), findsOneWidget);
    expect(find.text(helpSections.first.paragraphs.first), findsOneWidget);
    final adding = helpSections.firstWhere((section) => section.id == 'adding');
    final addingCopy = find.byKey(
      ValueKey('help-paragraph-${adding.paragraphs.first}'),
    );
    expect(addingCopy, findsNothing);
    await _expand(tester, 'adding');
    expect(addingCopy, findsOneWidget);
    expect(
      tester.widget<Semantics>(addingCopy).properties.label,
      adding.paragraphs.first,
    );
    await _expand(tester, 'adding');
    expect(addingCopy, findsNothing);
  });

  testWidgets('every help link opens its intended destination', (tester) async {
    final opened = <String>[];
    await _pump(tester, openUrl: (url) async => opened.add(url));
    const destinations = {
      'smart': {
        'Open Google AI Studio': 'https://aistudio.google.com/apikey',
        'Google’s key setup guide':
            'https://ai.google.dev/gemini-api/docs/api-key',
      },
      'data': {
        'Google’s Gemini API terms': 'https://ai.google.dev/gemini-api/terms',
      },
      'feedback': {
        'Report a problem on GitHub':
            'https://github.com/cookdex/cookdex/issues',
      },
    };
    for (final section in destinations.entries) {
      await _expand(tester, section.key);
      for (final link in section.value.entries) {
        final button = find.text(link.key);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        expect(opened.last, link.value);
      }
    }
    expect(opened, hasLength(4));
  });

  testWidgets('Copy app info copies the platform details without a send', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    const info = 'cookdex 0.9.0\nBuild: 9002\nDevice: Pixel 9 Pro\nAndroid: 16';
    await _pump(tester, loadAppInfo: () async => info);
    await _expand(tester, 'feedback');
    await _reveal(tester, find.text(helpCopyAppInfo));
    await tester.tap(find.text(helpCopyAppInfo));
    await tester.pumpAndSettle();
    final clipboard = calls.where((call) => call.method == 'Clipboard.setData');
    expect(clipboard.single.arguments, {'text': info});
    expect(find.text(helpAppInfoCopied), findsOneWidget);
  });

  testWidgets('app-info errors explain the failure and allow retry', (
    tester,
  ) async {
    await _pump(
      tester,
      loadAppInfo: () async => throw StateError('native error'),
    );
    await _expand(tester, 'feedback');
    await _reveal(tester, find.text(helpCopyAppInfo));
    await tester.tap(find.text(helpCopyAppInfo));
    await tester.pumpAndSettle();
    expect(find.text(helpAppInfoFailure), findsOneWidget);
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNotNull,
    );
    expect(find.textContaining('native error'), findsNothing);
  });

  testWidgets(
    'large system text leaves every section readable without overflow',
    (tester) async {
      await _pump(tester, textScale: 2);
      for (final section in helpSections.skip(1)) {
        await _expand(tester, section.id);
        for (final paragraph in [
          ...section.paragraphs,
          for (final group in section.groups) ...group.paragraphs,
        ]) {
          await _reveal(
            tester,
            find.byKey(ValueKey('help-paragraph-$paragraph')),
          );
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
