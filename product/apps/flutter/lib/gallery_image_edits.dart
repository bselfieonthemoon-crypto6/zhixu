import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as im;

typedef SampledColor = ({int from, int to, double tolerance, double strength});
typedef CropBounds = ({double left, double top, double right, double bottom});

enum FrameAction { crop, rotateLeft, rotateRight, flipHorizontal, flipVertical }

typedef FrameEdit = ({FrameAction action, CropBounds? bounds});

class GalleryImageEdits {
  const GalleryImageEdits({
    this.tone = const [1, 1, 1, 0],
    this.colors = const [],
    this.frame = const [],
  });
  final List<double> tone;
  final List<SampledColor> colors;
  final List<FrameEdit> frame;

  GalleryImageEdits copyWith({
    List<double>? tone,
    List<SampledColor>? colors,
    List<FrameEdit>? frame,
  }) => GalleryImageEdits(
    tone: tone ?? this.tone,
    colors: colors ?? this.colors,
    frame: frame ?? this.frame,
  );
}

im.Image decodeEditorImage(Uint8List bytes) {
  final decoded = im.decodeImage(bytes);
  if (decoded == null) throw const FormatException('无法解析图片');
  return im
      .bakeOrientation(decoded)
      .convert(format: im.Format.uint8, numChannels: 4);
}

im.Image editorPreview(Uint8List bytes) {
  final image = decodeEditorImage(bytes);
  final scale = 512 / math.max(image.width, image.height);
  if (scale >= 1) return image;
  return im.copyResize(
    image,
    width: math.max(1, (image.width * scale).round()),
    height: math.max(1, (image.height * scale).round()),
  );
}

im.Image applyEditorFrame(im.Image source, List<FrameEdit> steps) {
  var image = source;
  for (final step in steps) {
    switch (step.action) {
      case FrameAction.crop:
        final box = step.bounds!;
        final x = (box.left * image.width).round().clamp(0, image.width - 1);
        final y = (box.top * image.height).round().clamp(0, image.height - 1);
        final right = (box.right * image.width).round().clamp(
          x + 1,
          image.width,
        );
        final bottom = (box.bottom * image.height).round().clamp(
          y + 1,
          image.height,
        );
        image = im.copyCrop(
          image,
          x: x,
          y: y,
          width: right - x,
          height: bottom - y,
        );
      case FrameAction.rotateLeft:
      case FrameAction.rotateRight:
        image = im.copyRotate(
          image,
          angle: step.action == FrameAction.rotateLeft ? -90 : 90,
        );
      case FrameAction.flipHorizontal:
      case FrameAction.flipVertical:
        image = im.flip(
          im.Image.from(image),
          direction: step.action == FrameAction.flipHorizontal
              ? im.FlipDirection.horizontal
              : im.FlipDirection.vertical,
        );
    }
  }
  return image;
}

im.Image applyEditorColors(im.Image source, GalleryImageEdits edits) {
  final [brightness, contrast, saturation, warmth] = edits.tone;
  if (brightness == 1 &&
      contrast == 1 &&
      saturation == 1 &&
      warmth == 0 &&
      edits.colors.every((rule) => rule.from == rule.to || rule.strength == 0))
    return source;
  final image = im.Image.from(source);
  for (final p in image) {
    double r = p.r.toDouble(), g = p.g.toDouble(), b = p.b.toDouble();
    SampledColor? nearest;
    var best = double.infinity;
    for (final rule in edits.colors) {
      final dr = r - (rule.from >> 16),
          dg = g - ((rule.from >> 8) & 255),
          db = b - (rule.from & 255);
      final squared = (dr * dr + dg * dg + db * db) / 3;
      final radius = rule.tolerance * 2.55;
      if (squared <= radius * radius && squared < best) {
        best = squared;
        nearest = rule;
      }
    }
    if (nearest != null) {
      final radius = nearest.tolerance * 2.55;
      final feather = best == 0
          ? 1.0
          : ((radius - math.sqrt(best)) / math.max(1, radius * .25)).clamp(
              0.0,
              1.0,
            );
      final amount = feather * nearest.strength;
      r += ((nearest.to >> 16) - (nearest.from >> 16)) * amount;
      g += (((nearest.to >> 8) & 255) - ((nearest.from >> 8) & 255)) * amount;
      b += ((nearest.to & 255) - (nearest.from & 255)) * amount;
    }
    r = (r * brightness - 127.5) * contrast + 127.5;
    g = (g * brightness - 127.5) * contrast + 127.5;
    b = (b * brightness - 127.5) * contrast + 127.5;
    final l = .2126 * r + .7152 * g + .0722 * b;
    p
      ..r = (l + (r - l) * saturation + warmth * .8).round().clamp(0, 255)
      ..g = (l + (g - l) * saturation).round().clamp(0, 255)
      ..b = (l + (b - l) * saturation - warmth * .8).round().clamp(0, 255);
  }
  return image;
}

Uint8List exportEditorImage((Uint8List, GalleryImageEdits) request) {
  final (bytes, edits) = request;
  final frame = applyEditorFrame(decodeEditorImage(bytes), edits.frame);
  return im.encodePng(applyEditorColors(frame, edits));
}
