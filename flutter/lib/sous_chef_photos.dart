import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as imaging;

const sousChefPhotoLongEdge = 1600;
const sousChefPhotoMaxBytes = 25 * 1024 * 1024;
const _maxPixels = 80000000;
const _photoError = 'Could not read this photo. Choose another photo.';

enum SousChefPhotoFrameFormat { yuv420, nv21, bgra8888 }

/// A selected camera frame's private copy, with the native plane layout intact.
/// The camera screen creates these only after the cook presses the shutter.
class SousChefPhotoPlane {
  SousChefPhotoPlane({
    required Uint8List bytes,
    required this.rowStride,
    this.pixelStride = 1,
  }) : bytes = Uint8List.fromList(bytes);

  final Uint8List bytes;
  final int rowStride, pixelStride;
}

class SousChefPhotoFrame {
  SousChefPhotoFrame({
    required this.width,
    required this.height,
    required this.format,
    required List<SousChefPhotoPlane> planes,
    this.rotation = 0,
  }) : planes = List.unmodifiable(planes);

  final int width, height;
  final SousChefPhotoFrameFormat format;
  final List<SousChefPhotoPlane> planes;

  /// Clockwise rotation of sensor pixels into the cook's current orientation.
  final int rotation;
}

/// Decodes only in memory. The caller retains only the returned fresh JPEG.
Future<Uint8List> prepareSousChefPhoto(Uint8List bytes) =>
    compute(_preparePhoto, bytes, debugLabel: 'sous-chef-photo');

Future<Uint8List> prepareSousChefCameraFrame(SousChefPhotoFrame frame) =>
    compute(_prepareFrame, frame, debugLabel: 'sous-chef-camera-frame');

void _checkDimensions(int width, int height) {
  if (width <= 0 || height <= 0 || width * height > _maxPixels) {
    throw const FormatException(_photoError);
  }
}

Uint8List _preparePhoto(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > sousChefPhotoMaxBytes) {
    throw const FormatException(_photoError);
  }
  // compute owns this isolate. Bound even a decoder that allocates while
  // reading its header; never change the main isolate's decoder defaults.
  final previousLimit = imaging.Decoder.defaultMaxPixels;
  imaging.Decoder.defaultMaxPixels = _maxPixels;
  try {
    var decoder = imaging.findDecoderForData(bytes);
    final info = decoder?.startDecode(bytes);
    if (decoder == null || info == null) {
      throw const FormatException(_photoError);
    }
    _checkDimensions(info.width, info.height);
    // JPEG's reduced decode avoids a full-resolution raster for common photos.
    if (decoder is imaging.JpegDecoder) {
      var scale = 1;
      final longest = math.max(info.width, info.height);
      while (scale < 8 && longest ~/ (scale * 2) >= sousChefPhotoLongEdge) {
        scale *= 2;
      }
      decoder = imaging.JpegDecoder(maxPixels: _maxPixels, scale: scale);
      decoder.startDecode(bytes);
    }
    // Animated inputs contribute one still photo, never every frame.
    final decoded = decoder.decodeFrame(0);
    if (decoded == null) throw const FormatException(_photoError);
    return _jpeg(decoded);
  } catch (_) {
    throw const FormatException(_photoError);
  } finally {
    imaging.Decoder.defaultMaxPixels = previousLimit;
  }
}

void _checkPlane(
  SousChefPhotoPlane plane,
  int width,
  int height, {
  int sampleBytes = 1,
}) {
  if (plane.pixelStride < sampleBytes ||
      plane.rowStride < (width - 1) * plane.pixelStride + sampleBytes ||
      plane.bytes.length <
          (height - 1) * plane.rowStride +
              (width - 1) * plane.pixelStride +
              sampleBytes) {
    throw const FormatException(_photoError);
  }
}

