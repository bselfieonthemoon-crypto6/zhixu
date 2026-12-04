import '../dialog_buttons.dart';
import 'package:material_ui/material_ui.dart';

import '../studio_api.dart';
import '../studio_select.dart';
import '../studio_theme.dart';
import 'draft.dart';
import 'option_section.dart';
import 'prompt_library.dart';
import 'single_design_prompt.dart';
import 'sketch_library.dart';

class SingleDesignControls extends StatefulWidget {
  const SingleDesignControls({
    super.key,
    required this.work,
    required this.api,
    required this.changed,
    this.categoryFocus,
    this.descriptionFocus,
  });
  final FocusNode? categoryFocus, descriptionFocus;
  final WorkDraft work;
  final StudioApi api;
  final VoidCallback changed;

  @override
  State<SingleDesignControls> createState() => _SingleDesignControlsState();
}

class _SingleDesignControlsState extends State<SingleDesignControls> {
  WorkDraft get work => widget.work;
  String get prompt => work.params['creativePrompt']?.toString() ?? '';
  List<String> get structureFields =>
      singleDesignStructureFields(work.tool, work.params['category']);
  String get assembled => singleDesignAutomaticPrompt(work.tool, work.params);
  late final description = TextEditingController(text: prompt);

  @override
  void didUpdateWidget(SingleDesignControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (description.text != prompt) description.text = prompt;
  }

  @override
  void dispose() {
    description.dispose();
    super.dispose();
  }

  void updateOptions(VoidCallback change) {
    final previous = assembled;
    change();
    final next = assembled;
    final text = previous == next
        ? prompt
        : [
            next,
            singleDesignManualPrompt(prompt, previous),
          ].where((part) => part.isNotEmpty).join('\n');
    work.params['creativePrompt'] = text;
    if (description.text != text) description.text = text;
    setState(() {});
    widget.changed();
  }

  void select(String key, String value) => updateOptions(() {
    work.params[key] = value;
    if (key == 'category') {
      final valid = structureFields;
      for (final id in singleDesignStructureIds) {
        if (!valid.contains(id) && work.params.containsKey(id))
          work.params[id] = '';
      }
    }
  });

  void clear() => updateOptions(() {
    for (final field in records(work.tool['fields'])) {
      if (field['id'] != 'creativePrompt') work.params[field['id']] = '';
    }
  });

