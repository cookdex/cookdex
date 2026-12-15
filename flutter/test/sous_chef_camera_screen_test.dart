import 'dart:async';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:cookdex/sous_chef_photos.dart';
import 'package:cookdex/ui/sous_chef_camera_screen.dart';
import 'package:cookdex/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Camera extends CameraPlatform {
  final streams = <int, StreamController<CameraImageData>>{};
  final _errors = StreamController<CameraErrorEvent>.broadcast();
  final orientations =
      StreamController<DeviceOrientationChangedEvent>.broadcast();
  final disposed = <int>[];
  final chosen = <CameraDescription>[];
  int creates = 0, streamStarts = 0, streamStops = 0, pictures = 0;
  bool noCameras = false, unavailable = false;
  Completer<void>? initializeGate;
  final initializedFormats = <ImageFormatGroup>[];

  @override
  Future<List<CameraDescription>> availableCameras() async {
    if (unavailable) throw CameraException('CameraAccessDenied', 'Fixture');
    return noCameras
        ? []
        : const [
            CameraDescription(
              name: 'synthetic-front',
              lensDirection: CameraLensDirection.front,
              sensorOrientation: 270,
            ),
            CameraDescription(
              name: 'synthetic-back',
              lensDirection: CameraLensDirection.back,
              sensorOrientation: 90,
            ),
          ];
  }

  @override
  Future<int> createCamera(
    CameraDescription cameraDescription,
    ResolutionPreset? resolutionPreset, {
    bool enableAudio = false,
  }) async {
    expectSync(enableAudio, isFalse);
    expectSync(resolutionPreset, ResolutionPreset.veryHigh);
    chosen.add(cameraDescription);
    return ++creates;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    initializedFormats.add(imageFormatGroup);
    await initializeGate?.future;
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        CameraInitializedEvent(
          cameraId,
          1920,
          1080,
          ExposureMode.auto,
          false,
          FocusMode.auto,
          false,
        ),
      );

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      _errors.stream.where((event) => event.cameraId == cameraId);

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      orientations.stream;

  @override
  bool supportsImageStreaming() => true;

  @override
  Stream<CameraImageData> onStreamedFrameAvailable(
    int cameraId, {
    CameraImageStreamOptions? options,
  }) {
    final stream = StreamController<CameraImageData>(
      sync: true,
      onListen: () => streamStarts++,
      // An asynchronous completion belongs to this test's clock. The SDK's
      // shared already-completed cancellation future belongs to the root zone.
      onCancel: () async {
        streamStops++;
      },
    );
    streams[cameraId] = stream;
    return stream.stream;
  }

  @override
  Future<XFile> takePicture(int cameraId) async {
    pictures++;
    throw StateError('The file-writing camera API must never be called');
  }

  @override
  Future<void> dispose(int cameraId) async {
    expectSync(streams[cameraId]?.hasListener ?? false, isFalse);
    disposed.add(cameraId);
  }

  @override
  Widget buildPreview(int cameraId) => const ColoredBox(
    color: Color(0xff30383d),
    child: Center(child: Text('Synthetic camera preview')),
  );

  Uint8List frame(int cameraId, int value) {
    final bytes = Uint8List(32 * 24)..fillRange(0, 32 * 24, value);
    streams[cameraId]!.add(
      CameraImageData(
        format: const CameraImageFormat(ImageFormatGroup.yuv420, raw: 35),
        width: 32,
        height: 24,
        planes: [
          CameraImagePlane(bytes: bytes, bytesPerRow: 32, bytesPerPixel: 1),
          CameraImagePlane(
            bytes: Uint8List(16 * 12),
            bytesPerRow: 16,
            bytesPerPixel: 1,
          ),
          CameraImagePlane(
            bytes: Uint8List(16 * 12),
            bytesPerRow: 16,
            bytesPerPixel: 1,
          ),
        ],
      ),
    );
    return bytes;
  }
}

