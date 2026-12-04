import '../record_pager.dart';
import 'recolor_picker.dart';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'workbench_actions.dart';
import 'option_section.dart';
import '../studio_theme.dart' show StudioStyle;
import 'draft.dart';
import 'eyedropper.dart';

const _validHex = r'^#[0-9A-Fa-f]{6}$';
Color _paint(String s) => RegExp(_validHex).hasMatch(s)
    ? Color(int.parse(s.substring(1), radix: 16) | 0xff000000)
    : const Color(0xffcccccc);
(String, String) automaticRecolorPair(String hex) {
  final rgb = [
    1,
    3,
    5,
  ].map((n) => int.parse(hex.substring(n, n + 2), radix: 16)).toList();
  final dark = (.2126 * rgb[0] + .7152 * rgb[1] + .0722 * rgb[2]) / 255 < .55;
  String calc(int Function(int) f) =>
      '#${rgb.map((i) => f(i).toRadixString(16).padLeft(2, '0')).join('').toUpperCase()}';
  return dark
      ? (hex, calc((v) => (v + (255 - v) * .72).round()))
      : (calc((v) => (v * .35).round()), hex);
}

String? captureRecolorOverride(WorkDraft w) {
  if (w.toolId != 'recolor' ||
      w.mode != 'family' ||
      w.params['colorStrategy'] != '协调双色' ||
      w.params['useToneOverride'] != true)
    return null;
  return jsonEncode([
    w.params['_toneRevision'] ??= const Uuid().v4(),
    for (final key in [
      'selectedFamilyId',
      'selectedFamilyColorId',
      'deepTone',
      'lightTone',
    ])
      w.params[key],
  ]);
}

bool consumeRecolorOverride(WorkDraft w, String? token) {
  if (token == null || captureRecolorOverride(w) != token) return false;
  w.params['useToneOverride'] = false;
  w.params.remove('_toneRevision');
  return true;
}

class RecolorStudioControls extends StatefulWidget {
  final WorkDraft work;
  final WorkCatalog catalog;
  final FocusNode? rulesFocus;
  final Future<WorkImage?> Function()? pickColorSample;
  final VoidCallback changed;
  final ValueChanged<String>? onMode;
  final List<Json> jobs;
  final Future<void> Function(Json, Json)? previewVersion;
  const RecolorStudioControls({
    super.key,
    required this.work,
    required this.catalog,
    this.rulesFocus,
    this.pickColorSample,
    required this.changed,
    this.onMode,
    this.jobs = const [],
    this.previewVersion,
  });
  @override
  State<RecolorStudioControls> createState() => _RecolorStudioControlsState();
}

class _RecolorStudioControlsState extends State<RecolorStudioControls> {
  String search = '', themeSearch = '';
  int historyRevision = 0;
  late final TextEditingController custom;
  int historyPage = 0;
  WorkDraft get w => widget.work;
  Json get p => w.params;
  List<Json> get families => records(widget.catalog.colors['COLOR_FAMILIES']);
  List<Json> get themes => records(widget.catalog.colors['SMART_THEMES']);
  List<Json> get presets =>
      records(widget.catalog.colors['MANUAL_COLOR_PRESETS']);
  Json get family => families.firstWhere(
    (a) => a['id'] == p['selectedFamilyId'],
    orElse: () => families.first,
  );
  Json get selected {
    final colors = records(family['colors']);
    return colors.firstWhere(
      (a) => a['id'] == p['selectedFamilyColorId'],
      orElse: () => colors.length > 2 ? colors[2] : colors.first,
    );
  }

  @override
  void initState() {
    super.initState();
    custom = TextEditingController(text: p['customPrompt'] ?? '');
    ensureDefaults();
  }

  @override
  void didUpdateWidget(RecolorStudioControls old) {
    super.didUpdateWidget(old);
    if (old.work.id != widget.work.id) historyPage = 0;
    if (old.work.id != w.id) {
      search = '';
      themeSearch = '';
    }
    syncPrompt();
    ensureDefaults();
  }

  @override
  void dispose() {
    custom.dispose();
    super.dispose();
  }

  void syncPrompt() {
    final next = p['customPrompt']?.toString() ?? '';
    if (next != custom.text) {
      custom.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }
  }

