import 'dart:convert';

import 'package:cookdex/import_platform.dart';
import 'package:cookdex/settings_platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _KeyPlatform implements ImportPlatform {
  _KeyPlatform(this.model, this.status);
  final String model;
  final int status;
  Map<String, dynamic>? sent;
  @override
  Future<SmartImportSettings> settings() async =>
      SmartImportSettings(hasKey: true, model: model);
  @override
  Future<ProviderReply> providerRequest(Uint8List body) async {
    sent = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
    return ProviderReply(status: status, bytes: Uint8List(0));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'custom-model key test errors suggest default without sending recipe data',
    () async {
      for (final status in [400, 403, 404, 429, 503]) {
        final platform = _KeyPlatform('synthetic-custom', status);
        await expectLater(
          SettingsPlatform().testKey(platform),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('default model'),
            ),
          ),
        );
        expect(platform.sent!['input'], 'Reply OK.');
        expect(platform.sent!['store'], false);
      }
    },
  );
  const channel = MethodChannel('com.sylph.cookdex.dev/import');
  test(
    'native Import migrates only the two presets without rewriting the key',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      var saved = <String, Object>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'settings') return {'hasKey': true, ...saved};
        expect(call.method, 'saveSettings');
        saved = Map<String, Object>.from(call.arguments as Map);
        expect(saved.remove('key'), '');
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final platform = NativeImportPlatform();
      for (final id in ['gemini-3.8-flash', 'gemini-3.1-pro-preview']) {
        for (final level in SmartImportSettings.thinkingValues) {
          saved = {'model': id, 'effort': level};
          final result = await platform.settings();
          expect(result.hasKey, isTrue);
          expect(result.model, 'gemini-4-hydrogen');
          expect(result.thinking, switch (level) {
            'standard' || 'minimal' => 'low',
            'thorough' => 'high',
            _ => level,
          });
        }
      }
      expect(calls, everyElement('settings'));
      for (final id in [
        'gemini-3.8-flash',
        'gemini-3.1-pro-preview',
        'gemini-3.8-flash-custom',
        '.cookdex-custom.gemini-3.8-flash',
      ]) {
        await platform.saveSettings(key: '', model: id, effort: 'medium');
        expect(saved['model'], matches(RegExp(r'^[A-Za-z0-9._-]{1,120}$')));
        final custom = await platform.settings();
        expect(custom.model, id);
        expect(custom.thinking, 'medium');
      }
    },
  );
  test('old device settings default to Standard and effort uses only native settings', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'settings') {
            return {'hasKey': true, 'model': 'gemini-3.5-flash-lite'};
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final platform = NativeImportPlatform();
    final settings = await platform.settings();
    expect(settings.effort, 'standard');
    expect(settings.thinking, 'low');
    await platform.saveSettings(
      key: '',
      model: 'custom-model',
      effort: 'thorough',
    );
    expect(calls.last.method, 'saveSettings');
    expect(calls.last.arguments, {
      'key': '',
      'model': 'custom-model',
      'effort': 'thorough',
    });
    await platform.removeKey();
    expect(calls.last.method, 'removeKey');
  });

  for (final (stored, thinking) in [
    ('standard', 'low'),
    ('thorough', 'high'),
    ('default', 'default'),
    ('minimal', 'minimal'),
    ('low', 'low'),
    ('medium', 'medium'),
    ('high', 'high'),
  ]) {
    test(
      'native settings preserve $stored and expose $thinking thinking',
      () async {
        final calls = <MethodCall>[];
        var saved = <String, Object>{
          'hasKey': true,
          'model': 'synthetic-existing-model',
          'effort': stored,
        };
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'settings') return saved;
          if (call.method == 'saveSettings') {
            final values = Map<String, Object>.from(call.arguments as Map);
            saved = {
              'hasKey': saved['hasKey']!,
              'model': values['model']!,
              'effort': values['effort']!,
            };
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final platform = NativeImportPlatform();
        final original = await platform.settings();
        expect(original.model, 'synthetic-existing-model');
        expect(original.effort, stored);
        expect(original.thinking, thinking);
        expect(saved['effort'], stored);
        expect(calls.map((call) => call.method), ['settings']);

        await platform.saveSettings(
          key: '',
          model: 'synthetic-custom-model',
          effort: stored,
        );
        expect(calls.last.arguments, {
          'key': '',
          'model': 'synthetic-custom-model',
          'effort': stored,
        });
        final restored = await platform.settings();
        expect(restored.hasKey, isTrue);
        expect(restored.model, 'synthetic-custom-model');
        expect(restored.effort, stored);
        expect(restored.thinking, thinking);
        expect(calls.map((call) => call.method), [
          'settings',
          'saveSettings',
          'settings',
        ]);
      },
    );
  }
}
