import 'dart:convert';
import 'dart:typed_data';

import 'package:cookdex/sous_chef_photos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as imaging;

const _colors = [(255, 0, 0), (0, 255, 0), (0, 0, 255), (255, 255, 0)];
const _yuvColors = [
  (82, 90, 240),
  (145, 54, 34),
  (41, 240, 110),
  (210, 16, 146),
];

imaging.Image _quadrants({int width = 32, int height = 24}) {
  final image = imaging.Image(width: width, height: height, numChannels: 3);
  for (final pixel in image) {
    final color =
        _colors[(pixel.y < height ~/ 2 ? 0 : 2) +
            (pixel.x < width ~/ 2 ? 0 : 1)];
    pixel.setRgb(color.$1, color.$2, color.$3);
  }
  return image;
}

void _expectCorners(imaging.Image image, List<int> expected) {
  final corners = [
    (image.width ~/ 4, image.height ~/ 4),
    (image.width * 3 ~/ 4, image.height ~/ 4),
    (image.width ~/ 4, image.height * 3 ~/ 4),
    (image.width * 3 ~/ 4, image.height * 3 ~/ 4),
  ];
  for (var index = 0; index < corners.length; index++) {
    final pixel = image.getPixel(corners[index].$1, corners[index].$2);
    final color = _colors[expected[index]];
    expect(pixel.r, closeTo(color.$1, 9), reason: 'corner $index red');
    expect(pixel.g, closeTo(color.$2, 9), reason: 'corner $index green');
    expect(pixel.b, closeTo(color.$3, 9), reason: 'corner $index blue');
  }
}