  void ensureDefaults() {
    p['selectedFamilyId'] = family['id'];
    p['selectedFamilyColorId'] = selected['id'];
    if (!themes.any((t) => t['id'] == p['smartThemeId']))
      p['smartThemeId'] = themes.first['id'];
    p['smartCategory'] ??= 'all';
  }

  void change(VoidCallback fn) {
    setState(fn);
    widget.changed();
  }

  void toneChange(VoidCallback fn) => change(() {
    fn();
    p['_toneRevision'] = const Uuid().v4();
  });
  void chooseFamily(Json f) => toneChange(() {
    p['selectedFamilyId'] = f['id'];
    final colors = records(f['colors']);
    p['selectedFamilyColorId'] = (colors.length > 2
        ? colors[2]
        : colors.first)['id'];
    p['useToneOverride'] = false;
    search = '';
  });
  Widget title(String s) => Padding(
    padding: const EdgeInsets.only(top: StudioStyle.itemGap),
    child: Semantics(
      header: true,
      child: Text(s, style: StudioStyle.sectionTitle(context)),
    ),
  );
  Widget choices(String key, List<String> options) => WorkbenchActions(
    minWidth: 98,
    maxColumns: 3,
    children: [
      for (final s in options)
        ChoiceChip(
          label: Text(s),
          selected: p[key] == s,
          onSelected: (_) => toneChange(() {
            p[key] = s;
            if (key == 'colorStrategy' && s != '协调双色')
              p['useToneOverride'] = false;
          }),
        ),
    ],
  );
  Widget dot(String hex, {double size = 24}) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: _paint(hex),
      borderRadius: BorderRadius.circular(5),
      boxShadow: const [
        BoxShadow(
          color: Color(0x20000000),
          offset: Offset(0, 1),
          blurRadius: 3,
        ),
      ],
    ),
  );
  List<Json> get rules {
    try {
      return records(jsonDecode(p['replacements'] ?? '[]'));
    } on FormatException {
      return [];
    }
  }

  void saveRules(List<Json> list) => change(() {
    p['replacements'] = jsonEncode(list);
    w.recipe = null;
  });
  Future<String?> chooseColor(String label, String old) => showDialog<String>(
    context: context,
    builder: (_) => RecolorPicker(label: label, initial: old, presets: presets),
  );

  Widget colorButton(
    String label,
    String value,
    ValueChanged<String> apply, {
    FocusNode? focusNode,
  }) => OutlinedButton.icon(
    focusNode: focusNode,
    onPressed: () async {
      final r = await chooseColor(label, value);
      if (r != null && mounted) apply(r);
    },
    icon: dot(value, size: 19),
    label: Text('$label $value', maxLines: 1, overflow: TextOverflow.ellipsis),
  );
  Widget familyPanel() {
    final colors = records(family['colors']),
        query = search.trim().toLowerCase();
    final matches = colors
        .where(
          (c) => [
            'name',
            'tag',
            'vibe',
            'hex',
            'depth',
          ].any((k) => c[k].toString().toLowerCase().contains(query)),
        )
        .toList();
    return Column(
      spacing: StudioStyle.groupGap,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title('色系库'),
        WorkbenchActions(
          minWidth: 114,
          maxColumns: 4,
          children: [
            for (final f in families)
              ChoiceChip(
                avatar: dot(records(f['colors'])[3]['hex'], size: 18),
                label: Text(f['shortName']),
                selected: f['id'] == family['id'],
                onSelected: (_) {
                  if (f['id'] != family['id']) chooseFamily(f);
                },
              ),
          ],
        ),
        title(family['name']),
        Text(family['tagline']),
        TextFormField(
          key: ValueKey('${w.id}/$historyRevision/${family['id']}/search'),
          initialValue: search,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: '搜索颜色、标签或色值',
          ),
          onChanged: (s) => setState(() => search = s),
        ),
        if (matches.isEmpty)
          const Padding(padding: EdgeInsets.all(12), child: Text('本色系内没有匹配的颜色'))
        else
          WorkbenchActions(
            minWidth: 154,
            height: 78,
            maxColumns: 3,
            children: [
              for (final c in matches)
                Tooltip(
                  message: c['vibe'],
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: c['id'] == selected['id']
                          ? Theme.of(context).colorScheme.secondaryContainer
                          : null,
                    ),
                    onPressed: () {
                      if (c['id'] != selected['id']) {
                        toneChange(() {
                          p['selectedFamilyColorId'] = c['id'];
                          p['useToneOverride'] = false;
                        });
                      }
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        dot(c['hex'], size: 28),
                        const SizedBox(width: 7),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c['name']),
                            Text(
                              c['hex'],
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            Text(
                              '${c['depth']} · ${c['tag']}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        Text('${selected['name']} · ${selected['vibe']}'),
      ],
    );
  }

  Widget smartPanel() {
    final cats = records(widget.catalog.colors['THEME_CATEGORIES']);
    final category = p['smartCategory'];
    final query = themeSearch.trim().toLowerCase();
    final filtered = themes.where(
      (a) =>
          (category == 'all' || a['category'] == category) &&
          [
            'name',
            'subtitle',
            'tag',
          ].any((k) => a[k].toString().toLowerCase().contains(query)),
    );
    return Column(
      spacing: StudioStyle.groupGap,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title('主题色组'),
        WorkbenchActions(
          minWidth: 114,
          maxColumns: 4,
          children: [
            for (final a in cats)
              ChoiceChip(
                label: Text(a['name']),
                selected: a['id'] == category,
                onSelected: (_) => change(() {
                  p['smartCategory'] = a['id'];
                  final list = themes.where(
                    (t) => a['id'] == 'all' || t['category'] == a['id'],
                  );
                  if (list.isNotEmpty &&
                      !list.any((t) => t['id'] == p['smartThemeId']))
                    p['smartThemeId'] = list.first['id'];
                }),
              ),
          ],
        ),
        TextFormField(
          key: ValueKey('${w.id}/$historyRevision/theme-search'),
          initialValue: themeSearch,
          decoration: const InputDecoration(
            labelText: '搜索搭配风格',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => themeSearch = v),
        ),
        if (filtered.isEmpty)
          const Padding(padding: EdgeInsets.all(12), child: Text('没有匹配的搭配')),
        for (final t in filtered)
          Card(
            child: InkWell(
              onTap: () => change(() => p['smartThemeId'] = t['id']),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t['name'],
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        if (t['id'] == p['smartThemeId'])
                          const Icon(Icons.check_circle),
                      ],
                    ),
                    Text(t['subtitle']),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final a in records(t['palette']))
                          Tooltip(
                            message:
                                '${a['name']} · ${a['role']} · ${a['hex']}',
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                dot(a['hex'], size: 27),
                                if (p['smartThemeId'] == t['id'])
                                  Text(
                                    '${a['role']} · ${a['name']}',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget manualPanel() {
    final list = rules;
    final sources = <String, String>{};
    final conflict = list.indexWhere((r) {
      final source = r['sourceColor'].toString().toUpperCase();
      final target = r['targetColor'].toString().toUpperCase();
      return sources.putIfAbsent(source, () => target) != target;
    });
    return Column(
      spacing: StudioStyle.groupGap,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title('手动颜色替换'),
        for (final (n, r) in list.indexed)
          Card(
            key: ValueKey('${w.id}/$historyRevision/${r['id'] ?? 'old-$n'}'),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                spacing: StudioStyle.itemGap,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          initialValue: r['label'] ?? '规则 ${n + 1}',
                          decoration: const InputDecoration(labelText: '规则名称'),
                          onChanged: (v) {
                            r['label'] = v;
                            saveRules(list);
                          },
                        ),
                      ),
                      IconButton(
                        tooltip: '删除规则 ${n + 1}',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () {
                          list.removeAt(n);
                          saveRules(list);
                        },
                      ),
                    ],
                  ),
                  WorkbenchActions(
                    minWidth: 150,
                    maxColumns: 2,
                    children: [
                      for (final (k, name) in [
                        ('sourceColor', '原色'),
                        ('targetColor', '目标色'),
                      ])
                        colorButton(
                          name,
                          r[k] ?? '#000000',
                          (v) {
                            r[k] = v;
                            saveRules(list);
                          },
                          focusNode: n == conflict && k == 'targetColor'
                              ? widget.rulesFocus
                              : null,
                        ),
                      if (widget.pickColorSample != null)
                        OutlinedButton.icon(
                          onPressed: () async {
                            final draft = w;
                            try {
                              final sample = await widget.pickColorSample!();
                              if (!mounted || w != draft || sample == null)
                                return;
                              final color = await sampleGarmentColor(
                                context,
                                sample,
                                title: '在色样上点选目标色',
                              );
                              if (mounted && w == draft && color != null) {
                                r['targetColor'] = color;
                                saveRules(list);
                              }
                            } on Exception catch (error) {
                              if (mounted)
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(error.toString())),
                                );
                            }
                          },
                          icon: const Icon(Icons.palette_outlined),
                          label: const Text('从色样取目标色'),
                        ),
                      OutlinedButton.icon(
                        onPressed: w.source == null
                            ? null
                            : () async {
                                final v = await sampleGarmentColor(
                                  context,
                                  w.source!,
                                );
                                if (v != null && mounted) {
                                  r['sourceColor'] = v;
                                  saveRules(list);
                                }
                              },
                        icon: const Icon(Icons.colorize),
                        label: const Text('从原图取色'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        WorkbenchActions(
          minWidth: 150,
          maxColumns: 2,
          children: [
            OutlinedButton.icon(
              focusNode: conflict < 0 ? widget.rulesFocus : null,
              onPressed: list.length >= 24 ? null : () => addRule('#3B82F6'),
              icon: const Icon(Icons.add),
              label: const Text('添加替换规则'),
            ),
            OutlinedButton.icon(
              onPressed: list.length >= 24 || w.source == null
                  ? null
                  : () async {
                      final page = w, source = w.source!;
                      final color = await sampleGarmentColor(context, source);
                      if (mounted &&
                          page == w &&
                          w.source == source &&
                          color != null)
                        addRule(color);
                    },
              icon: const Icon(Icons.colorize),
              label: const Text('从原图取色建规则'),
            ),
          ],
        ),
      ],
    );
  }

  void addRule(String sourceColor) {
    final current = rules;
    if (current.length >= 24) return;
    current.add({
      'id': const Uuid().v4(),
      'sourceColor': sourceColor,
      'targetColor': '#EF4444',
      'label': '规则 ${current.length + 1}',
    });
    saveRules(current);
  }

  WorkImage? originalFor(Json job) {
    final id = (job['spec']?['inputs'] as List?)
        ?.whereType<Map>()
        .where((m) => m['role'] == w.primaryRole)
        .firstOrNull?['inputId'];
    if (id == null) return null;
    final file = (job['files'] as Map?)?[id] ?? job['before'];
    if (file is WorkImage && file.id == id) return file;
    return null;
  }

  void restore(Json job, WorkImage source) {
    final spec = job['spec'] as Map, saved = spec['parameters'] as Map;
    toneChange(() {
      w.files[w.primaryRole] = [source];
      w.recipe = null;
      w.swatch = null;
      w.mode = spec['mode'];
      // Reset inactive values from the current page before applying this snapshot.
      final defaults = WorkDraft(w.tool).params;
      for (final key in {
        ...defaults.keys,
        'selectedFamilyId',
        'selectedFamilyColorId',
        'smartCategory',
        'smartThemeId',
        'replacements',
      }) {
        if (saved.containsKey(key)) {
          p[key] = saved[key];
        } else if (defaults.containsKey(key)) {
          p[key] = defaults[key];
        } else {
          p.remove(key);
        }
      }
      search = '';
      themeSearch = '';
      historyRevision++;
      ensureDefaults();
      syncPrompt();
    });
    widget.onMode?.call(w.mode);
  }

  Widget history() {
    final rows = <(Json, Json)>[];
    for (final job in widget.jobs) {
      final spec = job['spec'];
      if (spec is! Map ||
          spec['toolId'] != 'recolor' ||
          spec['parameters'] is! Map ||
          !['family', 'smart', 'manual'].contains(spec['mode']) ||
          spec['operation'] != 'generate')
        continue;
      final item = records(job['items'])
          .where(
            (i) =>
                i['kind'] == 'image' &&
                i['status'] == 'settled' &&
                !galleryImageRemoved(i),
          )
          .firstOrNull;
      if (item != null) rows.add((job, item));
    }
    final indexPage = historyPage.clamp(
      0,
      rows.isEmpty ? 0 : (rows.length - 1) ~/ recordPageSize,
    );
    return Column(
      spacing: StudioStyle.groupGap,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title('色彩探索记录'),
        if (rows.isEmpty) const Text('生成后可在这里恢复原图与配色设置。'),
        for (final (index, row)
            in rows.indexed
                .skip(indexPage * recordPageSize)
                .take(recordPageSize))
          Builder(
            builder: (context) {
              final (job, item) = row;
              final src = originalFor(job);
              final spec = job['spec'] as Map,
                  saved = spec['parameters'] as Map;
              final name = switch (spec['mode']) {
                'family' =>
                  families
                          .expand((f) => records(f['colors']))
                          .where(
                            (c) => c['id'] == saved['selectedFamilyColorId'],
                          )
                          .firstOrNull?['name'] ??
                      '色系选色',
                'smart' =>
                  themes
                          .where((t) => t['id'] == saved['smartThemeId'])
                          .firstOrNull?['name'] ??
                      '组合搭配',
                _ => '吸管自定义',
              };
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$name · ${saved['targetScope'] ?? ''} · ${saved['colorStrategy'] ?? ''}',
                      ),
                      if (src != null) Text(src.file.name),
                      const SizedBox(height: 6),
                      WorkbenchActions(
                        maxColumns: 2,
                        children: [
                          OutlinedButton(
                            onPressed: src == null
                                ? null
                                : () => restore(job, src),
                            child: Text(src == null ? '原图暂不可用' : '恢复此配色'),
                          ),
                          if (widget.previewVersion != null)
                            OutlinedButton(
                              onPressed: () =>
                                  widget.previewVersion!(job, item),
                              child: Text('查看效果 ${rows.length - index}'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        RecordPager(
          page: indexPage,
          hasNext: (indexPage + 1) * recordPageSize < rows.length,
          onPrevious: () => setState(() => historyPage = indexPage - 1),
          onNext: () => setState(() => historyPage = indexPage + 1),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final pair = automaticRecolorPair(selected['hex']);
    return Column(
      spacing: StudioStyle.groupGap,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title('换色方式'),
        WorkbenchActions(
          minWidth: 104,
          maxColumns: 3,
          children: [
            for (final m in records(w.tool['modes']))
              ChoiceChip(
                label: Text(m['label']),
                selected: w.mode == m['id'],
                onSelected: (_) {
                  if (w.mode != m['id']) {
                    toneChange(() {
                      w.mode = m['id'];
                      w.recipe = null;
                      p['useToneOverride'] = false;
                    });
                    widget.onMode?.call(m['id']);
                  }
                },
              ),
          ],
        ),
        if (w.mode == 'family')
          familyPanel()
        else if (w.mode == 'smart')
          smartPanel()
        else
          manualPanel(),
        OptionSection(
          key: ValueKey('recolor:${w.id}:settings'),
          title: w.mode == 'manual' ? '换色范围与补充' : '部位与换色策略',
          childSpacing: StudioStyle.groupGap,
          summary: [
            p['targetScope'],
            if (w.mode != 'manual') p['colorStrategy'],
          ].whereType<String>().join(' · '),
          children: [
            title('换色部位'),
            choices('targetScope', ['上装 / 主体', '整套衣物', '仅下装']),
            if (w.mode != 'manual') ...[
              title('换色策略'),
              choices('colorStrategy', ['保留花纹', '协调双色', '整体纯色']),
            ],
            if (w.mode == 'family' && p['colorStrategy'] == '协调双色') ...[
              title('协调双色'),
              Wrap(
                spacing: 8,
                children: [
                  dot(pair.$1),
                  Text(pair.$1),
                  dot(pair.$2),
                  Text(pair.$2),
                ],
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('本次覆盖协调双色'),
                value: p['useToneOverride'] == true,
                onChanged: (v) => toneChange(() {
                  p['useToneOverride'] = v;
                  if (v) {
                    p['deepTone'] = pair.$1;
                    p['lightTone'] = pair.$2;
                  }
                }),
              ),
              if (p['useToneOverride'] == true)
                WorkbenchActions(
                  minWidth: 150,
                  maxColumns: 2,
                  children: [
                    for (final (k, n) in [
                      ('deepTone', '本次深色'),
                      ('lightTone', '本次浅色'),
                    ])
                      colorButton(n, p[k], (v) => toneChange(() => p[k] = v)),
                  ],
                ),
            ],
            TextFormField(
              controller: custom,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: '补充要求',
                hintText: '例如保持扣子、辅料和背景原色',
              ),
              onChanged: (s) => change(() => p['customPrompt'] = s),
            ),
          ],
        ),
        history(),
      ],
    );
  }
}
