import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'timer permissions are limited to approved alarms and bounded ringing',
    () {
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      final granted = RegExp(r'<uses-permission\b[^>]+>')
          .allMatches(manifest)
          .map((match) => match.group(0)!)
          .where((line) => !line.contains('tools:node="remove"'))
          .toList();
      final names = granted
          .map(
            (line) =>
                RegExp(r'android:name="([^"]+)"').firstMatch(line)!.group(1)!,
          )
          .toSet();
      expect(names, {
        'android.permission.INTERNET',
        'android.permission.ACCESS_LOCAL_NETWORK',
        'android.permission.CAMERA',
        'android.permission.POST_NOTIFICATIONS',
        'android.permission.USE_EXACT_ALARM',
        'android.permission.SCHEDULE_EXACT_ALARM',
        'android.permission.VIBRATE',
        'android.permission.FOREGROUND_SERVICE',
        'android.permission.FOREGROUND_SERVICE_SYSTEM_EXEMPTED',
        'android.permission.WAKE_LOCK',
      });
      expect(
        granted.singleWhere((line) => line.contains('SCHEDULE_EXACT_ALARM')),
        contains('android:maxSdkVersion="32"'),
      );
      expect(manifest, isNot(contains('USE_FULL_SCREEN_INTENT')));
      expect(
        manifest,
        contains('android:foregroundServiceType="systemExempted"'),
      );
      expect(manifest, contains('android:stopWithTask="false"'));
      final backup = File('android/app/src/main/res/xml/backup_rules.xml')
          .readAsStringSync();
      final transfer = File(
        'android/app/src/main/res/xml/data_extraction_rules.xml',
      ).readAsStringSync();
      expect(backup, isNot(contains('sharedpref')));
      expect(transfer, isNot(contains('sharedpref')));
      expect(backup, isNot(contains('timer')));
      expect(transfer, isNot(contains('timer')));
    },
  );
}