Future<_Camera> _open(
  WidgetTester tester, {
  _Camera? camera,
  required Future<Uint8List> Function(SousChefPhotoFrame) prepare,
  ValueChanged<Uint8List?>? result,
  bool settle = true,
}) async {
  final fake = camera ?? _Camera();
  final previous = CameraPlatform.instance;
  CameraPlatform.instance = fake;
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    CameraPlatform.instance = previous;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(fake.pictures, 0);
  });
  await tester.pumpWidget(
    MaterialApp(
      theme: cookdexTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final photo = await Navigator.of(context).push<Uint8List>(
                MaterialPageRoute(
                  builder: (_) => SousChefCameraScreen(prepareFrame: prepare),
                ),
              );
              result?.call(photo);
            },
            child: const Text('Open camera'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open camera'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
  return fake;
}

void _testCameraWidgets(String description, WidgetTesterCallback body) {
  testWidgets(
    description,
    body,
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}

void main() {
  test('raw sensor rotation handles every Android orientation and lens', () {
    const devices = [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeRight,
    ];
    for (var index = 0; index < devices.length; index++) {
      expect(
        sousChefCameraRotation(
          sensorOrientation: 90,
          lensDirection: CameraLensDirection.back,
          deviceOrientation: devices[index],
        ),
        [90, 0, 270, 180][index],
      );
      expect(
        sousChefCameraRotation(
          sensorOrientation: 270,
          lensDirection: CameraLensDirection.front,
          deviceOrientation: devices[index],
        ),
        [270, 0, 90, 180][index],
      );
      expect(
        sousChefCameraRotation(
          sensorOrientation: 0,
          lensDirection: CameraLensDirection.back,
          deviceOrientation: devices[index],
        ),
        [0, 270, 180, 90][index],
      );
    }
  });

  _testCameraWidgets(
    'shutter selects only the next frame and returns prepared bytes',
    (tester) async {
      final converted = <SousChefPhotoFrame>[];
      final conversion = Completer<Uint8List>();
      Uint8List? result;
      final camera = await _open(
        tester,
        prepare: (frame) {
          converted.add(frame);
          return conversion.future;
        },
        result: (photo) => result = photo,
      );
      expect(camera.chosen.single.lensDirection, CameraLensDirection.back);
      expect(camera.initializedFormats, [ImageFormatGroup.yuv420]);
      camera.frame(1, 16);
      await tester.pump();
      expect(converted, isEmpty);
      final target = find.widgetWithText(FilledButton, 'Take photo');
      expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
      await tester.tap(target);
      final selectedBytes = camera.frame(1, 120);
      selectedBytes.fillRange(0, selectedBytes.length, 0);
      camera.frame(1, 200);
      await tester.pump();
      expect(converted, hasLength(1));
      expect(converted.single.planes.first.bytes.first, 120);
      expect(converted.single.rotation, 90);
      expect(camera.streamStops, 1);
      final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);
      conversion.complete(jpeg);
      await tester.pumpAndSettle();
      expect(result, orderedEquals(jpeg));
      expect(find.text('Open camera'), findsOneWidget);
      expect(camera.disposed.toSet(), {1});
      expect(tester.takeException(), isNull);
    },
  );

  _testCameraWidgets('leaving during conversion discards its late result', (
    tester,
  ) async {
    final conversion = Completer<Uint8List>();
    Uint8List? result;
    var returned = false;
    final camera = await _open(
      tester,
      prepare: (_) => conversion.future,
      result: (photo) {
        returned = true;
        result = photo;
      },
    );
    await tester.tap(find.text('Take photo'));
    camera.frame(1, 120);
    await tester.pump();
    await tester.tap(find.byType(BackButton));
    // Finish during the reverse route animation, before State.dispose.
    await tester.pump();
    expect(returned, isTrue);
    expect(result, isNull);
    conversion.complete(Uint8List.fromList([1, 2, 3]));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(camera.disposed.toSet(), {1});
    expect(tester.takeException(), isNull);
  });

  _testCameraWidgets(
    'backgrounding invalidates selected work and resumes a new camera',
    (tester) async {
      final conversion = Completer<Uint8List>();
      var converted = 0, returned = false;
      final camera = await _open(
        tester,
        prepare: (_) {
          converted++;
          return conversion.future;
        },
        result: (_) => returned = true,
      );
      await tester.tap(find.text('Take photo'));
      camera.frame(1, 120);
      await tester.pump();
      expect(converted, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(camera.disposed.toSet(), {1});
      conversion.complete(Uint8List.fromList([1]));
      await tester.pump();
      expect(returned, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(camera.creates, 2);
      expect(camera.streamStarts, 2);
      expect(find.text('Synthetic camera preview'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Take photo'),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  _testCameraWidgets(
    'leaving while camera initialization is pending releases it',
    (tester) async {
      final gate = Completer<void>();
      final camera = _Camera()..initializeGate = gate;
      await _open(
        tester,
        camera: camera,
        prepare: (_) async => Uint8List(0),
        settle: false,
      );
      expect(camera.creates, 1);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      gate.complete();
      await tester.pumpAndSettle();
      expect(camera.streamStarts, 0);
      expect(camera.disposed.toSet(), {1});
      expect(tester.takeException(), isNull);
    },
  );

  for (final denied in [false, true]) {
    _testCameraWidgets(
      'permission dialog resumes its one pending request: denied $denied',
      (tester) async {
        final gate = Completer<void>();
        final camera = _Camera()..initializeGate = gate;
        await _open(
          tester,
          camera: camera,
          prepare: (_) async => Uint8List(0),
          settle: false,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        if (denied) {
          gate.completeError(CameraException('CameraAccessDenied', 'Fixture'));
        } else {
          gate.complete();
        }
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
        expect(camera.creates, 1);
        expect(camera.streamStarts, denied ? 0 : 1);
        expect(
          find.text(
            denied
                ? 'Camera access is unavailable. Go back and choose Gallery.'
                : 'Synthetic camera preview',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  _testCameraWidgets('backgrounding during permission still releases camera', (
    tester,
  ) async {
    final gate = Completer<void>();
    final camera = _Camera()..initializeGate = gate;
    await _open(
      tester,
      camera: camera,
      prepare: (_) async => Uint8List(0),
      settle: false,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    gate.complete();
    await tester.pumpAndSettle();
    expect(camera.streamStarts, 0);
    expect(camera.disposed.toSet(), {1});
    expect(tester.takeException(), isNull);
  });

  _testCameraWidgets('missing frames time out and offer a working retry', (
    tester,
  ) async {
    final camera = await _open(tester, prepare: (_) async => Uint8List(0));
    await tester.tap(find.text('Take photo'));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('Could not take the photo. Try again.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(camera.creates, 2);
    expect(camera.disposed.toSet(), {1});
    expect(find.text('Synthetic camera preview'), findsOneWidget);
  });

  for (final noCameras in [false, true]) {
    _testCameraWidgets(
      'camera unavailable has an exit and retry: missing hardware $noCameras',
      (tester) async {
        final camera = _Camera()
          ..noCameras = noCameras
          ..unavailable = !noCameras;
        await _open(tester, camera: camera, prepare: (_) async => Uint8List(0));
        expect(
          find.text(
            'Camera access is unavailable. Go back and choose Gallery.',
          ),
          findsOneWidget,
        );
        expect(find.byType(BackButton), findsOneWidget);
        camera.noCameras = false;
        camera.unavailable = false;
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(find.text('Synthetic camera preview'), findsOneWidget);
      },
    );
  }
}