SousChefPhotoFrame _yuv({int pixelStride = 1, int rotation = 0}) {
  const width = 32, height = 24;
  final yStride = width + 7,
      uStride = 16 * pixelStride + 5,
      vStride = 16 * pixelStride + 9;
  final y = Uint8List(yStride * height)..fillRange(0, yStride * height, 250);
  final u = Uint8List(uStride * 12)..fillRange(0, uStride * 12, 250);
  final v = Uint8List(vStride * 12)..fillRange(0, vStride * 12, 250);
  for (var row = 0; row < height; row++) {
    for (var col = 0; col < width; col++) {
      final color =
          _yuvColors[(row < height ~/ 2 ? 0 : 2) + (col < width ~/ 2 ? 0 : 1)];
      y[row * yStride + col] = color.$1;
      u[(row ~/ 2) * uStride + (col ~/ 2) * pixelStride] = color.$2;
      v[(row ~/ 2) * vStride + (col ~/ 2) * pixelStride] = color.$3;
    }
  }
  return SousChefPhotoFrame(
    width: width,
    height: height,
    rotation: rotation,
    format: SousChefPhotoFrameFormat.yuv420,
    planes: [
      SousChefPhotoPlane(bytes: y, rowStride: yStride),
      SousChefPhotoPlane(
        bytes: u,
        rowStride: uStride,
        pixelStride: pixelStride,
      ),
      SousChefPhotoPlane(
        bytes: v,
        rowStride: vStride,
        pixelStride: pixelStride,
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final entry in <int, List<int>>{
    1: [0, 1, 2, 3],
    2: [1, 0, 3, 2],
    3: [3, 2, 1, 0],
    4: [2, 3, 0, 1],
    5: [0, 2, 1, 3],
    6: [2, 0, 3, 1],
    7: [3, 1, 2, 0],
    8: [1, 3, 0, 2],
  }.entries) {
    test(
      'photo EXIF orientation ${entry.key} is baked and metadata removed',
      () async {
        final source = _quadrants();
        source.exif.imageIfd.orientation = entry.key;
        source.exif.imageIfd.make = 'synthetic-private-camera';
        source.exif.imageIfd.model = 'synthetic-private-model';
        final result = await prepareSousChefPhoto(
          imaging.encodeJpg(source, quality: 100),
        );
        final decoded = imaging.decodeJpg(result)!;
        expect(decoded.width, entry.key >= 5 ? 24 : 32);
        expect(decoded.height, entry.key >= 5 ? 32 : 24);
        _expectCorners(decoded, entry.value);
        expect(imaging.decodeJpgExif(result)?.isEmpty ?? true, isTrue);
        expect(latin1.decode(result), isNot(contains('synthetic-private')));
      },
    );
  }

  test(
    'prepared photo has bounded longest edge and never enlarges a small input',
    () async {
      final large = await prepareSousChefPhoto(
        imaging.encodePng(_quadrants(width: 2000, height: 1000)),
      );
      final largeImage = imaging.decodeJpg(large)!;
      expect((largeImage.width, largeImage.height), (1600, 800));
      _expectCorners(largeImage, [0, 1, 2, 3]);
      final small = await prepareSousChefPhoto(imaging.encodePng(_quadrants()));
      expect(
        (imaging.decodeJpg(small)!.width, imaging.decodeJpg(small)!.height),
        (32, 24),
      );
    },
  );

  test('transparent image becomes a fresh white-backed JPEG', () async {
    final source = imaging.Image(width: 8, height: 8, numChannels: 4);
    final result = imaging.decodeJpg(
      await prepareSousChefPhoto(imaging.encodePng(source)),
    )!;
    final pixel = result.getPixel(4, 4);
    expect((pixel.r, pixel.g, pixel.b), (255, 255, 255));
  });

  test('animated input contributes only its first frame', () async {
    final first = _quadrants();
    final second = _quadrants()..clear(imaging.ColorRgb8(255, 255, 255));
    final gif =
        imaging.GifEncoder(
            quantizerType: imaging.QuantizerType.octree,
            dither: imaging.DitherKernel.none,
          )
          ..addFrame(first)
          ..addFrame(second);
    final encoded = gif.finish()!;
    // Verify the synthetic animation itself before testing first-frame choice.
    final animation = imaging.decodeGif(encoded)!;
    expect(animation.numFrames, 2);
    _expectCorners(animation.frames.first, [0, 1, 2, 3]);
    expect(animation.frames.last.getPixel(8, 18).b, 255);
    final result = await prepareSousChefPhoto(encoded);
    _expectCorners(imaging.decodeJpg(result)!, [0, 1, 2, 3]);
  });

  for (final stride in [1, 2]) {
    test(
      'camera YUV420 respects separate padded planes and pixel stride $stride',
      () async {
        final result = await prepareSousChefCameraFrame(
          _yuv(pixelStride: stride),
        );
        _expectCorners(imaging.decodeJpg(result)!, [0, 1, 2, 3]);
      },
    );
  }

  test('camera NV21 respects padded row stride and VU order', () async {
    const width = 32, height = 24, stride = 38;
    final bytes = Uint8List(stride * (height + height ~/ 2));
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final color =
            _yuvColors[(y < height ~/ 2 ? 0 : 2) + (x < width ~/ 2 ? 0 : 1)];
        bytes[y * stride + x] = color.$1;
        final uv = stride * height + (y ~/ 2) * stride + (x ~/ 2) * 2;
        bytes[uv] = color.$3;
        bytes[uv + 1] = color.$2;
      }
    }
    final result = await prepareSousChefCameraFrame(
      SousChefPhotoFrame(
        width: width,
        height: height,
        format: SousChefPhotoFrameFormat.nv21,
        planes: [SousChefPhotoPlane(bytes: bytes, rowStride: stride)],
      ),
    );
    _expectCorners(imaging.decodeJpg(result)!, [0, 1, 2, 3]);
  });

  for (final entry in <int, List<int>>{
    90: [2, 0, 3, 1],
    180: [3, 2, 1, 0],
    270: [1, 3, 0, 2],
  }.entries) {
    test(
      'camera rotation ${entry.key} keeps the selected image upright',
      () async {
        final result = await prepareSousChefCameraFrame(
          _yuv(rotation: entry.key),
        );
        final decoded = imaging.decodeJpg(result)!;
        expect(decoded.width, entry.key == 180 ? 32 : 24);
        _expectCorners(decoded, entry.value);
      },
    );
  }

  test('BGRA camera input respects row and pixel padding', () async {
    final source = _quadrants();
    const stride = 32 * 5 + 11;
    final bytes = Uint8List(stride * 24);
    for (final pixel in source) {
      final offset = pixel.y * stride + pixel.x * 5;
      bytes[offset] = pixel.b.toInt();
      bytes[offset + 1] = pixel.g.toInt();
      bytes[offset + 2] = pixel.r.toInt();
      bytes[offset + 3] = 255;
    }
    final frame = SousChefPhotoFrame(
      width: 32,
      height: 24,
      format: SousChefPhotoFrameFormat.bgra8888,
      planes: [
        SousChefPhotoPlane(bytes: bytes, rowStride: stride, pixelStride: 5),
      ],
    );
    bytes.fillRange(0, bytes.length, 0); // Selection owns its own frame bytes.
    _expectCorners(
      imaging.decodeJpg(await prepareSousChefCameraFrame(frame))!,
      [0, 1, 2, 3],
    );
  });

  test(
    'malformed and oversized encoded images fail without a prepared photo',
    () async {
      for (final bytes in [
        Uint8List(0),
        Uint8List.fromList([1, 2, 3]),
        Uint8List(sousChefPhotoMaxBytes + 1),
      ]) {
        await expectLater(prepareSousChefPhoto(bytes), throwsFormatException);
      }
      final png = imaging.encodePng(_quadrants());
      final oversizedHeader = Uint8List.fromList(png);
      ByteData.sublistView(oversizedHeader).setUint32(16, 100000);
      await expectLater(
        prepareSousChefPhoto(oversizedHeader),
        throwsFormatException,
      );
    },
  );

  test(
    'malformed camera dimensions, strides, plane count and rotation fail',
    () async {
      final good = _yuv();
      final invalid = [
        SousChefPhotoFrame(
          width: 0,
          height: 24,
          format: good.format,
          planes: good.planes,
        ),
        SousChefPhotoFrame(
          width: 100000,
          height: 100000,
          format: good.format,
          planes: good.planes,
        ),
        SousChefPhotoFrame(
          width: 32,
          height: 24,
          format: good.format,
          planes: good.planes.take(2).toList(),
        ),
        SousChefPhotoFrame(
          width: 32,
          height: 24,
          format: good.format,
          planes: good.planes,
          rotation: 45,
        ),
        SousChefPhotoFrame(
          width: 32,
          height: 24,
          format: good.format,
          planes: [
            SousChefPhotoPlane(bytes: Uint8List(2), rowStride: 32),
            ...good.planes.skip(1),
          ],
        ),
        SousChefPhotoFrame(
          width: 32,
          height: 24,
          format: good.format,
          planes: [
            SousChefPhotoPlane(bytes: Uint8List(32 * 24), rowStride: 2),
            ...good.planes.skip(1),
          ],
        ),
      ];
      for (final frame in invalid) {
        await expectLater(
          prepareSousChefCameraFrame(frame),
          throwsFormatException,
        );
      }
    },
  );
}
