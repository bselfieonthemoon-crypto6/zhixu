import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_saver/file_saver.dart';
import 'package:material_ui/material_ui.dart';
import 'production_pdf.dart';
import 'draft.dart';

Future<void> exportProduction(
  WorkDraft work,
  Json sheet,
  Json? order,
  bool confirmed,
  bool pdf,
) async {
  if (pdf) {
    final output = await buildProductionPdf(work, sheet, order, confirmed);
    await FileSaver.instance.saveAs(
      name: order == null ? '板单-${sheet['id']}' : '生产单-${order['id']}',
      fileExtension: 'pdf',
      bytes: output,
      mimeType: MimeType.custom,
      customMimeType: 'application/pdf',
    );
    return;
  }
  const width = 900, height = 1240, margin = 48.0;
  final pages = <ui.Image>[];
  var recorder = ui.PictureRecorder();
  var canvas = ui.Canvas(recorder);
  double y = margin;
  void startPage() {
    recorder = ui.PictureRecorder();
    canvas = ui.Canvas(recorder);
    canvas.drawColor(Colors.white, ui.BlendMode.src);
    y = margin;
  }

  Future<void> finishPage() async {
    final pic = recorder.endRecording();
    try {
      pages.add(await pic.toImage(width, height));
    } finally {
      pic.dispose();
    }
  }

  Future<void> line(String text, {double size = 19, bool bold = false}) async {
    final paint = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          fontFamily: 'Studio Sans',
          fontFamilyFallback: const [
            'PingFang SC',
            'Microsoft YaHei',
            'sans-serif',
          ],
          color: const Color(0xff20221f),
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width - margin * 2);
    // Draw whole typeset lines per page so long order notes and material descriptions remain legible.
    for (final metric in paint.computeLineMetrics()) {
      if (y + metric.height > height - margin) {
        await finishPage();
        startPage();
      }
      final top = metric.baseline - metric.ascent;
      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(margin, y, width - 2 * margin, metric.height),
      );
      paint.paint(canvas, Offset(margin, y - top));
      canvas.restore();
      y += metric.height;
    }
    y += 10;
    paint.dispose();
  }

  final images = [
    if (work.source != null) work.source!,
    ...(work.files['back'] ?? <WorkImage>[]),
  ];
  try {
    startPage();
    await line(
      '织序 · ${order == null ? '板单（成衣规格）' : '生产单与板单'}',
      size: 36,
      bold: true,
    );
    await line(
      '${order?['id'] ?? sheet['id']}　${sheet['date']}　${confirmed ? '成衣尺寸已人工核对' : '尺寸建议 · 待核对'}',
    );
    await line('款号　${work.params['code']}　　款名　${work.params['name']}');
    await line('客户　${work.params['customer']}　　联系方式　${work.params['contact']}');
    var x = margin;
    for (final im in images) {
      final codec = await ui.instantiateImageCodec(
        im.file.bytes,
        targetHeight: 180,
      );
      final photo = (await codec.getNextFrame()).image;
      try {
        final ratio = photo.width / photo.height;
        final w = (180 * ratio).clamp(0.0, 300.0);
        canvas.drawImageRect(
          photo,
          Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
          Rect.fromLTWH(x, y, w, w / ratio),
          Paint(),
        );
        x += w + 12;
      } finally {
        photo.dispose();
        codec.dispose();
      }
    }
    if (images.isNotEmpty) y += 195;
    await line('尺码依据　${sheet['chart']}　 ·　${sheet['sizes'].join(' / ')}');
    await line('${sheet['source']}', size: 16);
    for (final d in records(sheet['dimensions'])) {
      await line(
        '${d['label']}　　${(d['values'] as Json).entries.map((e) => '${e.key}　${e.value}').join('　 /　 ')}　cm　${productionTolerance(d)}',
        bold: true,
      );
      await line('${d['method']}　${d['origin']}', size: 16);
    }
    for (final (k, label) in [
      ('colors', '实际颜色'),
      ('material', '面料'),
      ('craft', '工艺'),
      ('notes', '补充说明'),
    ]) {
      if (work.params[k]?.toString().isNotEmpty == true)
        await line('$label　${work.params[k]}');
    }
    if (order != null) {
      await line('制作订单', size: 30, bold: true);
      await line('供应商　${order['supplier']}　　交期　${order['deadline']}');
      for (final r in records(order['rows'])) {
        await line(
          '${r['color']}　${r['size']}　× ${r['qty']} 件　单价 ¥${(r['unitCents'] / 100).toStringAsFixed(2)}',
        );
      }
      await line(
        '共 ${order['quantity']} 件　　合计 ¥${(order['amountCents'] / 100).toStringAsFixed(2)}',
        bold: true,
      );
      if (order['notes'] != '') await line(order['notes']);
    }
    for (final im in work.files['_productionDetails'] ?? <WorkImage>[]) {
      if (y > height - margin - 290) {
        await finishPage();
        startPage();
      }
      await line(im.description.isEmpty ? '工艺细节' : im.description, bold: true);
      final codec = await ui.instantiateImageCodec(
        im.file.bytes,
        targetWidth: 640,
        allowUpscaling: false,
      );
      final photo = (await codec.getNextFrame()).image;
      try {
        final ratio = photo.width / photo.height;
        final h = (500 / ratio).clamp(0.0, 220.0);
        canvas.drawImageRect(
          photo,
          Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()),
          Rect.fromLTWH(margin, y, h * ratio, h),
          Paint(),
        );
        y += h + 15;
      } finally {
        photo.dispose();
        codec.dispose();
      }
    }
    await finishPage();
    final Uint8List output;
    {
      if (pages.length > 12) throw const FormatException('单据较长，请导出分页 PDF');
      final r = ui.PictureRecorder(), c = ui.Canvas(r);
      for (final (i, p) in pages.indexed) {
        c.drawImage(p, Offset(0, (i * height).toDouble()), Paint());
      }
      final picture = r.endRecording();
      final combined = await picture.toImage(width, height * pages.length);
      try {
        output = (await combined.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List();
      } finally {
        picture.dispose();
        combined.dispose();
      }
    }
    await FileSaver.instance.saveAs(
      name: order?['id'] ?? sheet['id'],
      fileExtension: pdf ? 'pdf' : 'png',
      bytes: output,
      mimeType: MimeType.custom,
      customMimeType: pdf ? 'application/pdf' : 'image/png',
    );
  } finally {
    for (final p in pages) {
      p.dispose();
    }
  }
}

