import 'package:cookdex/kitchen_timers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('cookdex/test-timers');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var wall = DateTime.utc(2026, 1, 1);
  var elapsed = Duration.zero;
  final calls = <MethodCall>[];
  setUp(() {
    wall = DateTime.utc(2026, 1, 1);
    elapsed = Duration.zero;
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<KitchenTimers> windows() => KitchenTimers.connect(
    windows: true,
    preferences: TimerPreferences.memory(),
    channel: channel,
    wallClock: () => wall,
    elapsedClock: () => elapsed,
    automatic: false,
  );

  test(
    'Windows clock changes do not lengthen or shorten cooking durations',
    () async {
      final timers = await windows();
      addTearDown(timers.dispose);
      final timer = (await timers.start(
        length: const Duration(minutes: 5),
        recipeId: '',
        recipeName: '',
      ))!;
      wall = wall.subtract(const Duration(hours: 1));
      elapsed = const Duration(minutes: 2);
      await timers.refresh();
      expect(
        timers.byId(timer.id)!.remaining(timers.now),
        const Duration(minutes: 3),
      );
      wall = wall.add(const Duration(hours: 3));
      await timers.refresh();
      expect(
        timers.byId(timer.id)!.remaining(timers.now),
        const Duration(minutes: 3),
      );
      elapsed = const Duration(minutes: 5);
      await timers.refresh();
      expect(timers.byId(timer.id)!.state, KitchenTimerState.done);
      expect(
        (calls.last.arguments as Map)['untilMs'],
        wall.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
      );
    },
  );

  test(
    'audio failure still publishes Done and preserves restart and Stop',
    () async {
      final timers = await windows();
      addTearDown(timers.dispose);
      final timer = (await timers.start(
        length: const Duration(seconds: 1),
        recipeId: '',
        recipeName: '',
      ))!;
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'timer_audio'),
      );
      var published = 0;
      timers.addListener(() => published++);
      elapsed = const Duration(seconds: 1);
      await timers.refresh();
      expect(timers.byId(timer.id)!.isRinging(timers.now), isTrue);
      expect(published, 1);
      expect(timers.alarmError, isNotNull);
      await timers.addTime(timer.id, const Duration(minutes: 1));
      expect(timers.byId(timer.id)!.state, KitchenTimerState.running);
      await timers.stop(timer.id);
      expect(timers.timers, isEmpty);
    },
  );

  test('cold notification waits for mounted UI and warm notification delivers once', () async {
    final timer = KitchenTimer(
      id: 'one',
      label: 'Step 1',
      recipeId: 'recipe',
      recipeName: 'Original title',
      length: const Duration(minutes: 5),
      state: KitchenTimerState.running,
      deadline: wall.add(const Duration(minutes: 5)),
    );
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'revision': 1,
        'notificationsAllowed': true,
        'alarmsAllowed': true,
        'timers': [timer.toJson()],
        'openTimer': 'one',
      },
    );
    final timers = await KitchenTimers.connect(
      windows: false,
      preferences: TimerPreferences.memory(),
      channel: channel,
      automatic: false,
    );
    addTearDown(timers.dispose);
    final opened = <String>[];
    timers.onNotificationOpen = opened.add;
    expect(opened, isEmpty);
    timers.deliverPendingNotification();
    timers.deliverPendingNotification();
    expect(opened, ['one']);
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('openTimer', 'one'),
      ),
      (_) {},
    );
    expect(opened, ['one', 'one']);
  });
}
