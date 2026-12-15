import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../sous_chef_photos.dart';
import 'page_headings.dart';

/// Rotation of raw Android sensor pixels. Saved pixels are not selfie-mirrored.
int sousChefCameraRotation({
  required int sensorOrientation,
  required CameraLensDirection lensDirection,
  required DeviceOrientation deviceOrientation,
}) {
  final device = switch (deviceOrientation) {
    DeviceOrientation.portraitUp => 0,
    DeviceOrientation.landscapeLeft => 90,
    DeviceOrientation.portraitDown => 180,
    DeviceOrientation.landscapeRight => 270,
  };
  return (sensorOrientation +
          (lensDirection == CameraLensDirection.front ? device : -device)) %
      360;
}

/// Captures a selected preview frame. No still-photo or file API is used.
/// Camera permission is requested by the entry screen's ordinary camera flow.
class SousChefCameraScreen extends StatefulWidget {
  const SousChefCameraScreen({super.key, this.prepareFrame});

  final Future<Uint8List> Function(SousChefPhotoFrame)? prepareFrame;

  @override
  State<SousChefCameraScreen> createState() => _SousChefCameraScreenState();
}

class _SousChefCameraScreenState extends State<SousChefCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  Future<void> _cameraWork = Future.value();
  Timer? _frameTimeout;
  int _generation = 0;
  bool _active = true, _ready = false, _waiting = false, _processing = false;
  bool _popped = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restart();
  }

  bool _owns(int generation) =>
      mounted && !_popped && _active && generation == _generation;

  Future<void> _enqueue(Future<void> Function() action) {
    final work = _cameraWork.then((_) => action());
    _cameraWork = work.catchError((Object _) {});
    return work;
  }

  CameraController? _detach() {
    final camera = _camera;
    _camera = null;
    camera?.removeListener(_cameraChanged);
    _frameTimeout?.cancel();
    _frameTimeout = null;
    _ready = false;
    _waiting = false;
    _processing = false;
    return camera;
  }

  Future<void> _release(CameraController? camera) async {
    if (camera == null) return;
    try {
      if (camera.value.isStreamingImages) await camera.stopImageStream();
    } catch (_) {
      // Disposal still releases the native camera after a stream error.
    }
    try {
      await camera.dispose();
    } catch (_) {
      // Leaving the camera must remain possible if its hardware disconnects.
    }
  }

  void _restart() {
    final generation = ++_generation;
    final previous = _detach();
    setState(() => _error = null);
    unawaited(
      _enqueue(() async {
        await _release(previous);
        if (!_owns(generation)) return;
        CameraController? camera;
        try {
          final cameras = await availableCameras();
          if (!_owns(generation)) return;
          if (cameras.isEmpty) throw StateError('No camera');
          final description =
              cameras
                  .where(
                    (camera) =>
                        camera.lensDirection == CameraLensDirection.back,
                  )
                  .firstOrNull ??
              cameras.first;
          camera = CameraController(
            description,
            ResolutionPreset.veryHigh,
            enableAudio: false,
            imageFormatGroup: ImageFormatGroup.yuv420,
          );
          _camera = camera;
          camera.addListener(_cameraChanged);
          await camera.initialize();
          if (!_owns(generation)) {
            camera.removeListener(_cameraChanged);
            if (identical(_camera, camera)) _camera = null;
            await _release(camera);
            return;
          }
          if (!camera.supportsImageStreaming()) throw StateError('No stream');
          final current = camera;
          await camera.startImageStream(
            (frame) => _frame(frame, current, generation),
          );
          if (_owns(generation)) setState(() => _ready = true);
        } catch (_) {
          camera?.removeListener(_cameraChanged);
          if (identical(_camera, camera)) _camera = null;
          await _release(camera);
          if (_owns(generation)) {
            setState(() {
              _ready = false;
              _error =
                  'Camera access is unavailable. Go back and choose Gallery.';
            });
          }
        }
      }),
    );
  }

  void _cameraChanged() {
    if (!mounted || _camera == null) return;
    if (!_camera!.value.hasError) {
      setState(() {});
      return;
    }
    ++_generation;
    final camera = _detach();
    setState(
      () =>
          _error = 'Camera access is unavailable. Go back and choose Gallery.',
    );
    unawaited(_enqueue(() => _release(camera)));
  }

  void _capture() {
    if (!_ready || _waiting || _processing || !_active) return;
    final generation = _generation;
    setState(() => _waiting = true);
    _frameTimeout = Timer(const Duration(seconds: 10), () {
      if (!_owns(generation) || !_waiting) return;
      setState(() {
        _waiting = false;
        _error = 'Could not take the photo. Try again.';
      });
    });
  }

  void _frame(CameraImage image, CameraController camera, int generation) {
    if (!_owns(generation) || !_waiting || !identical(_camera, camera)) return;
    _waiting = false;
    _frameTimeout?.cancel();
    setState(() => _processing = true);
    try {
      final format = switch (image.format.group) {
        ImageFormatGroup.yuv420 => SousChefPhotoFrameFormat.yuv420,
        ImageFormatGroup.nv21 => SousChefPhotoFrameFormat.nv21,
        ImageFormatGroup.bgra8888 => SousChefPhotoFrameFormat.bgra8888,
        _ => throw const FormatException('Unsupported camera frame'),
      };
      final frame = SousChefPhotoFrame(
        width: image.width,
        height: image.height,
        format: format,
        rotation: sousChefCameraRotation(
          sensorOrientation: camera.description.sensorOrientation,
          lensDirection: camera.description.lensDirection,
          deviceOrientation: camera.value.deviceOrientation,
        ),
        planes: [
          for (final plane in image.planes)
            SousChefPhotoPlane(
              bytes: plane.bytes,
              rowStride: plane.bytesPerRow,
              pixelStride:
                  plane.bytesPerPixel ??
                  (format == SousChefPhotoFrameFormat.bgra8888 ? 4 : 1),
            ),
        ],
      );
      unawaited(_finish(frame, camera, generation));
    } catch (_) {
      _captureFailed(generation);
    }
  }

  Future<void> _finish(
    SousChefPhotoFrame frame,
    CameraController camera,
    int generation,
  ) async {
    try {
      await _enqueue(() async {
        if (_owns(generation) && camera.value.isStreamingImages) {
          await camera.stopImageStream();
        }
      });
      if (!_owns(generation)) return;
      final bytes = await (widget.prepareFrame ?? prepareSousChefCameraFrame)(
        frame,
      );
      if (!mounted || !_owns(generation)) return;
      ++_generation;
      Navigator.pop(context, bytes);
    } catch (_) {
      _captureFailed(generation);
    }
  }

  void _captureFailed(int generation) {
    if (!_owns(generation)) return;
    setState(() {
      _waiting = false;
      _processing = false;
      _error = 'Could not take the photo. Try again.';
    });
  }

  void _stop({bool redraw = true}) {
    _active = false;
    ++_generation;
    final camera = _detach();
    if (redraw && mounted) setState(() {});
    unawaited(_enqueue(() => _release(camera)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_popped) return;
    // Android's permission dialog temporarily makes the app inactive. Keep
    // its pending initialization so one denial does not request permission
    // again on resume. Hidden/paused still release a pending camera.
    if (state == AppLifecycleState.inactive && !_ready) return;
    if (state == AppLifecycleState.resumed) {
      if (_active) return;
      _active = true;
      _restart();
    } else {
      _stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop(redraw: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<Uint8List>(
    onPopInvokedWithResult: (didPop, _) {
      // Pop precedes disposal by the route's exit animation. A reply arriving
      // during that animation must not pop the chat underneath this screen.
      if (didPop) {
        _popped = true;
        _stop();
      }
    },
    child: Scaffold(
      appBar: pageHeadingBar(context, title: 'Take a photo'),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: _error != null
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 16),
                            TextButton(
                              onPressed: _restart,
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              child: const Text('Try again'),
                            ),
                          ],
                        ),
                      )
                    : !_active
                    ? const Text('Camera paused')
                    : !_ready || _camera == null
                    ? const CircularProgressIndicator()
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final camera = _camera!;
                          final landscape =
                              camera.value.deviceOrientation ==
                                  DeviceOrientation.landscapeLeft ||
                              camera.value.deviceOrientation ==
                                  DeviceOrientation.landscapeRight;
                          final ratio = landscape
                              ? camera.value.aspectRatio
                              : 1 / camera.value.aspectRatio;
                          return FittedBox(
                            fit: BoxFit.contain,
                            child: SizedBox(
                              width: constraints.maxWidth,
                              height: constraints.maxWidth / ratio,
                              child: CameraPreview(camera),
                            ),
                          );
                        },
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                onPressed:
                    _ready &&
                        _active &&
                        !_waiting &&
                        !_processing &&
                        _error == null
                    ? _capture
                    : null,
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                icon: _waiting || _processing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Symbols.photo_camera),
                label: Text(
                  _waiting || _processing ? 'Preparing photo…' : 'Take photo',
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
