import 'dart:convert';
import 'dart:io';

import 'package:cookdex/local_preferences.dart';
import 'package:cookdex/sous_chef_preferences.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_test/flutter_test.dart';

void _expectDefaults(SousChefPreferences value) {
  expect(value.show, isTrue);
  expect(value.kitchenNotes, isEmpty);
  expect(value.chatModel, 'gemini-3.5-flash-lite');
  expect(value.buildModel, 'gemini-3.5-flash-lite');
  expect(value.chatThinking, 'high');
  expect(value.buildThinking, 'high');
  expect(value.chatRecommended, isTrue);
  expect(value.buildRecommended, isTrue);
}

void main() {
  test(
    'fresh settings and independent memory stores use the defaults',
    () async {
      _expectDefaults(const SousChefPreferences());
      final first = LocalPreferences.memory();
      final second = LocalPreferences.memory();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      _expectDefaults(first.sousChef);
      first.setSousChef(
        first.sousChef.copyWith(show: false, kitchenNotes: 'Wok'),
      );
      await first.flush();
      expect(first.sousChef.show, isFalse);
      expect(first.sousChef.kitchenNotes, 'Wok');
      _expectDefaults(second.sousChef);
    },
  );

  test('the 500 character limit preserves complete grapheme clusters', () {
    final prefix = List.filled(498, 'a').join();
    const family = '👨‍👩‍👧‍👦';
    const accent = 'e\u0301';
    final allowed = '$prefix$family$accent';
    final original = SousChefPreferences(kitchenNotes: '${allowed}extra');
    final copied = original.copyWith(show: false);
    expect(copied.kitchenNotes, allowed);
    expect(copied.kitchenNotes.characters.length, 500);
    expect(original.kitchenNotes, '${allowed}extra');
    expect(original.show, isTrue);

    final preferences = LocalPreferences.memory();
    addTearDown(preferences.dispose);
    preferences.setSousChef(original);
    expect(preferences.sousChef.kitchenNotes, allowed);
    expect(
      SousChefPreferences.fromJson({'kitchenNotes': '${allowed}extra'})
          .kitchenNotes,
      allowed,
    );
    expect(copied.copyWith(kitchenNotes: '').kitchenNotes, isEmpty);
  });

  group('real local preference files', () {
    late Directory directory;
    final open = <LocalPreferences>{};

    Future<LocalPreferences> load(File file) async {
      final preferences = await LocalPreferences.load(file.path);
      open.add(preferences);
      return preferences;
    }

    Future<void> close(LocalPreferences preferences) async {
      open.remove(preferences);
      preferences.dispose();
      // dispose starts a write; flush also waits for that queued write.
      await preferences.flush();
      expect(preferences.persistenceError, isNull);
    }

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('cookdex-sous-chef-');
    });

    tearDown(() async {
      try {
        for (final preferences in open.toList()) {
          await close(preferences);
        }
      } finally {
        await directory.delete(recursive: true);
      }
    });

    test(
      'absent, legacy and malformed choices fall back field by field',
      () async {
        final file = File('${directory.path}/preferences.json');
        final absent = await load(file);
        _expectDefaults(absent.sousChef);
        expect(await file.exists(), isFalse);
        await close(absent);

        for (final value in <Object?>[null, false, 12, 'off', [], {}]) {
          await file.writeAsString(
            jsonEncode({'themeMode': 'dark', 'sousChef': value}),
          );
          final preferences = await load(file);
          _expectDefaults(preferences.sousChef);
          expect(preferences.themeMode.name, 'dark');
          expect(preferences.persistenceError, isNull);
          await close(preferences);
        }
        await file.writeAsString(
          jsonEncode({
            'themeMode': 'dark',
            'sousChef': {
              'show': 'false',
              'kitchenNotes': ['not text'],
              'chatModel': 12,
              'buildModel': false,
              'chatThinking': {},
              'buildThinking': null,
              'chatRecommended': 0,
              'buildRecommended': 'false',
            },
          }),
        );
        final malformed = await load(file);
        _expectDefaults(malformed.sousChef);
        expect(malformed.persistenceError, isNull);
        await close(malformed);

        await file.writeAsString(
          jsonEncode({
            'sousChef': {
              'show': false,
              'kitchenNotes': 'Keep the wok hot',
              'chatModel': [],
            },
          }),
        );
        final partial = await load(file);
        expect(partial.sousChef.show, isFalse);
        expect(partial.sousChef.kitchenNotes, 'Keep the wok hot');
        expect(partial.sousChef.chatModel, 'gemini-3.5-flash-lite');
        expect(partial.sousChef.buildRecommended, isTrue);
      },
    );

    test('damaged JSON leaves Sous Chef usable with defaults', () async {
      final file = File('${directory.path}/preferences.json');
      await file.writeAsString('{');
      final preferences = await load(file);
      _expectDefaults(preferences.sousChef);
      expect(preferences.persistenceError, isNotNull);
      preferences.setSousChef(
        preferences.sousChef.copyWith(kitchenNotes: 'Repaired'),
      );
      await close(preferences);
      final reloaded = await load(file);
      expect(reloaded.sousChef.kitchenNotes, 'Repaired');
      expect(reloaded.persistenceError, isNull);
    });

    test(
      'dispose and flush preserve the latest complete choices on disk',
      () async {
        final file = File('${directory.path}/preferences.json');
        await file.writeAsString(
          jsonEncode({
            'themeMode': 'dark',
            'stepTimers': false,
            'smartCreate': {
              'avoid': ['peanuts'],
            },
          }),
        );
        final preferences = await load(file);
        const saved = SousChefPreferences(
          show: false,
          kitchenNotes: '  Small oven\nNo peanuts. 👨‍👩‍👧‍👦  ',
          chatModel: 'gemini-3.8-flash',
          chatThinking: 'low',
          chatRecommended: false,
          buildModel: 'gemini-3.1-pro-preview',
          buildThinking: 'high',
          buildRecommended: false,
        );
        preferences.setSousChef(saved.copyWith(kitchenNotes: 'Earlier draft'));
        preferences.setSousChef(saved);
        await close(preferences);

        final stored =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        expect(stored['sousChef'], saved.toJson());
        expect(stored['themeMode'], 'dark');
        expect(stored['stepTimers'], isFalse);
        expect((stored['smartCreate'] as Map)['avoid'], ['peanuts']);
        expect(await File('${file.path}.tmp').exists(), isFalse);
        final reloaded = await load(file);
        expect(reloaded.sousChef.toJson(), saved.toJson());
        reloaded.setSousChef(
          reloaded.sousChef.copyWith(show: true, kitchenNotes: ''),
        );
        await close(reloaded);
        final cleared = await load(file);
        expect(cleared.sousChef.show, isTrue);
        expect(cleared.sousChef.kitchenNotes, isEmpty);
        expect(cleared.sousChef.chatModel, saved.chatModel);
        expect(cleared.sousChef.buildRecommended, isFalse);
      },
    );

    test(
      'loading overlong notes caps the saved value without breaking emoji',
      () async {
        final file = File('${directory.path}/preferences.json');
        const cluster = '👩🏽‍🍳';
        final allowed = List.filled(500, cluster).join();
        await file.writeAsString(
          jsonEncode({
            'sousChef': {'kitchenNotes': '${allowed}discarded'},
          }),
        );
        final preferences = await load(file);
        expect(preferences.sousChef.kitchenNotes, allowed);
        await close(preferences);
        final reloaded = await load(file);
        expect(reloaded.sousChef.kitchenNotes, allowed);
        final stored = jsonDecode(await file.readAsString()) as Map;
        expect((stored['sousChef'] as Map)['kitchenNotes'], allowed);
      },
    );

    test(
      'editing one device leaves the other device file byte-identical',
      () async {
        final firstFile = File('${directory.path}/first/preferences.json');
        final secondFile = File('${directory.path}/second/preferences.json');
        final first = await load(firstFile);
        final second = await load(secondFile);
        second.setSousChef(
          second.sousChef.copyWith(kitchenNotes: 'Second kitchen'),
        );
        await second.flush();
        final secondBytes = await secondFile.readAsBytes();
        first.setSousChef(
          first.sousChef.copyWith(
            show: false,
            kitchenNotes: 'First kitchen',
            chatRecommended: false,
            chatModel: 'gemini-3.8-flash',
            chatThinking: 'low',
          ),
        );
        await close(first);
        expect(await secondFile.readAsBytes(), secondBytes);
        expect(second.sousChef.show, isTrue);
        expect(second.sousChef.kitchenNotes, 'Second kitchen');
        expect(second.sousChef.chatRecommended, isTrue);
        await close(second);
        final firstReloaded = await load(firstFile);
        final secondReloaded = await load(secondFile);
        expect(firstReloaded.sousChef.show, isFalse);
        expect(firstReloaded.sousChef.kitchenNotes, 'First kitchen');
        expect(secondReloaded.sousChef.kitchenNotes, 'Second kitchen');
        expect(secondReloaded.sousChef.show, isTrue);
      },
    );
  });

  test('source guard: native backup keeps Sous Chef outside its allowlist', () {
    const native = 'android/app/src/main/kotlin/com/sylph/cookdex';
    final allowlist = File('$native/PhoneSettings.kt').readAsStringSync();
    final quoted = RegExp(r'"([^"]+)"')
        .allMatches(allowlist)
        .map((match) => match.group(1)!)
        .toSet();
    for (final private in [
      'sousChef',
      ...const SousChefPreferences().toJson().keys,
    ]) {
      expect(quoted, isNot(contains(private)), reason: private);
    }
    final agent = File('$native/PhoneBackupAgent.kt').readAsStringSync();
    expect(agent, contains('val kind = PhoneSettings.kind(parent, key)'));
    expect(
      agent,
      matches(
        RegExp(
          r'if\s*\(kind == null \|\| input\.peek\(\) == JsonToken\.NULL\)\s*'
          r'\{\s*input\.skipValue\(\)\s*continue',
        ),
      ),
    );
    expect(
      agent,
      contains('settings(settingsFile.reader(Charsets.UTF_8), "ui")'),
    );
    expect(agent, contains('val preferences = exportSettings()'));
    expect(
      agent,
      contains('PhoneBackup.write(transportFile, packageName, preferences,'),
    );
    final exported = RegExp(r'fullBackupFile\(([^)]*)\)')
        .allMatches(agent)
        .toList();
    expect(exported.map((match) => match.group(1)), ['transportFile, data']);
  });

  test(
    'source guard: both Android backup rule formats include only staged files',
    () {
      for (final name in ['backup_rules.xml', 'data_extraction_rules.xml']) {
        final rules = File('android/app/src/main/res/xml/$name')
            .readAsStringSync();
        final includes = RegExp(r'<include\b[^>]*>').allMatches(rules).toList();
        expect(includes, hasLength(2), reason: name);
        final paths = <String>{};
        for (final entry in includes) {
          final attributes = {
            for (final attr in RegExp(
              r'(\w+)="([^"]*)"',
            ).allMatches(entry.group(0)!))
              attr.group(1)!: attr.group(2)!,
          };
          expect(attributes['domain'], 'file', reason: name);
          paths.add(attributes['path']!);
        }
        expect(paths, {
          'phone-backup-v1/cloud',
          'phone-backup-v1/transfer',
        }, reason: name);
      }
    },
  );
}
