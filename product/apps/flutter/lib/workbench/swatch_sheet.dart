import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'option_section.dart';
import '../studio_theme.dart' show StudioListRow, StudioStyle;
import 'draft.dart';
import 'fabric_recipe.dart';
import 'yarn_ticket.dart';

const _labels = {
  'plain': '平针',
  'rib1': '1×1 罗纹',
  'rib2': '2×2 罗纹',
  'seed': '桂花针',
  'cable': '绞花',
  'coarse': '粗针视觉',
  'fine': '细针视觉',
  'compact': '紧密',
  'regular': '适中',
  'relaxed': '疏松',
  'single': '单种纱单根',
  'held': '同时并织',
  'stripe': '交替换纱',
};
const _samples = {
  'machineG': '横机机号（G，实际设备）',
  'needleMm': '手织棒针直径（mm）',
  'beforeWidth': '洗前宽度（cm）',
  'beforeLength': '洗前长度（cm）',
  'beforeStitches': '洗前横密（针/10 cm）',
  'beforeRows': '洗前纵密（行/10 cm）',
  'afterWidth': '洗后平干宽度（cm）',
  'afterLength': '洗后平干长度（cm）',
  'afterStitches': '洗后平干横密（针/10 cm）',
  'afterRows': '洗后平干纵密（行/10 cm）',
};
const _wovenDensities = {
  'warpDensity': '实测经密（根/cm）',
  'weftDensity': '实测纬密（根/cm）',
};
const _legacy = {
  'width': '实测宽度（cm）',
  'length': '实测长度（cm）',
  'stitchDensity': '旧记录 · 针密（原基准）',
  'rowDensity': '旧记录 · 行密（原基准）',
};

List<String> swatchPlanLines(Json item, Json job) {
  final meta = item['metadata'] as Map?, plan = meta?['plan'] as Map?;

  final inputs = records(
    job['spec']?['inputs'],
  ).where((i) => i['role'] == 'yarns').toList();
  final specs = job['spec']?['parameters']?['yarnSpecs'];
  Map provided = {};
  if (specs is String && specs.isNotEmpty) {
    try {
      final parsed = jsonDecode(specs);
      if (parsed is Map) provided = parsed;
    } on FormatException {
      /* Legacy entry without a structured specification. */
    }
  } else if (specs is Map) {
    provided = specs;
  }
  final files = job['files'] as Map? ?? {},
      observations = records(meta?['materials']);
  final params = job['spec']?['parameters'];
  final fixed = plan?['fabricRecipe'] is Map
      ? plan!['fabricRecipe'] as Map
      : readFabricRecipe(params?['fabricRecipe']);
  if (fixed != null)
    return [
      "${fixed['method']} · ${fixed['structure']} · ${fixed['pattern']}",
      if (plan?['density'] != null) "布面松紧效果　${plan!['density']}",
      if (params?['sampleSize'] != null) "目标展示尺寸　${params['sampleSize']}",
      if (fixed['stitchesPer10Cm'] != null)
        "目标横密　${fixed['stitchesPer10Cm']} 针/10 cm",
      if (fixed['rowsPer10Cm'] != null) "目标纵密　${fixed['rowsPer10Cm']} 行/10 cm",
      if (fixed['warpDensity'] != null) "目标经密　${fixed['warpDensity']} 根/cm",
      if (fixed['weftDensity'] != null) "目标纬密　${fixed['weftDensity']} 根/cm",
      for (final y in records(fixed['yarns'])) ...[
        "Y${inputs.indexWhere((i) => i['inputId'] == y['id']) + 1} · ${y['role']} · ${y['ends']} 根 · ${y['thickness']}",
        if (files[y['id']] case final WorkImage image)
          '来纱图片　${image.file.name}',
        if (fixed['pattern'] == '分色条纹') "本色织 ${y['stripeRows'] ?? 4} 行后换色",
        if (provided[y['id']] case final String spec when spec.isNotEmpty)
          '来纱规格　$spec',
        if (provided[y['id']] case {
          'spec': final String spec,
        } when spec.isNotEmpty)
          '来纱规格　$spec',
      ],
    ];
  if (plan == null) return ['历史结果未记录配方'];
  String label(String prop) =>
      _labels[plan[prop]] ?? plan[prop]?.toString() ?? '未记录';
  final recipe = records(plan['recipe']);
  final codes = <String>[];
  final lines = <String>[
    if (plan['title'] is String) plan['title'],
    if (plan['rationale'] is String && plan['rationale'] != '')
      plan['rationale'],
    '组织　${label('stitch')}　·　${label('gauge')}　·　视觉疏密　${label('density')}',
    '配纱　${label('mode')}',
  ];
  for (final yarn in recipe) {
    final id = yarn['id'], index = inputs.indexWhere((i) => i['inputId'] == id);
    final code = index < 0 ? id.toString() : 'Y${index + 1}';
    codes.add(code);
    final name = (files[id] as WorkImage?)?.file.name;
    final entry = provided[id], userSpec = entry is Map ? entry['spec'] : entry;
    final appearance = observations
        .where((m) => m['id'] == id)
        .firstOrNull?['appearance'];
    lines.add('$code${name == null ? '' : ' · $name'}　${yarn['count']} 根');
    if (userSpec is String && userSpec.trim().isNotEmpty)
      lines.add('来纱规格　$userSpec');
    if (appearance is String && appearance.trim().isNotEmpty)
      lines.add('照片外观　$appearance');
  }
  if (plan['mode'] == 'stripe' &&
      plan['stripeRows'] != null &&
      codes.length == 2) {
    final n = plan['stripeRows'];
    lines.add('换纱循环　${codes.first} $n 行 → ${codes.last} $n 行，循环织');
  }
  if (plan['sampleSize'] != null)
    lines.add('目标展示尺寸　${plan['sampleSize']} × ${plan['sampleSize']} cm');
  return lines;
}

