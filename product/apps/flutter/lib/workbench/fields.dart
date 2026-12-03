import '../dialog_buttons.dart';
import '../studio_select.dart';
import 'workbench_actions.dart';
import '../studio_theme.dart' show StudioStyle, StudioListRow;
import 'package:material_ui/material_ui.dart';
import 'draft.dart';

Color swatchColor(String hex) =>
    Color(int.tryParse(hex.replaceFirst('#', 'ff'), radix: 16) ?? 0xff666666);

class WorkField extends StatelessWidget {
  final Json spec;
  final dynamic value;
  final ValueChanged<dynamic> change;
  final FocusNode? focusNode;
  final bool expandMultiline;
  const WorkField(
    this.spec,
    this.value,
    this.change, {
    super.key,
    this.focusNode,
    this.expandMultiline = false,
  });
  @override
  Widget build(BuildContext context) {
    final label = spec['label'] as String;
    final textTheme = Theme.of(context).textTheme;
    final labelStyle = textTheme.labelLarge?.copyWith(color: StudioStyle.ink);
    final options = List<String>.from(spec['options'] ?? []);
    final type = spec['type'];
    if (type == 'toggle')
      return SwitchListTile.adaptive(
        focusNode: focusNode,
        contentPadding: EdgeInsets.zero,
        title: Text(label, style: labelStyle),
        value: value == true,
        onChanged: change,
      );
    if (type == 'select' &&
        (options.length <= 3 || spec['inlineChoices'] == true)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: labelStyle),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              const minWidth = 96.0;
              final scaledWidth =
                  minWidth * MediaQuery.textScalerOf(context).scale(14) / 14;
              final fourFit =
                  constraints.maxWidth >=
                  scaledWidth * 4 + StudioStyle.itemGap * 3;
              return WorkbenchActions(
                minWidth: minWidth,
                maxColumns: options.length == 4 && !fourFit ? 2 : 4,
                children: [
                  for (final option in options)
                    ChoiceChip(
                      focusNode: option == options.first ? focusNode : null,
                      label: Text(spec['optionLabels']?[option] ?? option),
                      selected: value == option,
                      showCheckmark: spec['inlineChoices'] == true
                          ? true
                          : null,
                      onSelected: (_) => change(option),
                    ),
                ],
              );
            },
          ),
        ],
      );
    }
    if (type == 'select')
      return StudioSelect<String>.field(
        focusNode: focusNode,
        initialValue: options.contains(value)
            ? value
            : (options.length > 8 ? options.firstOrNull : null),
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final o in options)
            DropdownMenuItem(
              value: o,
              child: Text(o, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) {
          if (v != null) change(v);
        },
      );
    if (type == 'multiselect') {
      final selected = value
          .toString()
          .split(',')
          .where((o) => o.isNotEmpty)
          .toSet();
      final minSelections = spec['minSelections'] as int?;
      final maxSelections = spec['maxSelections'] as int?;
      bool canAdd(Set<String> values, String option) =>
          maxSelections == null ||
          values.length < maxSelections ||
          values.contains(option);
      bool canConfirm(Set<String> values) =>
          (minSelections == null || values.length >= minSelections) &&
          (maxSelections == null || values.length <= maxSelections);
      if (spec['searchable'] == true && options.length > 8) {
        return StudioListRow(
          child: ListTile(
            focusNode: focusNode,
            title: Text(label, style: labelStyle),
            trailing: const Icon(Icons.chevron_right),
            subtitle: Text(
              selected.isEmpty ? '选择项目' : selected.join('、'),
              style: textTheme.bodyMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () async {
              final picked = Set<String>.of(selected);
              var query = '';
              final answer = await showDialog<String>(
                context: context,
                builder: (c) => StatefulBuilder(
                  builder: (_, setDialog) {
                    final visible = options
                        .where((o) => o.contains(query))
                        .toList();
                    return AlertDialog(
                      title: Text(label),
                      content: SizedBox(
                        width: 420,
                        height: MediaQuery.sizeOf(c).height * .42,
                        child: Column(
                          spacing: StudioStyle.itemGap,
                          children: [
                            TextField(
                              decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.search),
                                hintText: '搜索选项',
                              ),
                              onChanged: (v) =>
                                  setDialog(() => query = v.trim()),
                            ),
                            if (maxSelections != null)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '已选 ${picked.length} / $maxSelections 项',
                                ),
                              ),
                            Expanded(
                              child: visible.isEmpty
                                  ? const Center(child: Text('没有匹配的选项'))
                                  : ListView.builder(
                                      itemCount: visible.length,
                                      itemBuilder: (_, i) {
                                        final option = visible[i];
                                        return StudioListRow(
                                          child: CheckboxListTile(
                                            value: picked.contains(option),
                                            title: Text(option),
                                            onChanged: !canAdd(picked, option)
                                                ? null
                                                : (v) => setDialog(() {
                                                    if (v == true) {
                                                      picked.add(option);
                                                    } else {
                                                      picked.remove(option);
                                                    }
                                                  }),
                                          ),
                                        );
                                      },
                                    ),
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
                              onPressed: canConfirm(picked)
                                  ? () => Navigator.pop(c, picked.join(','))
                                  : null,
                              child: Text('确定（${picked.length}）'),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              );
              if (context.mounted && answer != null) change(answer);
            },
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: labelStyle),
          const SizedBox(height: 8),
          WorkbenchActions(
            minWidth: 92,
            children: [
              for (final o in options)
                FilterChip(
                  focusNode: o == options.first ? focusNode : null,
                  label: Text(o),
                  selected: selected.contains(o),
                  onSelected: !canAdd(selected, o)
                      ? null
                      : (v) {
                          if (!v &&
                              minSelections != null &&
                              selected.length <= minSelections)
                            return;
                          if (v) {
                            selected.add(o);
                          } else {
                            selected.remove(o);
                          }
                          change(selected.join(','));
                        },
                ),
            ],
          ),
        ],
      );
    }
    if (type == 'range') {
      final min = (spec['min'] as num?)?.toDouble() ?? 0,
          max = (spec['max'] as num?)?.toDouble() ?? 100;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label · $value', style: labelStyle),
          Slider.adaptive(
            focusNode: focusNode,
            min: min,
            max: max,
            divisions: (max - min).round().clamp(1, 150),
            value: (double.tryParse('$value') ?? min).clamp(min, max),
            onChanged: change,
          ),
        ],
      );
    }
    return TextFormField(
      focusNode: focusNode,
      initialValue: '${value ?? ''}',
      keyboardType: type == 'number'
          ? const TextInputType.numberWithOptions(decimal: true)
          : type == 'textarea' && expandMultiline
          ? TextInputType.multiline
          : TextInputType.text,
      maxLength: spec['maxLength'] as int?,
      minLines: type == 'textarea' ? 2 : 1,
      maxLines: type != 'textarea'
          ? 1
          : expandMultiline
          ? null
          : 4,
      decoration: InputDecoration(labelText: label, hintText: spec['hint']),
      onChanged: change,
    );
  }
}
