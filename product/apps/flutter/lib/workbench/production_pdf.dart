import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'draft.dart';

String _value(dynamic v) =>
    v == null || v.toString().trim().isEmpty ? '待填写' : v.toString();
String _currency(num cents) => (cents / 100).toStringAsFixed(2);
String productionTolerance(Json d) {
  final minus = d['minus'] ?? d['tolerance'],
      plus = d['plus'] ?? d['tolerance'];
  if (_value(minus) == '待填写' || _value(plus) == '待填写') return '待核定';
  return minus.toString() == plus.toString() ? '±$plus' : '-$minus / +$plus';
}

Future<Uint8List> buildProductionPdf(
  WorkDraft work,
  Json sheet,
  Json? order,
  bool confirmed,
) async {
  final font = pw.Font.ttf(
    await rootBundle.load('assets/fonts/ProductionSans.ttf'),
  );
  final doc = pw.Document(
    title: order == null ? '板单（成衣规格表）' : '生产单与板单',
    author: '织序',
  );
  final ink = PdfColor.fromInt(0xff263936),
      fill = PdfColor.fromInt(0xffe8efeb),
      line = PdfColor.fromInt(0xffc3cec6);
  final theme = pw.ThemeData.withFont(
    base: font,
    bold: font,
    italic: font,
    boldItalic: font,
  );
  final sizes = (sheet['sizes'] as List).map((v) => '$v').toList(),
      dims = records(sheet['dimensions']);
  final specId = _value(sheet['id']), styleId = _value(work.params['code']);
  final title = order == null ? '板单（成衣规格表）' : '生产单与板单';
  pw.Widget tx(Object? v, {double size = 10, PdfColor? color}) => pw.Text(
    _value(v),
    style: pw.TextStyle(
      font: font,
      fontSize: size,
      color: color ?? ink,
      lineSpacing: 2,
    ),
  );
  pw.Widget heading(String v) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 10, bottom: 5),
    child: tx(v, size: 14),
  );
  pw.Widget rowText(String label, dynamic value) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 4),
    child: tx('$label　${_value(value)}'),
  );
  // Keep every table row short enough to fit on a fresh page; long notes flow as paragraphs.
  pw.Widget table(
    List<String> labels,
    List<List<String>> values, {
    Map<int, pw.TableColumnWidth>? widths,
  }) => pw.Table(
    border: pw.TableBorder.all(color: line, width: .5),
    columnWidths: {
      for (var i = 0; i < labels.length; i++) i: const pw.FlexColumnWidth(),
      ...?widths,
    },
    children: [
      for (final (i, row) in [labels, ...values].indexed)
        pw.TableRow(
          repeat: i == 0,
          decoration: i == 0 ? pw.BoxDecoration(color: fill) : null,
          children: [
            for (final v in row)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 4,
                ),
                child: v.isEmpty ? pw.SizedBox() : tx(v, size: 9),
              ),
          ],
        ),
    ],
  );
  Iterable<pw.Widget> longText(String label, dynamic value) sync* {
    yield pw.NewPage(freeSpace: 46);
    yield heading(label);
    final text = _value(value);
    for (final para in text.split('\n')) {
      final runes = para.runes.toList();
      if (runes.isEmpty) yield pw.SizedBox(height: 4);
      for (var i = 0; i < runes.length; i += 160)
        yield pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 2),
          child: tx(String.fromCharCodes(runes.skip(i).take(160))),
        );
    }
  }

  pw.Widget photo(WorkImage im, String label, {double h = 115}) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Container(
        height: h,
        width: 225,
        alignment: pw.Alignment.centerLeft,
        child: pw.Image(pw.MemoryImage(im.file.bytes), fit: pw.BoxFit.contain),
      ),
      tx(label, size: 9),
    ],
  );
  final photos = [
    if (work.source != null) photo(work.source!, '正面款图'),
    if (work.files['back']?.firstOrNull case final im?) photo(im, '背面 / 补充图'),
  ];
  final status = confirmed ? '尺寸已人工核对' : '尺寸建议 · 待人工核对';
  pw.PageTheme page() => pw.PageTheme(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(34, 28, 34, 32),
    theme: theme,
  );
  pw.Widget header(pw.Context c) => pw.Container(
    padding: const pw.EdgeInsets.only(bottom: 7),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: line)),
    ),
    child: tx('织序　/　$title　　 款号 $styleId', size: 10),
  );
  pw.Widget footer(pw.Context c) => pw.Container(
    padding: const pw.EdgeInsets.only(top: 5),
    decoration: pw.BoxDecoration(
      border: pw.Border(top: pw.BorderSide(color: line)),
    ),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        tx('$specId · $status', size: 8),
        tx('第 ${c.pageNumber} / ${c.pagesCount} 页', size: 8),
      ],
    ),
  );
  doc.addPage(
    pw.MultiPage(
      pageTheme: page(),
      header: header,
      footer: footer,
      maxPages: 300,
      build: (_) => [
        heading('板单（成衣规格表）'),
        rowText('规格单号', specId),
        rowText('规格日期', sheet['date']),
        rowText('款号 / 款名', '$styleId / ${_value(work.params['name'])}'),
        rowText(
          '客户 / 联系方式',
          '${_value(work.params['customer'])} / ${_value(work.params['contact'])}',
        ),
        rowText('核对状态', status),
        if (photos.isNotEmpty)
          pw.Row(children: [for (final p in photos) pw.Expanded(child: p)]),
        heading('量度规格'),
        rowText('尺码依据', sheet['chart']),
        tx(sheet['source'], size: 8),
        rowText('单位', '厘米（cm）　负公差 / 正公差为可接受偏差幅度'),
        for (var i = 0; i < sizes.length; i += 5)
          table(
            ['编号', '部位', ...sizes.skip(i).take(5), '公差 / cm'],
            [
              for (final (n, d) in dims.indexed)
                [
                  'P${n + 1}',
                  _value(d['label']),
                  for (final s in sizes.skip(i).take(5)) _value(d['values'][s]),
                  productionTolerance(d),
                ],
            ],
            widths: {
              0: const pw.FixedColumnWidth(32),
              1: const pw.FixedColumnWidth(95),
              sizes.skip(i).take(5).length + 2: const pw.FixedColumnWidth(67),
            },
          ),
        heading('量法与依据'),
        table(
          ['编号', '部位', '量法与基准点', '尺寸来源'],
          [
            for (final (n, d) in dims.indexed)
              [
                'P${n + 1}',
                _value(d['label']),
                _value(d['method']),
                _value(d['origin']),
              ],
          ],
          widths: {
            0: const pw.FixedColumnWidth(32),
            1: const pw.FixedColumnWidth(80),
            3: const pw.FixedColumnWidth(100),
          },
        ),
        pw.NewPage(freeSpace: 130),
        ...longText(
          '颜色与面辅料',
          [
            if (_value(work.params['colors']) != '待填写') work.params['colors'],
            if (_value(work.params['material']) != '待填写')
              work.params['material'],
          ].join('\n'),
        ),
        ...longText('关键工艺', work.params['craft']),
        if (_value(work.params['notes']) != '待填写')
          ...longText('打样与验收备注', work.params['notes']),
        for (final (i, im)
            in (work.files['_productionDetails'] ?? <WorkImage>[]).indexed) ...[
          heading('工艺细节 ${i + 1}'),
          photo(im, '细节图 ${i + 1}', h: 135),
          ...longText('部位与要求', im.description),
        ],
      ],
    ),
  );
  if (order != null) {
    final rows = records(order['rows']);
    final matrix = <String, Map<String, int>>{};
    for (final r in rows) {
      (matrix[r['color']] ??= {})[r['size']] = r['qty'];
    }
    doc.addPage(
      pw.MultiPage(
        pageTheme: page(),
        header: header,
        footer: footer,
        maxPages: 300,
        build: (_) => [
          heading('生产单（服装制作订单）'),
          rowText(
            '订单号 / 订单日期',
            '${_value(order['id'])} / ${_value(order['date'])}',
          ),
          rowText('关联规格单', specId),
          rowText(
            '客户 / 供应商',
            '${_value(work.params['customer'])} / ${_value(order['supplier'])}',
          ),
          rowText('交期', order['deadline']),
          rowText('状态', order['status'] ?? '订单草稿 / 规格已确认'),
          heading('颜色 × 尺码配货（件）'),
          for (var i = 0; i < sizes.length; i += 5)
            table(
              ['颜色', ...sizes.skip(i).take(5), '颜色合计'],
              [
                for (final e in matrix.entries)
                  [
                    e.key,
                    for (final size in sizes.skip(i).take(5))
                      '${e.value[size] ?? 0}',
                    '${e.value.values.fold(0, (a, b) => a + b)}',
                  ],
                [
                  '合计',
                  for (final size in sizes.skip(i).take(5))
                    '${matrix.values.fold<int>(0, (sum, col) => sum + (col[size] ?? 0))}',
                  '${order['quantity']}',
                ],
              ],
              widths: {0: const pw.FlexColumnWidth(2)},
            ),
          heading('单价与金额（人民币元）'),
          table(
            ['颜色', '尺码', '数量 / 件', '单价 / 元', '金额 / 元'],
            [
              for (final r in rows)
                [
                  r['color'],
                  r['size'],
                  '${r['qty']}',
                  _currency(r['unitCents']),
                  _currency(r['amountCents']),
                ],
              [
                '合计',
                '',
                '${order['quantity']}',
                '',
                _currency(order['amountCents']),
              ],
            ],
          ),
          if (_value(order['notes']) != '待填写')
            ...longText('订单备注', order['notes']),
        ],
      ),
    );
  }
  return doc.save();
}
