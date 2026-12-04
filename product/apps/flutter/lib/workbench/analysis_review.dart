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

const _productionTextFields = {
  'name': 'name',
  'color': 'colors',
  'material': 'material',
  'craft': 'craft',
};

String? _productionField(String fact) =>
    _productionTextFields[fact] ??
    (productionEnums.containsKey(fact) ? fact : null);

String? _productionValue(String fact, Object? value) =>
    productionEnums[fact]?[value] ??
    (_productionTextFields.containsKey(fact) && value is String
        ? value.trim()
        : null);

void markProductionManualFields(WorkDraft work, Iterable<String> fields) {
  final previous = work.params['_productionManualFields'];
  work.params['_productionManualFields'] = {
    if (previous is List) ...previous.whereType<String>(),
    ...fields,
  }.toList();
}

bool _productionDefaultOrBlank(WorkDraft work, String field, Json baseline) {
  final current = work.params[field]?.toString().trim() ?? '';
  final manual = work.params['_productionManualFields'];
  if ((manual is List && manual.contains(field)) ||
      (baseline.containsKey(field) &&
          current != (baseline[field]?.toString().trim() ?? ''))) {
    return false;
  }
  if (current.isEmpty) return true;
  final defaultValue = work.fields
      .where((entry) => entry['id'] == field)
      .firstOrNull?['defaultValue'];
  return defaultValue is num
      ? num.tryParse(current) == defaultValue
      : current == defaultValue?.toString();
}

void applyProductionFacts(
  WorkDraft work,
  Json facts,
  Json baseline,
  Json easePresets, {
  Set<String> acceptedFields = const {},
}) {
  for (final entry in facts.entries) {
    final field = _productionField(entry.key);
    final value = _productionValue(entry.key, entry.value);
    if (field == null ||
        value == null ||
        value.isEmpty ||
        value == work.params[field] ||
        !(acceptedFields.contains(field) ||
            _productionDefaultOrBlank(work, field, baseline))) {
      continue;
    }
    work.params[field] = value;
    final profile = easePresets[value];
    if (field == 'fit' && profile is Map) {
      for (final part in ['bust', 'waist', 'hip', 'shoulder']) {
        final key = '${part}Ease';
        final amount = num.tryParse(profile[part].toString());
        if (amount != null && _productionDefaultOrBlank(work, key, baseline)) {
          work.params[key] = amount;
        }
      }
    }
  }
  work.params['_productionAnalysis'] = Map<String, dynamic>.of(facts);
  work.params['_productionAnalysisSource'] = work.source?.id;
}

class AnalysisReview extends StatefulWidget {
  final String tool;
  final Json data;
  final WorkDraft? productionWork;
  final Json productionBaseline;
  final Set<String>? productionFields;
  const AnalysisReview(
    this.tool,
    this.data, {
    super.key,
    this.productionWork,
    this.productionBaseline = const {},
    this.productionFields,
  });

  @override
  State<AnalysisReview> createState() => _AnalysisReviewState();
}

class _AnalysisReviewState extends State<AnalysisReview> {
  Widget productionField(String fact, Object? value, Widget input) {
    final work = widget.productionWork;
    final selected = widget.productionFields;
    final field = _productionField(fact);
    final suggestion = _productionValue(fact, value);
    Widget? replacement;
    if (work != null &&
        selected != null &&
        field != null &&
        suggestion != null &&
        suggestion.isNotEmpty &&
        suggestion != work.params[field] &&
        !_productionDefaultOrBlank(work, field, widget.productionBaseline)) {
      final current = work.params[field]?.toString().trim() ?? '';
      replacement = CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text('用识别结果替换${_names[fact] ?? fact}'),
        subtitle: Text('当前资料 · ${current.isEmpty ? '未填写' : current}'),
        value: selected.contains(field),
        onChanged: (accepted) => setState(() {
          if (accepted == true) {
            selected.add(field);
          } else {
            selected.remove(field);
          }
        }),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [input, if (replacement != null) replacement],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tool = widget.tool;
    final data = widget.data;
    final sketch = tool == 'sketch';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final e in data.entries)
          if (tool == 'production' && productionEnums.containsKey(e.key))
            productionField(
              e.key,
              e.value,
              StudioSelect<String>.field(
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
                  if (v != null) setState(() => data[e.key] = v);
                },
              ),
            )
          else if (tool == 'production' && e.value is String)
            productionField(
              e.key,
              e.value,
              TextFormField(
                initialValue: e.value,
                maxLength: 1000,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(
                  labelText: _names[e.key] ?? e.key,
                  counterText: '',
                ),
                onChanged: (v) => setState(() => data[e.key] = v.trim()),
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
