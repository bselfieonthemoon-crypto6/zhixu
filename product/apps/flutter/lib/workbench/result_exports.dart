import '../dialog_buttons.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_saver/file_saver.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';
import '../module_buttons.dart';
import 'draft.dart';
import 'swatch_sheet.dart';

String safeResultName(String name) =>
    name.replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f]'), '_');

Future<void> saveResultBytes(String name, Uint8List bytes, String mime) async {
  final ext = {
    'image/jpeg': 'jpg',
    'image/webp': 'webp',
    'image/png': 'png',
  }[mime];
  if (ext == null) throw const FormatException('不支持的图片格式');
  await FileSaver.instance.saveAs(
    name: safeResultName(name),
    fileExtension: ext,
    bytes: bytes,
    mimeType: MimeType.custom,
    customMimeType: mime,
  );
}

typedef FrameSettings = ({
  int width,
  int height,
  int padding,
  String format,
  int brightness,
});
const defaultFrame = (
  width: 1200,
  height: 1600,
  padding: 8,
  format: 'png',
  brightness: 100,
);

ColorFilter whiteBrightness(int percent) {
  final gain = percent / 100;
  return ColorFilter.matrix([
    gain,
    0,
    0,
    0,
    0,
    0,
    gain,
    0,
    0,
    0,
    0,
    0,
    gain,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);
}

FrameSettings whiteFrameFor(WorkDraft draft) {
  final saved = draft.params['_whiteExport'];
  final values = saved is Map ? saved : const {};
  int bounded(dynamic value, int fallback, int min, int max) =>
      value is num ? value.round().clamp(min, max) : fallback;
  return (
    width: bounded(values['width'], defaultFrame.width, 100, 4096),
    height: bounded(values['height'], defaultFrame.height, 100, 4096),
    padding: bounded(values['padding'], defaultFrame.padding, 0, 40),
    format: values['format'] == 'jpeg' ? 'jpeg' : 'png',
    brightness: bounded(draft.params['brightness'], 100, 50, 150),
  );
}

Future<FrameSettings?> frameSettings(
  BuildContext context,
  FrameSettings initial,
) async {
  var width = initial.width.toString(),
      height = initial.height.toString(),
      margin = initial.padding.toString(),
      format = initial.format,
      brightness = initial.brightness;
  final form = GlobalKey<FormState>();
  return showDialog<FrameSettings>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) {
        Widget number(
          String title,
          String value,
          int min,
          int max,
          ValueChanged<String> set,
        ) => TextFormField(
          initialValue: value,
          decoration: InputDecoration(labelText: title),
          keyboardType: TextInputType.number,
          onChanged: set,
          validator: (v) {
            final n = int.tryParse(v ?? '');
            return n == null || n < min || n > max ? '请输入 $min 至 $max' : null;
          },
        );
        return AlertDialog(
          title: const Text('成品图导出设置'),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    number('宽度 px', width, 100, 4096, (v) => width = v),
                    const SizedBox(height: 8),
                    number('高度 px', height, 100, 4096, (v) => height = v),
                    const SizedBox(height: 8),
                    number('留白 %', margin, 0, 40, (v) => margin = v),
                    const SizedBox(height: 8),
                    Text('亮度 $brightness%'),
                    Slider.adaptive(
                      value: brightness.toDouble(),
                      min: 50,
                      max: 150,
                      divisions: 100,
                      onChanged: (v) => update(() => brightness = v.round()),
                    ),
                    ModuleButtons(
                      maxColumns: 2,
                      children: [
                        for (final f in ['png', 'jpeg'])
                          ChoiceChip(
                            label: Text(f.toUpperCase()),
                            selected: f == format,
                            onSelected: (_) => update(() => format = f),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            DialogButtons(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () {
                    if (form.currentState!.validate())
                      Navigator.pop(c, (
                        width: int.parse(width),
                        height: int.parse(height),
                        padding: int.parse(margin),
                        brightness: brightness,
                        format: format,
                      ));
                  },
                  child: const Text('应用设置'),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}

Future<Uint8List> renderWhiteExport(
  Uint8List bytes,
  FrameSettings settings,
) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final photo = (await codec.getNextFrame()).image;
  try {
    final width = settings.width.toDouble(),
        height = settings.height.toDouble();
    final inset = math.min(width, height) * settings.padding / 100;
    final scale = math.min(
      (width - inset * 2) / photo.width,
      (height - inset * 2) / photo.height,
    );
    final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
    canvas.drawColor(Colors.white, BlendMode.src);
    final paint = Paint()
      ..filterQuality = FilterQuality.high
      ..colorFilter = whiteBrightness(settings.brightness);
    canvas.drawImageRect(
      photo,
      Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
      Rect.fromCenter(
        center: Offset(width / 2, height / 2),
        width: photo.width * scale,
        height: photo.height * scale,
      ),
      paint,
    );
    final pic = recorder.endRecording();
    try {
      final image = await pic.toImage(settings.width, settings.height);
      try {
        final data = await image.toByteData(
          format: settings.format == 'jpeg'
              ? ui.ImageByteFormat.rawStraightRgba
              : ui.ImageByteFormat.png,
        );
        if (data == null) throw StateError('图片编码失败');
        if (settings.format != 'jpeg')
          return data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
        return im.encodeJpg(
          im.Image.fromBytes(
            width: image.width,
            height: image.height,
            bytes: data.buffer,
            bytesOffset: data.offsetInBytes,
            numChannels: 4,
          ),
          quality: 94,
        );
      } finally {
        image.dispose();
      }
    } finally {
      pic.dispose();
    }
  } finally {
    photo.dispose();
    codec.dispose();
  }
}

List<String> swatchRecipe(Json item, Json job, WorkDraft work) => [
  ...swatchPlanLines(item, job),
  ...swatchMeasurementLines(
    work.params['_samples:${item['id']}'] as Map? ?? {},
  ),
];

Future<Uint8List> renderDesignCard(
  String title,
  Uint8List bytes,
  List<String> lines, {
  String? documentKind,
}) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final photo = (await codec.getNextFrame()).image;
  const width = 960,
      margin = 48.0,
      body = 864.0,
      labelWidth = 155.0,
      gutter = 24.0;
  const ink = Color(0xff222621), secondary = Color(0xff4b554d);
  final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
  final divider = Paint()..color = const Color(0xffd5dacf);
  double write(
    String text,
    double x,
    double y,
    double available,
    double size, {
    FontWeight weight = FontWeight.normal,
    Color color = ink,
  }) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Studio Sans',
          fontFamilyFallback: const [
            'PingFang SC',
            'Microsoft YaHei',
            'sans-serif',
          ],
          color: color,
          fontWeight: weight,
          fontSize: size,
          height: 1.4,
        ),
      ),
    );
    try {
      painter.layout(maxWidth: available);
      painter.paint(canvas, Offset(x, y));
      return painter.height;
    } finally {
      painter.dispose();
    }
  }

  try {
    canvas.drawColor(Colors.white, BlendMode.src);
    var y = margin;
    if (documentKind != null)
      y += write(documentKind, margin, y, body, 21, color: secondary) + 4;
    y += write(title, margin, y, body, 36, weight: FontWeight.w700) + 20;
    final photoHeight = math.min(640.0, body * photo.height / photo.width);
    final box = Rect.fromLTWH(margin, y, body, photoHeight);
    canvas.drawRect(box, Paint()..color = const Color(0xfff6f7f3));
    final scale = math.min(body / photo.width, photoHeight / photo.height);
    canvas.drawImageRect(
      photo,
      Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
      Rect.fromCenter(
        center: box.center,
        width: photo.width * scale,
        height: photo.height * scale,
      ),
      Paint()..filterQuality = FilterQuality.high,
    );
    y = box.bottom + 24;
    for (final line in lines.where((line) => line.trim().isNotEmpty)) {
      final sep = line.indexOf('　');
      canvas.drawLine(Offset(margin, y), Offset(width - margin, y), divider);
      y += 12;
      if (sep > 0 && sep <= 12) {
        final labelHeight = write(
          line.substring(0, sep),
          margin,
          y,
          labelWidth,
          21,
          color: secondary,
        );
        final valueHeight = write(
          line.substring(sep + 1).trim(),
          margin + labelWidth + gutter,
          y,
          body - labelWidth - gutter,
          23,
        );
        y += math.max(labelHeight, valueHeight);
      } else {
        y += write(line, margin, y, body, 23);
      }
      y += 12;
    }
    final picture = recorder.endRecording();
    try {
      final out = await picture.toImage(width, (y + margin).ceil());
      try {
        final png = await out.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) throw StateError('方案卡编码失败');
        return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
      } finally {
        out.dispose();
      }
    } finally {
      picture.dispose();
    }
  } finally {
    photo.dispose();
    codec.dispose();
  }
}