Uint8List _prepareFrame(SousChefPhotoFrame frame) {
  try {
    _checkDimensions(frame.width, frame.height);
    if (frame.rotation % 90 != 0 ||
        frame.planes.fold<int>(0, (sum, plane) => sum + plane.bytes.length) >
            sousChefPhotoMaxBytes) {
      throw const FormatException(_photoError);
    }
    final width = frame.width, height = frame.height;
    final chromaWidth = (width + 1) ~/ 2;
    final chromaHeight = (height + 1) ~/ 2;
    switch (frame.format) {
      case SousChefPhotoFrameFormat.yuv420:
        if (frame.planes.length != 3) {
          throw const FormatException(_photoError);
        }
        _checkPlane(frame.planes[0], width, height);
        _checkPlane(frame.planes[1], chromaWidth, chromaHeight);
        _checkPlane(frame.planes[2], chromaWidth, chromaHeight);
      case SousChefPhotoFrameFormat.nv21:
        if (frame.planes.length != 1) {
          throw const FormatException(_photoError);
        }
        final plane = frame.planes.single;
        if (plane.pixelStride != 1 ||
            plane.rowStride < chromaWidth * 2 ||
            plane.bytes.length <
                plane.rowStride * height +
                    (chromaHeight - 1) * plane.rowStride +
                    chromaWidth * 2) {
          throw const FormatException(_photoError);
        }
      case SousChefPhotoFrameFormat.bgra8888:
        if (frame.planes.length != 1) {
          throw const FormatException(_photoError);
        }
        _checkPlane(frame.planes.single, width, height, sampleBytes: 4);
    }

    // Convert just the selected frame. Source row and pixel strides can differ
    // between Y, U and V and can include padding after the visible pixels.
    var pixels = imaging.Image(width: width, height: height, numChannels: 3);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (frame.format == SousChefPhotoFrameFormat.bgra8888) {
          final plane = frame.planes.single;
          final index = y * plane.rowStride + x * plane.pixelStride;
          pixels.setPixelRgb(
            x,
            y,
            plane.bytes[index + 2],
            plane.bytes[index + 1],
            plane.bytes[index],
          );
          continue;
        }
        final luma = frame.planes[0];
        final yy = luma.bytes[y * luma.rowStride + x * luma.pixelStride];
        final int u, v;
        if (frame.format == SousChefPhotoFrameFormat.nv21) {
          final index =
              luma.rowStride * height +
              (y ~/ 2) * luma.rowStride +
              (x ~/ 2) * 2;
          v = luma.bytes[index];
          u = luma.bytes[index + 1];
        } else {
          final up = frame.planes[1], vp = frame.planes[2];
          u = up.bytes[(y ~/ 2) * up.rowStride + (x ~/ 2) * up.pixelStride];
          v = vp.bytes[(y ~/ 2) * vp.rowStride + (x ~/ 2) * vp.pixelStride];
        }
        // Android YUV_420_888 and NV21 camera output use video-range YUV.
        final c = math.max(0, yy - 16), d = u - 128, e = v - 128;
        pixels.setPixelRgb(
          x,
          y,
          ((298 * c + 409 * e + 128) >> 8).clamp(0, 255),
          ((298 * c - 100 * d - 208 * e + 128) >> 8).clamp(0, 255),
          ((298 * c + 516 * d + 128) >> 8).clamp(0, 255),
        );
      }
    }
    final rotation = frame.rotation % 360;
    if (rotation != 0) pixels = imaging.copyRotate(pixels, angle: rotation);
    return _jpeg(pixels);
  } catch (_) {
    throw const FormatException(_photoError);
  }
}

Uint8List _jpeg(imaging.Image source) {
  _checkDimensions(source.width, source.height);
  // copyResize also bakes every EXIF orientation, including mirrored photos.
  final orientation = source.exif.imageIfd.orientation ?? 1;
  final swapsAxes = orientation >= 5 && orientation <= 8;
  final width = swapsAxes ? source.height : source.width;
  final height = swapsAxes ? source.width : source.height;
  final ratio = math.min(1.0, sousChefPhotoLongEdge / math.max(width, height));
  final prepared = imaging.copyResize(
    source,
    width: math.max(1, (width * ratio).round()),
    height: math.max(1, (height * ratio).round()),
    interpolation: imaging.Interpolation.average,
  );
  // The encoder copies metadata unless given a new pixel-only image.
  final rgb = imaging.Image(
    width: prepared.width,
    height: prepared.height,
    numChannels: 3,
  );
  for (final pixel in prepared) {
    final alpha = pixel.aNormalized;
    rgb.setPixelRgb(
      pixel.x,
      pixel.y,
      (pixel.rNormalized * alpha * 255 + 255 * (1 - alpha)).round(),
      (pixel.gNormalized * alpha * 255 + 255 * (1 - alpha)).round(),
      (pixel.bNormalized * alpha * 255 + 255 * (1 - alpha)).round(),
    );
  }
  return imaging.encodeJpg(rgb, quality: 88);
}
