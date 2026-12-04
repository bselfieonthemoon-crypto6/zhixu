import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;
import 'package:mime/mime.dart';

const studioInputByteLimit = 12 * 1024 * 1024;
const studioOutputByteLimit = 68 * 1024 * 1024;

Future<double> studioInputAspect(Uint8List bytes) async {
  if (bytes.length > studioInputByteLimit) {
    throw const FormatException('每张图片最多 12 MiB');
  }
  final decoder = switch (lookupMimeType('', headerBytes: bytes)) {
    'image/jpeg' => img.JpegDecoder(),
    'image/png' => img.PngDecoder(maxPixels: 0),
    'image/webp' => img.WebPDecoder()..maxPixels = 0,
    _ => throw const FormatException('请选择 JPG、PNG 或 WebP 图片'),
  };
  // Read dimensions before the native or web codec allocates decoded pixels.
  final info = decoder.startDecode(bytes);
  if (info == null || info.width <= 0 || info.height <= 0) {
    throw const FormatException('图片无法读取，请重新选择');
  }
  if (info.width > 16384 ||
      info.height > 16384 ||
      info.width * info.height > 40000000) {
    throw const FormatException('图片不能超过 4000 万像素，单边最多 16384 像素');
  }
  if (info.numFrames > 1 || (info is img.WebPInfo && info.hasAnimation)) {
    throw const FormatException('请选择静态图片');
  }
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    if (codec.frameCount != 1) throw const FormatException('请选择静态图片');
    final frame = await codec.getNextFrame();
    try {
      return frame.image.width / frame.image.height;
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