Uint8List buildProductionData(
  WorkDraft work,
  Json sheet,
  Json? order,
  bool confirmed,
  String format,
) {
  final csv = format == 'CSV';
  if (csv && order == null) throw const FormatException('请先生成制作订单');
  String cell(dynamic value) {
    var text = value?.toString() ?? '';
    if (RegExp(r'^\s*[=+@-]').hasMatch(text)) text = "'$text";
    return '"${text.replaceAll('"', '""')}"';
  }

  final contents = csv
      ? '\uFEFF' +
            [
              [
                '订单号',
                '规格单号',
                '款号',
                '下单日期',
                '交期',
                '客户',
                '供应商',
                '颜色',
                '尺码',
                '数量 / 件',
                '单价 / 元',
                '金额 / 元',
              ],
              for (final row in records(order!['rows']))
                [
                  order['id'],
                  sheet['id'],
                  work.params['code'],
                  order['date'],
                  order['deadline'],
                  work.params['customer'],
                  order['supplier'],
                  row['color'],
                  row['size'],
                  row['qty'],
                  (row['unitCents'] / 100).toStringAsFixed(2),
                  (row['amountCents'] / 100).toStringAsFixed(2),
                ],
              [
                order['id'],
                sheet['id'],
                work.params['code'],
                '',
                '',
                '',
                '',
                '合计',
                '',
                order['quantity'],
                '',
                (order['amountCents'] / 100).toStringAsFixed(2),
              ],
            ].map((row) => row.map(cell).join(',')).join('\r\n')
      : const JsonEncoder.withIndent('  ').convert({
          'sheet': sheet,
          'confirmed': confirmed,
          'fields': {
            for (final f in work.fields) f['id']: work.params[f['id']],
          },
          if (order != null) 'order': order,
          'details': [
            for (final im in work.files['_productionDetails'] ?? <WorkImage>[])
              {
                'file': im.file.name,
                'note': im.description,
                if (im.file.galleryId != null) 'galleryId': im.file.galleryId,
                'sha256': im.digest,
              },
          ],
        });
  return Uint8List.fromList(utf8.encode(contents));
}

Future<void> exportProductionData(
  WorkDraft work,
  Json sheet,
  Json? order,
  bool confirmed,
  String format,
) async {
  final csv = format == 'CSV';
  await FileSaver.instance.saveAs(
    name: order?['id'] ?? sheet['id'],
    fileExtension: format.toLowerCase(),
    bytes: buildProductionData(work, sheet, order, confirmed, format),
    mimeType: MimeType.custom,
    customMimeType: csv ? 'text/csv' : 'application/json',
  );
}
