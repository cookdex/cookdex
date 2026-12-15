import 'dart:io';

import 'package:cookdex/local_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Step timers defaults on and notifies only on a changed choice', () {
    final preferences = LocalPreferences.memory();
    addTearDown(preferences.dispose);
    var changes = 0;
    preferences.addListener(() => changes++);
    expect(preferences.stepTimers, isTrue);
    preferences.setStepTimers(true);
    expect(changes, 0);
    preferences.setStepTimers(false);
    expect(preferences.stepTimers, isFalse);
    expect(changes, 1);
    preferences.setStepTimers(false);
    expect(changes, 1);
    preferences.setStepTimers(true);
    expect(changes, 2);
  });

  test(
    'Step timers persists locally without changing a second device',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'cookdex-step-timers-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/preferences.json';
      var preferences = await LocalPreferences.load(path);
      final other = await LocalPreferences.load('${directory.path}/other.json');
      addTearDown(() async {
        other.dispose();
        await other.flush();
      });
      for (final value in [false, true]) {
        preferences.setStepTimers(value);
        preferences.dispose();
        await preferences.flush();
        preferences = await LocalPreferences.load(path);
        expect(preferences.stepTimers, value);
        expect(other.stepTimers, isTrue);
      }
      preferences.dispose();
      await preferences.flush();
    },
  );

  test('missing or malformed Step timers choices default on', () async {
    final directory = await Directory.systemTemp.createTemp(
      'cookdex-step-timers-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/preferences.json');
    for (final contents in [
      '{}',
      '{"stepTimers":null}',
      '{"stepTimers":"off"}',
      '{"stepTimers":0}',
    ]) {
      await file.writeAsString(contents);
      final preferences = await LocalPreferences.load(file.path);
      expect(preferences.stepTimers, isTrue);
      preferences.dispose();
      await preferences.flush();
    }
  });
}
