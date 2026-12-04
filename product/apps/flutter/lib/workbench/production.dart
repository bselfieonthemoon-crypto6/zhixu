import '../dialog_buttons.dart';
import 'dart:convert';
import '../account_controls.dart' show collectFields, InputSpec;
import 'package:material_ui/material_ui.dart';
import 'option_section.dart';
import 'package:uuid/uuid.dart';
import '../studio_api.dart';
import 'draft.dart';
import '../studio_theme.dart' show StudioStyle;
import 'production_export.dart';
import 'workbench_actions.dart';

class ProductionDocument extends StatefulWidget {
  final StudioApi api;
  final WorkDraft work;
  final VoidCallback changed;
  final Widget Function(List<Widget> editing, Widget documents)? arrange;
  const ProductionDocument(
    this.api,
    this.work,
    this.changed, {
    super.key,
    this.arrange,
  });
  @override
  State<ProductionDocument> createState() => _DocumentState();
}

class _DocumentState extends State<ProductionDocument> {
  bool busy = false;
  String error = '';
  WorkDraft get w => widget.work;
  Json get state {
    final raw = w.params['_document'];
    if (raw is Json) return raw;
    if (raw is Map) return w.params['_document'] = Json.from(raw);
    return <String, dynamic>{};
  }

  String get gradingBasis => jsonEncode([
    w.source?.id,
    for (final key in [
      'category',
      'fit',
      'sleeve',
      'length',
      'chartId',
      'referenceHeight',
      'bustEase',
      'waistEase',
      'hipEase',
      'shoulderEase',
    ])
      w.params[key],
  ]);
  void retainReviewedPoints(Json updated, Json prior) {
    final old = {
      for (final row in records(prior['dimensions'])) row['key']: row,
    };
    final sizes = updated['sizes'] as List;
    for (final row in records(updated['dimensions'])) {
      final before = old[row['key']];
      if (before == null) continue;
      for (final k in ['method', 'minus', 'plus', 'tolerance'])
        if (before.containsKey(k)) row[k] = before[k];
      for (final s in sizes)
        if ((before['values'] as Map).containsKey(s))
          row['values'][s] = before['values'][s];
    }
    for (final row in old.values.where((r) => r['custom'] == true)) {
      (updated['dimensions'] as List).add(<String, dynamic>{
        ...row,
        'values': {for (final s in sizes) s: row['values'][s] ?? ''},
      });
    }
  }

  Json get fields => {
    for (final f in records(w.tool['fields'])) f['id']: w.params[f['id']],
  };
  String get legacyFingerprint =>
      jsonEncode([fields, w.source?.id, w.files['back']?.firstOrNull?.id]);
  List<Json> get details => [
    for (final im in w.files['_productionDetails'] ?? <WorkImage>[])
      {'id': im.id, 'sha256': im.digest, 'note': im.description},
  ];
  String get fingerprint => jsonEncode([legacyFingerprint, details]);
  bool get legacy => state['sheet']?['version'] != 2;
  bool get current =>
      state['fingerprint'] == fingerprint ||
      (legacy && state['fingerprint'] == legacyFingerprint);
  bool get confirmed => current && state['confirmed'] == true;
  void changed() {
    widget.changed();
    setState(() {});
  }