double? _positive(dynamic value) {
  final n = double.tryParse('${value ?? ''}'.trim());
  return n != null && n.isFinite && n > 0 ? n : null;
}

List<String> swatchMeasurementLines(Map data) => [
  for (final e in {
    ..._legacy,
    ..._samples,
    ..._wovenDensities,
    'finish': '洗整条件',
    'note': '打样备注',
  }.entries)
    if ('${data[e.key] ?? ''}'.trim().isNotEmpty) '${e.value}　${data[e.key]}',
  for (final (axis, label) in [('Width', '宽向'), ('Length', '长向')])
    if (_positive(data['before$axis']) case final double before)
      if (_positive(data['after$axis']) case final double after)
        '$label洗后尺寸变化　${((after - before) / before * 100).toStringAsFixed(1)}%（负值为缩小）',
];

class SwatchMeasurements extends StatelessWidget {
  final Map data;
  final void Function(String, String) change;
  final bool woven;
  const SwatchMeasurements(
    this.data,
    this.change, {
    this.woven = false,
    super.key,
  });
  bool numeric(String key) =>
      _samples.containsKey(key) || _wovenDensities.containsKey(key);
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('实样测量', style: Theme.of(context).textTheme.titleMedium),
      Text(
        woven
            ? '在布片中央分别数每厘米内的经纱和纬纱，洗前、洗后测同一位置。'
            : '在织片中央量取 10 cm 的横向针数和纵向行数。洗后按实际洗整方法平干，再测同一位置。',
      ),
      for (final e in {
        ..._legacy,
        for (final e in _samples.entries)
          if (!woven ||
              [
                'beforeWidth',
                'afterWidth',
                'beforeLength',
                'afterLength',
              ].contains(e.key))
            e.key: e.value,
        if (woven) ..._wovenDensities,
        'finish': '洗整条件',
        'note': '打样备注',
      }.entries)
        if (!_legacy.containsKey(e.key) || (data[e.key] ?? '') != '')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextFormField(
              key: ValueKey(e.key),
              initialValue: data[e.key]?.toString(),
              maxLength: 150,
              keyboardType: numeric(e.key)
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.text,
              decoration: InputDecoration(
                labelText: e.value,
                counterText: '',
                hintText: e.key == 'finish' ? '例如洗涤温度、平干或整烫' : null,
              ),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              validator: (s) =>
                  numeric(e.key) &&
                      s != null &&
                      s.isNotEmpty &&
                      _positive(s) == null
                  ? '请输入大于零的数值'
                  : null,
              onChanged: (s) {
                if (!numeric(e.key) || s.trim().isEmpty || _positive(s) != null)
                  change(e.key, s);
                else
                  change(e.key, '');
              },
            ),
          ),
      for (final line in swatchMeasurementLines(
        data,
      ).where((s) => s.contains('洗后尺寸变化　')))
        StudioListRow(child: ListTile(dense: true, title: Text(line))),
    ],
  );
}

class SwatchYarnTicket extends StatelessWidget {
  final WorkDraft work;
  final WorkImage yarn;
  final bool locked;
  final VoidCallback changed;
  const SwatchYarnTicket(
    this.work,
    this.yarn,
    this.locked,
    this.changed, {
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final all = work.params['_yarnTickets'] as Map? ?? {};
    final ticket = all[yarn.id] as Map? ?? {};
    return OptionSection(
      title: '来纱标签',
      childSpacing: StudioStyle.groupGap,
      children: [
        for (final e in swatchYarnFields.entries)
          TextFormField(
            key: ValueKey('${yarn.id}/${e.key}'),
            initialValue: ticket[e.key],
            readOnly: locked,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: e.value.$1,
              hintText: e.value.$2,
              counterText: '',
            ),
            onChanged: (v) {
              final tickets =
                  work.params.putIfAbsent(
                        '_yarnTickets',
                        () => <String, dynamic>{},
                      )
                      as Map;
              final latest =
                  tickets.putIfAbsent(yarn.id, () => <String, dynamic>{})
                      as Map;
              if (v.trim().isEmpty) {
                latest.remove(e.key);
              } else {
                latest[e.key] = v;
              }
              changed();
            },
          ),
      ],
    );
  }
}
