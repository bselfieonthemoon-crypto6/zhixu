import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'draft.dart';
import 'image_editor_surface.dart';

/// Sample one original pixel. Resizing an entire photograph before choosing a
/// pixel averages yarn edges and makes a manual source-color rule inaccurate.
Future<String?> garmentPixel(ui.Image source, Offset normalized) async {
  final x = (normalized.dx * source.width).floor().clamp(0, source.width - 1);
  final y = (normalized.dy * source.height).floor().clamp(0, source.height - 1);
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  canvas.drawImageRect(
    source,
    ui.Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
    const ui.Rect.fromLTWH(0, 0, 1, 1),
    ui.Paint()..filterQuality = ui.FilterQuality.none,
  );
  final picture = rec.endRecording();
  try {
    final pixel = await picture.toImage(1, 1);
    try {
      final data = await pixel.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (data == null || data.getUint8(3) == 0) return null;
      return '#${[0, 1, 2].map((i) => data.getUint8(i).toRadixString(16).padLeft(2, '0')).join().toUpperCase()}';
    } finally {
      pixel.dispose();
    }
  } finally {
    picture.dispose();
  }
}

Future<String?> sampleGarmentColor(
  BuildContext context,
  WorkImage source, {
  String title = '在原款上点选颜色',
}) async {
  final codec = await ui.instantiateImageCodec(source.file.bytes);
  final frame = await codec.getNextFrame();
  try {
    if (!context.mounted) return null;
    String? issue;
    var pending = false;
    return await showImageEditor<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, refresh) => ImageEditorPanel(
          title: title,
          child: Column(
            children: [
              LayoutBuilder(
                builder: (ctx, b) {
                  final width = math.min(
                    b.maxWidth,
                    MediaQuery.sizeOf(ctx).height * .55 * source.aspect,
                  );
                  return Center(
                    child: SizedBox(
                      width: width,
                      height: width / source.aspect,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (event) async {
                          if (pending) return;
                          pending = true;
                          try {
                            final hex = await garmentPixel(
                              frame.image,
                              Offset(
                                event.localPosition.dx / width,
                                event.localPosition.dy /
                                    (width / source.aspect),
                              ),
                            );
                            if (!c.mounted) return;
                            if (hex != null) {
                              Navigator.pop(c, hex);
                            } else {
                              refresh(() => issue = '此像素透明，请点选有颜色的区域。');
                            }
                          } finally {
                            pending = false;
                          }
                        },
                        child: RawImage(image: frame.image, fit: BoxFit.fill),
                      ),
                    ),
                  );
                },
              ),
              if (issue != null) Text(issue!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
  } finally {
    frame.image.dispose();
    codec.dispose();
  }
}