  Future<void> act(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await work();
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> calculate(String action) async {
    if (w.source == null) throw const FormatException('请先添加衣服正面图片');
    final key = fingerprint, draftId = w.id;
    final data = await widget.api.post('/production/documents', {
      'action': action,
      'version': 2,
      'details': details,
      'image': w.source!.id,
      if (w.files['back']?.firstOrNull case final i?) 'back': i.id,
      'fields': fields,
      if (action != 'sheet') ...{
        'sheetId': state['sheet']['id'],
        'sheetDate': state['sheet']['date'],
        if (state['reviewToken'] != null) 'reviewToken': state['reviewToken'],
        'binding': state['binding'],
        'confirmed': confirmed,
        'dimensions': [
          for (final d in records(state['sheet']['dimensions']))
            {
              'key': d['key'],
              if (d['label'] != null) 'label': d['label'],
              if (d['method'] != null) 'method': d['method'],
              if (d['minus'] != null) 'minus': d['minus'],
              if (d['plus'] != null) 'plus': d['plus'],
              if (d['tolerance'] != null) 'tolerance': d['tolerance'],
              'values': d['values'],
            },
        ],
      },
      if (state['orderDraft'] != null) 'order': state['orderDraft'],
    });
    if (!mounted || w.id != draftId || fingerprint != key) return;
    if (action == 'sheet' &&
        state['gradingBasis'] == gradingBasis &&
        state['sheet'] is Json)
      retainReviewedPoints(data['sheet'], state['sheet']);
    w.params['_document'] = <String, dynamic>{
      'gradingBasis': gradingBasis,
      ...data,
      'fingerprint': key,
      'confirmed': action != 'sheet',
    };
    changed();
  }

  Widget edit(
    String label,
    dynamic value,
    ValueChanged<String> update, {
    bool numeric = false,
  }) => TextFormField(
    enabled: !busy,
    initialValue: value?.toString() ?? '',
    decoration: InputDecoration(labelText: label),
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true)
        : TextInputType.text,
    onChanged: update,
  );
  void revise(Json state) {
    state['confirmed'] = false;
    state.remove('order');
    state.remove('reviewToken');
    changed();
  }

