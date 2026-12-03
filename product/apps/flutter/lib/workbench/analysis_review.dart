import '../studio_select.dart';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../studio_theme.dart' show StudioListRow;
import 'draft.dart';

const _names = {
  'sketch': '手绘稿结构',
  'reference': '参考图属性',
  'category': '服装品类',
  'view': '视图',
  'neckline': '领型',
  'sleeves': '袖型',
  'frontOpening': '门襟',
  'hem': '下摆',
  'length': '衣长',
  'garment': '参考主体',
  'material': '材质',
  'pattern': '花纹',
  'patternDirection': '花纹方向',
  'patternSpacing': '花纹间距',
  'primaryColor': '主色',
  'secondaryColor': '辅色',
  'name': '款名',
  'color': '颜色',
  'craft': '工艺',
  'fit': '版型',
  'sleeve': '袖长',
  'description': '描述',
  'uncertainties': '待人工核对',
  'suggestions': '设计建议',
  'box_2d': '主体范围',
};

const productionEnums = {
  'category': {
    'top': '上装',
    'outer': '外套',
    'dress': '连衣裙',
    'skirt': '半裙',
    'trousers': '裤装',
  },
  'fit': {'slim': '合体', 'regular': '常规', 'loose': '宽松'},
  'sleeve': {'none': '无袖', 'short': '短袖', 'long': '长袖'},
  'length': {'short': '短款', 'regular': '常规长度', 'long': '长款'},
};

void applyProductionFacts(
  WorkDraft work,
  Json facts,
  Json baseline,
  Json easePresets,
) {
  bool untouched(String key) =>
      baseline.containsKey(key) &&
      work.params[key]?.toString() == baseline[key]?.toString();
  for (final entry in const {
    'name': 'name',
    'colors': 'color',
    'material': 'material',
    'craft': 'craft',
  }.entries) {
    if ((work.params[entry.key] ?? '').toString().isEmpty &&
        (baseline.isEmpty || untouched(entry.key)) &&
        facts[entry.value] is String) {
      work.params[entry.key] = facts[entry.value];
    }
  }
  for (final entry in productionEnums.entries) {
    final translated = entry.value[facts[entry.key]];
    if (translated == null || !untouched(entry.key)) continue;
    work.params[entry.key] = translated;
    if (entry.key == 'fit' &&
        [
          'bust',
          'waist',
          'hip',
          'shoulder',
        ].every((k) => untouched('${k}Ease'))) {
      for (final part in ['bust', 'waist', 'hip', 'shoulder']) {
        work.params['${part}Ease'] = num.parse(
          easePresets[translated][part].toString(),
        );
      }
    }
  }
  work.params['_productionAnalysis'] = Map<String, dynamic>.of(facts);
  work.params['_productionAnalysisSource'] = work.source?.id;
}

class AnalysisReview extends StatelessWidget {
  final String tool;
  final Json data;
  const AnalysisReview(this.tool, this.data, {super.key});
  @override
  Widget build(BuildContext context) {
    final sketch = tool == 'sketch';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final e in data.entries)
          if (tool == 'production' && productionEnums.containsKey(e.key))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: StudioSelect<String>.field(
                decoration: InputDecoration(labelText: _names[e.key] ?? e.key),
                initialValue: productionEnums[e.key]!.containsKey(e.value)
                    ? e.value
                    : null,
                items: [
                  for (final option in productionEnums[e.key]!.entries)
                    DropdownMenuItem(
                      value: option.key,
                      child: Text(option.value),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) data[e.key] = v;
                },
              ),
            )
          else if (tool == 'production' && e.value is String)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextFormField(
                initialValue: e.value,
                maxLength: 1000,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(
                  labelText: _names[e.key] ?? e.key,
                  counterText: '',
                ),
                onChanged: (v) => data[e.key] = v.trim(),
              ),
            )
          else if (sketch && e.value is Map) ...[
            Text(
              _names[e.key] ?? e.key,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final f in (e.value as Json).entries)
              if (f.value is String)
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: TextFormField(
                    initialValue: f.value,
                    maxLength: 1000,
                    minLines: 1,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: _names[f.key] ?? f.key,
                      counterText: '',
                    ),
                    onChanged: (v) => e.value[f.key] = v.trim(),
                  ),
                )
              else if (f.value is List)
                StudioListRow(
                  child: ListTile(
                    dense: true,
                    title: Text(
                      '${_names[f.key] ?? f.key}　${(f.value as List).join(' / ')}',
                    ),
                  ),
                ),
            const SizedBox(height: 12),
          ] else
            StudioListRow(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                title: Text(_names[e.key] ?? e.key),
                subtitle: SelectableText(
                  e.value is String
                      ? e.value
                      : e.value is List
                      ? (e.value as List)
                            .map((v) => v is String ? v : jsonEncode(v))
                            .join('\n')
                      : jsonEncode(e.value),
                ),
              ),
            ),
      ],
    );
  }
}
