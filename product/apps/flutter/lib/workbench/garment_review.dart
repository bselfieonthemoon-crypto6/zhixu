import 'dart:convert';
import 'draft.dart';

List<Json> garmentReviewChecks(Json job, Json item) {
  final spec = job['spec'];
  if (spec is! Map) return [];
  final p = spec['parameters'] as Map? ?? {};
  final inputs = records(spec['inputs']);
  Json check(String id, String label, String expected) => {
    'id': id,
    'label': label,
    'expected': expected,
  };
  switch (spec['toolId']) {
    case 'region':
      return [
        for (final (n, r) in records(spec['regions']).indexed)
          check(
            'region-${r['id'] ?? n}',
            '区域 ${n + 1} · 当次批注',
            r['note'] ?? '',
          ),
        check('outside', '框外保留', '核对原图人物、文字、相邻衣片与背景。'),
      ];
    case 'local-redesign':
      final regions = records(jsonDecode(p['regionNotes'] as String? ?? '[]'));
      final parts = records(jsonDecode(p['partBriefs'] as String? ?? '[]'));
      return [
        for (final (n, r) in regions.indexed)
          check('local-box-$n', '选区 ${n + 1}', r['note'] ?? ''),
        for (final (n, ref) in parts.indexed)
          check(
            'local-reference-$n',
            '部位参考 ${n + 1}',
            ref['description'] ?? '',
          ),
        if ((p['creativePrompt'] ?? '') != '')
          check('local-brief', '本轮要求', p['creativePrompt']),
        if ((p['preserve'] ?? '') != '')
          check('local-preserve', '要求保留', p['preserve']),
        check(
          'local-scope',
          '修改边界',
          inputs.any((i) => i['role'] == 'mask')
              ? '对照蒙版白区的改动与黑区的原款。'
              : '对照提交的部位与选区，核对相邻衣片、接缝和纹理。',
        ),
      ];
    case 'elements':
      return [
        check(
          'requested',
          '新增元素与工艺',
          [
            p['inputText'],
            p['elementCategory'],
            p['elementDetail'],
          ].whereType<String>().where((v) => v.isNotEmpty).toSet().join(' · '),
        ),
        if ((p['elementPlacement'] ?? '') != '' ||
            p['elementPlacementPoint'] != null)
          check(
            'placement',
            '落点、方向与固定方式',
            (p['elementPlacement'] ?? '按本轮原图标记').toString(),
          ),
        check('base', '原款保留', '检查衣身、门襟、领口和袖笼，及上一版已经确定的细节。'),
      ];
    case 'recolor':
      final replacements = p['replacements'];
      List<Json> rules = [];
      if (replacements is String) {
        try {
          rules = records(jsonDecode(replacements));
        } on FormatException {
          /* Some older snapshots omit the manual recipe. */
        }
      }
      return [
        check('scope', '换色范围', p['targetScope'] ?? '主体服装'),
        if (spec['mode'] == 'manual')
          for (final (n, r) in rules.indexed)
            check(
              'color-$n',
              r['label'] ?? '替换规则 ${n + 1}',
              '${r['sourceColor']} → ${r['targetColor']}',
            ),
        if (p['useToneOverride'] == true)
          check('tones', '指定深浅色', '${p['deepTone']} / ${p['lightTone']}'),
        check(
          'texture',
          '面料及非目标部位',
          '${p['colorStrategy'] ?? '保留花纹'}；核对纱线纹理、边缘、人物肤色和背景。',
        ),
      ];
    case 'revision':
      return [
        if (item['metadata']?['label'] case final String idea)
          check('proposal', '本版设计方向', idea),
        if ((p['creativePrompt'] ?? '') != '')
          check('brief', '本轮改款要求', p['creativePrompt']),
        if (inputs.any((i) => i['role'] == 'styleImage'))
          check('style', '参考版型', '对照款式参考的肩线、衣长和衣片比例。'),
        if (inputs.any((i) => i['role'] == 'materialImage'))
          check('cloth', '参考面料', '对照材质参考的纹理、光泽与垂感。'),
        check('joins', '结构衔接', '对照原款检查衣片连接、开合位置与活动量。'),
      ];
    case 'knit':
      final mode = spec['mode'];
      final style = inputs.any((i) => i['role'] == 'styleImage'),
          material = inputs.any((i) => i['role'] == 'materialImage');
      return [
        if (item['metadata']?['label'] case final String idea)
          check('idea', '本版设计方向', idea),
        if (mode == 'color') check('knit-color', '换色范围', '保留原款轮廓、针路、罗纹与光影层次。'),
        if (mode == 'elements')
          check('knit-detail', '元素与底组织', '新增工艺的落位和连接可辨，原衣版型保持。'),
        if (mode == 'silhouette') ...[
          check(
            'silhouette',
            '版型结构',
            style ? '按款式参考核对肩线、领型、袖型、长短和门襟。' : '核对本版生成的轮廓、袖型和长度。',
          ),
          check(
            'material',
            '面料来源',
            material ? '对照当次材质图的组织、毛羽和肌理，按原款核对颜色。' : '对照原款的织纹和颜色。',
          ),
        ],
        if (mode == 'creative')
          check('creative', '创意要求', p['creativePrompt'] ?? ''),
        check('knit-joins', '针织结构连续性', '放大检查门襟、袖口、领口的针路、收边与接缝。机号和成分需用实样核实。'),
      ];
    default:
      return [];
  }
}