  Future<void> addPoint(Json sheet) async {
    String name = '', method = '';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('新增量度部位'),
        scrollable: true,
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: StudioStyle.groupGap,
            children: [
              TextFormField(
                maxLength: 80,
                decoration: const InputDecoration(labelText: '部位名称'),
                onChanged: (s) => name = s.trim(),
              ),
              TextFormField(
                maxLength: 300,
                decoration: const InputDecoration(labelText: '量法（起点、终点、平量或全围）'),
                onChanged: (s) => method = s.trim(),
              ),
            ],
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
                onPressed: () => Navigator.pop(c, true),
                child: const Text('添加'),
              ),
            ],
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    if (name.isEmpty || method.isEmpty)
      throw const FormatException('请同时填写部位名称及量法');
    final dims = sheet['dimensions'] as List;
    if (dims.length >= 30) throw const FormatException('单据最多支持30个量度部位');
    dims.add({
      'key': 'custom-${const Uuid().v4()}',
      'label': name,
      'method': method,
      'origin': '版师自定义',
      'custom': true,
      'minus': '',
      'plus': '',
      'values': {for (final s in sheet['sizes']) s: ''},
    });
    revise(state);
  }

  static const orderFields = {
    'code': '款号',
    'customer': '客户',
    'colors': '实际颜色（多色用顿号分开）',
  };
  List<String> get missingOrderFields => orderFields.keys
      .where((k) => (w.params[k] ?? '').toString().trim().isEmpty)
      .toList();

  Future<void> completeOrderFields() async {
    final missing = missingOrderFields;
    final original = fingerprint;
    final pageId = w.id;
    final values = await collectFields(context, '补全生产单资料', [
      for (final key in missing) InputSpec(key, orderFields[key]!),
    ]);
    if (!mounted ||
        values == null ||
        w.id != pageId ||
        fingerprint != original ||
        !confirmed)
      return;
    // Changing commercial fields rebinds the sheet. Keep the reviewed measurements.
    final reviewedDimensions = jsonEncode(state['sheet']['dimensions']);
    w.params.addAll(values);
    state['confirmed'] = false;
    state.remove('order');
    changed();
    final updated = fingerprint;
    await calculate('sheet');
    if (mounted &&
        w.id == pageId &&
        fingerprint == updated &&
        current &&
        jsonEncode(state['sheet']['dimensions']) == reviewedDimensions)
      await calculate('confirm');
  }

  int bulkRevision = 0;
  Future<void> fillOrderRows(Json doc) async {
    final rows = records(doc['orderDraft']['rows']);
    bool empty(Json row, String key) =>
        (row[key] ?? '').toString().trim().isEmpty;
    final missingQty = rows.any((row) => empty(row, 'qty'));
    final missingPrice = rows.any((row) => empty(row, 'price'));
    if (!missingQty && !missingPrice) return;
    final values = await collectFields(context, '批量填写色码', [
      if (missingQty)
        InputSpec('qty', '每个色码的件数', numeric: true, optional: missingPrice),
      if (missingPrice)
        InputSpec('price', '每件单价（元）', numeric: true, optional: missingQty),
    ], note: '仅补全空白格，已填写的色码保留原值。');
    if (!mounted || values == null || !identical(doc, state) || !current)
      return;
    final qty = values['qty']?.trim() ?? '',
        price = values['price']?.trim() ?? '';
    if (qty.isEmpty && price.isEmpty) return;
    if (qty.isNotEmpty &&
        (!RegExp(r'^\d+$').hasMatch(qty) ||
            (int.tryParse(qty) ?? 1000001) > 1000000)) {
      throw const FormatException('件数需填写 0 至 1000000 的整数');
    }
    if (price.isNotEmpty &&
        (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(price) ||
            (double.tryParse(price) ?? double.infinity) > 9999999)) {
      throw const FormatException('请输入 0 至 9999999 元之间的单价，最多两位小数');
    }
    for (final row in rows) {
      if (qty.isNotEmpty && empty(row, 'qty')) row['qty'] = qty;
      if (price.isNotEmpty && empty(row, 'price')) row['price'] = price;
    }
    doc.remove('order');
    bulkRevision++;
    changed();
  }

  Future<void> fillTolerances(Json doc) async {
    final values = await collectFields(context, '统一填写空白公差', [
      InputSpec('value', '允许上下偏差（cm）', numeric: true),
    ]);
    if (!mounted || values == null || !identical(doc, state) || !current)
      return;
    final v = values['value']!.trim();
    if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(v))
      throw const FormatException('请输入非负公差');
    for (final row in records(doc['sheet']['dimensions'])) {
      for (final key in ['minus', 'plus']) {
        if ((row[key] ?? '').toString().trim().isEmpty) row[key] = v;
      }
    }
    bulkRevision++;
    revise(doc);
  }

  @override
  Widget build(BuildContext context) {
    final sheet = state['sheet'] as Json?,
        draft = state['orderDraft'] as Json?,
        order = state['order'] as Json?;
    final editing = <Widget>[];
    List<Widget> editSection(List<Widget> fields) {
      if (widget.arrange == null) return fields;
      editing.addAll(fields);
      return const [];
    }

    final documents = Column(
      spacing: StudioStyle.groupGap,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sheet == null || !current)
          FilledButton.icon(
            icon: const Icon(Icons.straighten),
            label: Text(state['sheet'] == null ? '生成板单草稿' : '更新板单草稿'),
            onPressed: busy || w.source == null
                ? null
                : () => act(() => calculate('sheet')),
          ),
        if (error.isNotEmpty)
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (sheet != null && current)
          Column(
            key: ValueKey(sheet['id']),
            spacing: StudioStyle.groupGap,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${sheet['chart']} · ${sheet['sizes'].join(' / ')}'),
              Text(
                '${sheet['source']}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                confirmed ? '已核对的板单' : '核对板单尺寸',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 18,
                  columns: [
                    const DataColumn(label: Text('部位 / cm')),
                    for (final size in sheet['sizes'])
                      DataColumn(label: Text('$size')),
                    const DataColumn(label: Text('公差 − / + cm')),
                  ],
                  rows: [
                    for (final d in records(sheet['dimensions']))
                      DataRow(
                        cells: [
                          DataCell(Text(d['label'])),
                          for (final size in sheet['sizes'])
                            DataCell(
                              Text(
                                (d['values'][size] ?? '').toString().isEmpty
                                    ? '待实测'
                                    : '${d['values'][size]}',
                              ),
                            ),
                          DataCell(
                            Text(
                              (d['minus'] ?? d['tolerance'] ?? '')
                                      .toString()
                                      .isEmpty
                                  ? '待填写'
                                  : '−${d['minus'] ?? d['tolerance']} / +${d['plus'] ?? d['tolerance']}',
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              Text('尺寸依据所选品类和尺码估算，请与样衣核对后再下单。'),
              ...editSection([
                if (!confirmed || legacy)
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => act(() => fillTolerances(state)),
                    child: const Text('统一填写空白公差'),
                  ),
                OptionSection(
                  title: '修改尺寸、量法和公差',
                  childSpacing: StudioStyle.itemGap,
                  children: [
                    for (final d in records(sheet['dimensions']))
                      OptionSection(
                        key: ValueKey((sheet['id'], d['key'], bulkRevision)),
                        title: d['label'],
                        childSpacing: StudioStyle.groupGap,
                        summary: d['method'],
                        children: [
                          edit('量法、基准点与围量口径', d['method'], (v) {
                            d['method'] = v;
                            revise(state);
                          }),
                          for (final size in sheet['sizes'])
                            edit('$size · 成衣目标 / cm', d['values'][size], (v) {
                              d['values'][size] = v;
                              revise(state);
                            }, numeric: true),
                          for (final (k, t) in [
                            ('minus', '负公差'),
                            ('plus', '正公差'),
                          ])
                            edit('$t / cm（填幅度）', d[k] ?? d['tolerance'], (v) {
                              d[k] = v;
                              revise(state);
                            }, numeric: true),
                          if (d['custom'] == true)
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () {
                                      (sheet['dimensions'] as List).remove(d);
                                      revise(state);
                                    },
                              child: const Text('移除此量度部位'),
                            ),
                        ],
                      ),

                    OutlinedButton(
                      onPressed: busy ? null : () => act(() => addPoint(sheet)),
                      child: const Text('新增量度部位'),
                    ),
                  ],
                ),
              ]),
              WorkbenchActions(
                maxColumns: 2,
                minWidth: 144,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.download_outlined),
                    label: Text(confirmed ? '下载板单 PDF' : '下载板单草稿 PDF'),
                    onPressed: busy
                        ? null
                        : () => act(
                            () => exportProduction(
                              w,
                              sheet,
                              null,
                              confirmed,
                              true,
                            ),
                          ),
                  ),
                  if (!confirmed || legacy)
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () => act(() => calculate('confirm')),
                      child: const Text('确认尺寸，填写生产单'),
                    ),
                ],
              ),
              if (confirmed && !legacy && draft != null && order == null) ...[
                Text('生产单', style: StudioStyle.sectionTitle(context)),
                if (missingOrderFields.isNotEmpty)
                  ...editSection([
                    FilledButton(
                      onPressed: busy ? null : () => act(completeOrderFields),
                      child: const Text('补全生产单资料'),
                    ),
                  ])
                else ...[
                  ...editSection([
                    OptionSection(
                      title: '订单信息与交期',
                      childSpacing: StudioStyle.itemGap,
                      children: [
                        for (final (k, name) in [
                          ('number', '订单编号'),
                          ('supplier', '供应商'),
                          ('notes', '订单备注'),
                        ])
                          edit(name, draft[k], (v) {
                            draft[k] = v;
                            state.remove('order');
                            changed();
                          }),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.event_outlined),
                          label: Text(
                            '交期　${draft['deadline']?.toString().isNotEmpty == true ? draft['deadline'] : '选择日期'}',
                          ),
                          onPressed: busy
                              ? null
                              : () async {
                                  final date = await showDatePicker(
                                    context: context,
                                    firstDate: DateTime(1900),
                                    lastDate: DateTime(2200),
                                    initialDate:
                                        DateTime.tryParse(
                                          draft['deadline'] ?? '',
                                        ) ??
                                        DateTime.now(),
                                  );
                                  if (date == null || !mounted) return;
                                  draft['deadline'] = date
                                      .toIso8601String()
                                      .substring(0, 10);
                                  state.remove('order');
                                  changed();
                                },
                        ),
                      ],
                    ),
                    if (records(draft['rows']).any(
                      (r) =>
                          (r['qty'] ?? '').toString().trim().isEmpty ||
                          (r['price'] ?? '').toString().trim().isEmpty,
                    ))
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => act(() => fillOrderRows(state)),
                        icon: const Icon(Icons.edit_note),
                        label: const Text('批量填件数与单价'),
                      ),
                    Text(
                      '色码数量与单价',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final r in records(draft['rows']))
                      Column(
                        key: ValueKey((r['key'], bulkRevision)),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "${r['color']} · ${r['size']}",
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: StudioStyle.itemGap),
                          Row(
                            children: [
                              for (final (k, label) in [
                                ('qty', '数量 / 件'),
                                ('price', '单价 / 元'),
                              ]) ...[
                                if (k == 'price')
                                  const SizedBox(width: StudioStyle.itemGap),
                                Expanded(
                                  child: edit(label, r[k], (v) {
                                    r[k] = v;
                                    changed();
                                  }, numeric: true),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                  ]),
                  FilledButton.tonal(
                    onPressed: busy || state['reviewToken'] == null
                        ? null
                        : () => act(() => calculate('order')),
                    child: const Text('生成生产单'),
                  ),
                ],
              ],
              if (confirmed && order != null) ...[
                Text(
                  '生产单 · ${order['quantity']} 件 · ¥${(order['amountCents'] / 100).toStringAsFixed(2)}',
                  style: StudioStyle.sectionTitle(context),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () {
                          state.remove('order');
                          changed();
                        },
                  child: const Text('修改订单数量与价格'),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columnSpacing: 18,
                    columns: [
                      for (final col in ['颜色', '尺码', '数量', '单价 / 元', '金额 / 元'])
                        DataColumn(label: Text(col)),
                    ],
                    rows: [
                      for (final row in records(order['rows']))
                        DataRow(
                          cells: [
                            for (final v in [
                              row['color'],
                              row['size'],
                              row['qty'],
                              (row['unitCents'] / 100).toStringAsFixed(2),
                              (row['amountCents'] / 100).toStringAsFixed(2),
                            ])
                              DataCell(Text('$v')),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
              if (order != null && confirmed)
                FilledButton.icon(
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('下载生产单 PDF（含板单）'),
                  onPressed: busy
                      ? null
                      : () => act(
                          () => exportProduction(w, sheet, order, true, true),
                        ),
                ),
              OptionSection(
                title: '其他导出格式',
                children: [
                  for (final format in [
                    'PNG',
                    'JSON',
                    if (order != null && confirmed) 'CSV',
                  ])
                    OutlinedButton.icon(
                      icon: const Icon(Icons.download_outlined, size: 16),
                      label: Text('导出 $format'),
                      onPressed: busy
                          ? null
                          : () => act(() {
                              final selected = confirmed ? order : null;
                              return ['JSON', 'CSV'].contains(format)
                                  ? exportProductionData(
                                      w,
                                      sheet,
                                      selected,
                                      confirmed,
                                      format,
                                    )
                                  : exportProduction(
                                      w,
                                      sheet,
                                      selected,
                                      confirmed,
                                      format == 'PDF',
                                    );
                            }),
                    ),
                ],
              ),
            ],
          )
        else if (sheet != null)
          Text(
            state['gradingBasis'] == gradingBasis
                ? '资料已变化，请更新尺寸建议。同一款式尺码体系下的量法、公差和已有尺码目标会保留。'
                : '原款、版型依据或尺码已变化，请更新尺寸建议并重新核对。',
          ),
      ],
    );
    return widget.arrange?.call(editing, documents) ?? documents;
  }
}