  Future<void> chooseCategory() async {
    final owner = work;
    final category = records(
      work.tool['fields'],
    ).firstWhere((f) => f['id'] == 'category');
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => _CategoryChooser(
        groups: work.tool['categoryGroups'] as Map? ?? {},
        all: (category['options'] as List)
            .whereType<String>()
            .where((s) => s.isNotEmpty)
            .toList(),
        selected: work.params['category'] as String? ?? '',
      ),
    );
    if (mounted && work == owner && picked != null) select('category', picked);
  }

  Widget field(Json field) {
    final id = field['id'] as String, label = field['label'] as String;
    final value = work.params[id]?.toString() ?? '';
    return Material(
      color: id == 'brand' ? StudioStyle.rowFill : StudioStyle.surface,
      borderRadius: BorderRadius.circular(StudioStyle.controlRadius),
      clipBehavior: Clip.antiAlias,
      child: StudioSelect<String>.row(
        wrapLongMenu: true,
        key: ValueKey(id),
        initialValue: value,
        label: label,
        items: [
          DropdownMenuItem(
            value: '',
            child: Text(
              value.isEmpty ? '请选择' : '清除选择',
              style: const TextStyle(color: StudioStyle.muted),
            ),
          ),
          for (final option
              in (field['options'] as List? ?? []).whereType<String>().where(
                (s) => s.isNotEmpty,
              ))
            DropdownMenuItem(value: option, child: Text(option)),
        ],
        onChanged: (next) {
          if (next != null) select(id, next == value ? '' : next);
        },
      ),
    );
  }

  Widget group(String title, List<String> keys) {
    final rows = records(
      work.tool['fields'],
    ).where((f) => keys.contains(f['id'])).toList();
    final selectedCount = rows
        .where((row) => (work.params[row['id']] ?? '') != '')
        .length;
    return OptionSection(
      key: ValueKey((work.id, title)),
      title: title,
      summary: selectedCount > 0 ? '已选 $selectedCount 项' : '',
      childSpacing: StudioStyle.itemGap,
      children: [
        for (final row in rows)
          if (row['id'] == 'color')
            StudioPanel(
              color: StudioStyle.surface,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: StudioStyle.itemGap,
                children: [
                  Text(
                    row['label'],
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  SketchGarmentPalette(
                    value: work.params['color'] ?? '',
                    onChanged: (v) => select('color', v),
                  ),
                ],
              ),
            )
          else
            field(row),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final category = work.params['category']?.toString() ?? '';
    final activeStructure = structureFields;
    final structureIds = singleDesignStructureIds;
    final steps = records(work.tool['fields'])
        .map((f) => f['id'] as String)
        .where(
          (id) =>
              !['category', 'creativePrompt'].contains(id) &&
              (!structureIds.contains(id) || activeStructure.contains(id)),
        );
    final count = steps.where((id) => (work.params[id] ?? '') != '').length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: StudioStyle.itemGap,
      children: [
        StudioPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: StudioStyle.itemGap,
            children: [
              Text('创作描述', style: StudioStyle.sectionTitle(context)),
              StudioListRow(
                child: ListTile(
                  focusNode: widget.categoryFocus,
                  leading: const Icon(Icons.checkroom_outlined),
                  title: Text(category.isEmpty ? '选择服装品类' : category),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: chooseCategory,
                ),
              ),
              TextField(
                controller: description,
                focusNode: widget.descriptionFocus,
                minLines: 3,
                maxLines: 10,
                maxLength:
                    records(work.tool['fields']).firstWhere(
                          (f) => f['id'] == 'creativePrompt',
                        )['maxLength']
                        as int?,
                decoration: const InputDecoration(hintText: '例如，设计一件春季通勤短夹克'),
                onChanged: (v) {
                  work.params['creativePrompt'] = v;
                  setState(() {});
                  widget.changed();
                },
              ),
              StudioPromptActions(
                api: widget.api,
                text: prompt,
                apply: (v) {
                  description.text = v;
                  work.params['creativePrompt'] = v;
                  setState(() {});
                  widget.changed();
                },
              ),
            ],
          ),
        ),
        StudioPanel(
          child: ExpansionTile(
            initiallyExpanded: count > 0,
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: EdgeInsets.zero,
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: Text('设计细节（选填）', style: StudioStyle.sectionTitle(context)),
            subtitle: Text(
              count == 0 ? '人群、面料、版型与品牌' : '已选 $count 项',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: StudioStyle.itemGap,
                children: [
                  group('人群与定位', [
                    'sex',
                    'age',
                    'season',
                    'scene',
                    'style',
                    'market',
                    'sellingPoint',
                  ]),
                  group('面料、配色与工艺', [
                    'color',
                    'material',
                    'weight',
                    'pattern',
                    'craft',
                    'detail',
                  ]),
                  group('版型与结构', activeStructure),
                  for (final brand in records(
                    work.tool['fields'],
                  ).where((f) => f['id'] == 'brand'))
                    field(brand),
                  if (assembled.isNotEmpty) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: clear,
                        child: const Text('清除重选'),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CategoryChooser extends StatefulWidget {
  const _CategoryChooser({
    required this.groups,
    required this.all,
    required this.selected,
  });
  final Map groups;
  final List<String> all;
  final String selected;
  @override
  State<_CategoryChooser> createState() => _CategoryChooserState();
}

class _CategoryChooserState extends State<_CategoryChooser> {
  final search = TextEditingController();
  String group = '全部';
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = search.text.trim().toLowerCase();
    final choices =
        (group == '全部'
                ? widget.all
                : (widget.groups[group] as List).cast<String>())
            .where((s) {
              final key = s == '旗袍' ? '旗袍 qipao cheongsam' : s.toLowerCase();
              return key.contains(query);
            })
            .toList();
    void pick(String value) =>
        Navigator.pop(context, value == widget.selected ? '' : value);
    return AlertDialog(
      title: const Text('服装品类'),
      content: SizedBox(
        width: 440,
        height: MediaQuery.sizeOf(context).height * .53,
        child: Column(
          spacing: StudioStyle.itemGap,
          children: [
            TextField(
              controller: search,
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: '搜索全部服装品类',
              ),
              onChanged: (_) => setState(() => group = '全部'),
              onSubmitted: (_) {
                if (choices.isNotEmpty) pick(choices.first);
              },
            ),
            StudioSelect<String>.field(
              wrapLongMenu: true,
              initialValue: group,
              decoration: const InputDecoration(labelText: '品类分组'),
              items: [
                for (final g in {'全部', ...widget.groups.keys.cast<String>()})
                  DropdownMenuItem(value: g, child: Text(g)),
              ],
              onChanged: (v) {
                if (v != null)
                  setState(() {
                    group = v;
                    search.clear();
                  });
              },
            ),
            Expanded(
              child: choices.isEmpty
                  ? const Center(child: Text('没有匹配的品类'))
                  : ListView.builder(
                      itemCount: choices.length,
                      itemBuilder: (_, index) => StudioListRow(
                        child: ListTile(
                          title: Text(choices[index]),
                          trailing: choices[index] == widget.selected
                              ? const Icon(Icons.check)
                              : null,
                          onTap: () => pick(choices[index]),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        DialogButtons(
          children: [
            if (widget.selected.isNotEmpty)
              TextButton(
                onPressed: () => Navigator.pop(context, ''),
                child: const Text('清除品类'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        ),
      ],
    );
  }
}
