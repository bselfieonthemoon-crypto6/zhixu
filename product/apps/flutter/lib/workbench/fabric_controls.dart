import 'package:material_ui/material_ui.dart';
import '../studio_select.dart';
import '../studio_theme.dart' show StudioStyle;
import 'draft.dart';
import 'fabric_recipe.dart';
import 'option_section.dart';
import 'workbench_actions.dart';

const swatchMixLabels = {
  '自动探索 · 单纱 / 并织 / 条纹': '自动搭配',
  '仅单纱': '单种纱',
  '仅多纱 · 并织 / 条纹': '多种纱',
};

String explorationSummary(WorkDraft work, List<Json> overrides) {
  if (overrides.isEmpty) return '自动搭配针法、配纱与粗细';
  final descriptions = [
    for (final field in overrides)
      switch (field['id']) {
        'mix' =>
          swatchMixLabels[work.params['mix']] ?? work.params['mix'].toString(),
        'explorationMode' || 'gauge' => work.params[field['id']].toString(),
        'stitches' =>
          '${work.params['stitches'].toString().split(',').where((s) => s.isNotEmpty).length} 种针法',
        _ => "${field['label']}已调整",
      },
  ];
  return descriptions.join(' · ');
}

class FabricControls extends StatelessWidget {
  final WorkDraft work;
  final bool enabled;
  final VoidCallback changed;
  const FabricControls(
    this.work,
    this.changed, {
    required this.enabled,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final method = work.fabricMethod;
    final woven = method == '梭织';
    final exploring = method == '探索';
    final recipe = method == '原探索' ? null : work.fixedFabric;
    final yarns = records(recipe?['yarns']);
    Widget select(
      String label,
      String key,
      dynamic value,
      List<dynamic> options, {
      ValueChanged<dynamic>? onSelect,
      String Function(dynamic)? labelFor,
    }) => StudioSelect<dynamic>.field(
      key: ValueKey((work.id, method, key, value)),
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final option in options)
          DropdownMenuItem(
            value: option,
            child: Text(labelFor?.call(option) ?? '$option'),
          ),
      ],
      onChanged: enabled
          ? (v) {
              if (onSelect != null) {
                onSelect(v);
              } else {
                work.fabricSettings[key] = v;
              }
              changed();
            }
          : null,
    );
    Widget stripeWidth() => select(
      '条纹宽度',
      'stripeStyle',
      work.fabricSettings['stripeStyle'] ?? '窄条',
      ['窄条', '宽条', '自定义'],
      labelFor: (v) => switch (v) {
        '窄条' => '窄条 · 每色 2 行',
        '宽条' => '宽条 · 每色 8 行',
        _ => '自定义每色行数',
      },
    );
    Widget stripeRows(Map yarn, int i) => TextFormField(
      key: ValueKey((work.id, method, 'stripeRows', yarn['id'])),
      enabled: enabled,
      initialValue: (work.fabricSettings["stripeRows:${yarn['id']}"] ?? 4)
          .toString(),
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: 'Y${i + 1} 换色前织几行（1–100）'),
      onChanged: (value) {
        work.fabricSettings["stripeRows:${yarn['id']}"] = value;
        changed();
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: StudioStyle.groupGap,
      children: [
        WorkbenchActions(
          minWidth: 92,
          maxColumns: 3,
          children: [
            for (final (key, label) in [
              ('探索', '针织探索'),
              ('针织', '针织配方'),
              ('梭织', '梭织配方'),
              if (work.params['_legacySwatch'] == true) ('原探索', '原探索设置'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: method == key,
                showCheckmark: true,
                onSelected: enabled
                    ? (_) {
                        work.params['_fabricMethod'] = key;
                        if (key == '探索')
                          work.params.putIfAbsent('_compareGoal', () => '比较织法');
                        changed();
                      }
                    : null,
              ),
          ],
        ),
        if (exploring && recipe != null) ...[
          select('这次想比较什么', 'goal', work.compareGoal, [
            '比较织法',
            if (yarns.length >= 2) '比较配纱',
            '比较松紧',
          ], onSelect: (v) => work.params['_compareGoal'] = v),
          Text(switch (work.compareGoal) {
            '比较配纱' => '先看 Y1 单织和 Y2 单织，第 3 张对照两种纱并织。',
            '比较松紧' => '从适中开始，依次对照紧密、疏松的布面。',
            _ => '从平针开始，依次对照罗纹、桂花针等织法。',
          }, style: Theme.of(context).textTheme.bodySmall),
          if (yarns.isNotEmpty)
            OptionSection(
              title: '配纱设置',
              summary: recipe['pattern'] == '分色条纹'
                  ? '分色条纹'
                  : yarns.map((y) => y['ends']).toSet().length == 1
                  ? '每种纱 ${yarns.first['ends']} 根'
                  : '已分别设置根数',
              childSpacing: StudioStyle.groupGap,
              children: [
                if (yarns.length >= 2 && work.compareGoal != '比较配纱')
                  select('用纱方式', 'pattern', recipe['pattern'], [
                    '一起织',
                    '分色条纹',
                  ], labelFor: (v) => v == '分色条纹' ? '做条纹' : '一起织'),
                if (recipe['pattern'] == '分色条纹') stripeWidth(),
                for (final (i, yarn) in yarns.indexed) ...[
                  select(
                    'Y${i + 1} · 每种纱并用几根',
                    "ends:${yarn['id']}",
                    yarn['ends'],
                    [1, 2, 3],
                  ),
                  if (recipe['pattern'] == '分色条纹' &&
                      work.fabricSettings['stripeStyle'] == '自定义')
                    stripeRows(yarn, i),
                ],
              ],
            ),
        ],
        if (!exploring && recipe != null) ...[
          select(
            '组织',
            'structure',
            recipe['structure'],
            fabricStructures[method]!,
          ),
          select('配色方式', 'pattern', recipe['pattern'], fabricPatterns[method]!),
          if (recipe['pattern'] == '分色条纹') stripeWidth(),
          if (woven && recipe['pattern'] != '交织')
            Text(
              recipe['pattern'] == '色织格纹'
                  ? '经向和纬向各需要两种颜色，可将两种来纱都设为经纬共用。'
                  : '条纹方向至少分配两种颜色。',
            ),
          if (!woven && recipe['pattern'] != '一起织')
            Text(
              recipe['pattern'] == '局部点缀'
                  ? '分别指定主纱与点缀纱，小面积加入点缀色。'
                  : '至少添加两种来纱，按上传顺序循环换色。',
            ),
          for (final (i, yarn) in yarns.indexed)
            OptionSection(
              key: ValueKey((work.id, method, yarn['id'])),
              title: 'Y${i + 1} · ${work.files['yarns']![i].file.name}',
              summary:
                  "${yarn['role']} · ${yarn['thickness']} · ${yarn['ends']} 根",
              childSpacing: StudioStyle.groupGap,
              children: [
                select(
                  '纱线用途',
                  "role:${yarn['id']}",
                  yarn['role'],
                  woven ? ['经纬共用', '经纱', '纬纱'] : ['主纱', '伴纱', '点缀纱'],
                ),
                select('纱线粗细', "thickness:${yarn['id']}", yarn['thickness'], [
                  '按来纱',
                  '细线',
                  '中等',
                  '粗线',
                ]),
                if (recipe['pattern'] == '分色条纹' &&
                    work.fabricSettings['stripeStyle'] == '自定义')
                  stripeRows(yarn, i),
                select('每种纱并用几根', "ends:${yarn['id']}", yarn['ends'], [
                  1,
                  2,
                  3,
                ]),
              ],
            ),
          OptionSection(
            title: woven ? '目标经纬密度' : '目标针织密度',
            summary: woven ? '选填 · 根/cm' : '选填 · 每 10 cm 的针数与行数',
            childSpacing: StudioStyle.groupGap,
            children: [
              for (final (key, label)
                  in woven
                      ? [
                          ('warpDensity', '经密（根/cm）'),
                          ('weftDensity', '纬密（根/cm）'),
                        ]
                      : [
                          ('stitchesPer10Cm', '横密（针/10 cm）'),
                          ('rowsPer10Cm', '纵密（行/10 cm）'),
                        ])
                TextFormField(
                  key: ValueKey((work.id, key)),
                  enabled: enabled,
                  initialValue: work.fabricSettings[key]?.toString(),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(labelText: label),
                  onChanged: (value) {
                    work.fabricSettings[key] = value;
                    changed();
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}
