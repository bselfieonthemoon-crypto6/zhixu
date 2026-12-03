import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import '../studio_api.dart';
import 'draft.dart';

Future<WorkImage> prepareSketchInput(
  WorkImage source,
  int angle,
  Json? rect,
) async {
  final bytes = await compute(_transform, (source.file.bytes, angle, rect));
  return WorkImage.read(
    PickedFileData('${source.file.name} · 整理.png', bytes, 'image/png'),
  );
}

Uint8List _transform((Uint8List, int, Json?) request) {
  final (bytes, angle, rect) = request;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('图片解码失败');
  var picture = img.bakeOrientation(decoded);
  if (rect != null) {
    final x = (picture.width * (rect['x'] as num)).round().clamp(
      0,
      picture.width - 1,
    );
    final y = (picture.height * (rect['y'] as num)).round().clamp(
      0,
      picture.height - 1,
    );
    final width = (picture.width * (rect['width'] as num)).round().clamp(
      1,
      picture.width - x,
    );
    final height = (picture.height * (rect['height'] as num)).round().clamp(
      1,
      picture.height - y,
    );
    picture = img.copyCrop(picture, x: x, y: y, width: width, height: height);
  }
  if (angle != 0) picture = img.copyRotate(picture, angle: angle);
  return img.encodePng(picture);
}
