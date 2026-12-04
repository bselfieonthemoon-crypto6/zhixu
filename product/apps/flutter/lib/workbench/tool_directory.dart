import '../tool_cover_image.dart';
import '../studio_api.dart';
import 'package:material_ui/material_ui.dart';
import '../module_buttons.dart';
import '../dialog_buttons.dart';
import '../studio_theme.dart';
import 'draft.dart';

const _legacyGroups = {
  '设计与改款': ['revision', 'knit', 'sketch', 'recolor', 'elements', 'region'],
  '面料打样': ['swatch', 'tryon'],
  '商品搭配与拍摄': ['outfit', 'look', 'white', 'photo'],
  '生产交付': ['production'],
};

const _entries = <String, (String, String)>{
  'revision': ('原款 → 改款方案', '设计师 原款开发 版型 廓形 设计提案 颜色 工艺'),
  'knit': ('针织原款 → 毛织方案', '毛衫 针织设计 组织 纱线 材质 工艺'),
  'sketch': ('手绘稿 → 面料效果图', '设计师 草图 线稿 面料融合 花型 配色'),
  'recolor': ('款式图 → 配色方案', '商品企划 色卡 换色 撞色 系列配色'),
  'elements': ('原款 → 元素改款图', '设计师 贴布 口袋 绣花 纽扣 元素部位'),
  'region': ('选区 → 局部修改图', '局部改款 框选修改 局部重绘 蒙版 修改 修图 框选 批注'),
  'swatch': ('纱线 → 织片配方卡', '布片小样 纱线 针织横机 编织 布样 打样师 组织 密度 织片 配纱 工艺'),
  'tryon': ('款式＋布样 → 上身图', '小样上身 面料替换 面料贴图 换面料 试布 花型 缩放 上身 设计师'),
  'outfit': ('单品 → 成套搭配图', '造型师 买手 陈列 商品企划 配套 配色'),
  'look': ('单品 → 模特图集', '拍摄 模特穿搭 电商摄影 型录 lookbook 造型师'),
  'white': ('服装照 → 立体白底图', '电商主图 商品图 静物 3d 立体 去背景'),
  'photo': ('正背面 → 多视角图', '多角度展示 一键实拍图 多视角拍摄 电商摄影 细节图 实拍 商品详情 商品摄影'),
  'production': (
    '款式图 → 打样单与生产单',
    '版单与生产单 板单与生产单 版单 板单 制单 版师 跟单 工厂 尺码表 尺寸表 技术包 tech pack techpack POM 工艺单 订单',
  ),
};

Map<String, List<String>> groupDirectoryTools(List<Json> tools) {
  if (tools.any((t) => t.containsKey('directoryOrder'))) {
    final groups = <String, List<String>>{};
    for (final tool in tools) {
      (groups[tool['category'] ?? '创作工具'] ??= []).add(tool['id']);
    }
    return groups;
  }
  final available = tools.map((tool) => tool['id']).toSet();
  final groups = {
    for (final group in _legacyGroups.entries)
      group.key: group.value.where(available.contains).toList(),
  };
  for (final tool in tools) {
    final id = tool['id'] as String;
    if (_entries.containsKey(id)) continue;
    (groups[tool['category'] as String? ?? '创作工具'] ??= []).add(id);
  }
  return groups;
}

String directorySummary(Json tool) =>
    tool['summary'] as String? ??
    _entries[tool['id']]?.$1 ??
    tool['description'] as String? ??
    '';

IconData directoryToolIcon(Json tool, Map<String, IconData> icons) =>
    icons[tool['id']] ??
    _categoryIcons[tool['category']] ??
    Icons.grid_view_rounded;

bool matchesTool(Json tool, String query) {
  final searchable = [
    tool['name'],
    tool['id'],
    if (tool['searchAliases'] is List) ...(tool['searchAliases'] as List),
    if (tool['searchAliases'] == null && tool['id'] == 'revision')
      '全品类改款 毛织改款 针织 毛衫 组织 纱线',
    if (tool['searchAliases'] == null && tool['id'] == 'series-design') '系列扩款',
    if (tool['searchAliases'] == null && tool['id'] == 'angle-display') '多角度展示',
    tool['description'],
    tool['category'],
    tool['summary'],
    if (tool['searchAliases'] == null) ...[
      _entries[tool['id']]?.$1,
      _entries[tool['id']]?.$2,
    ],
  ].whereType<String>().join(' ').toLowerCase();
  return query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .every(searchable.contains);
}

enum _ToolIntent {
  sketch('有手绘稿', {'single-design', 'sketch'}),
  redesign('有款式图', {
    'inspiration',
    'revision',
    'knit',
    'recolor',
    'elements',
    'region',
    'local-redesign',
    'lineart-extract',
  }),
  photography('准备商品图', {
    'white',
    'photo',
    'angle-display',
    'look',
    'hero-optimize',
    'detail-page',
  }),
  production('准备制单', {'production'});

  const _ToolIntent(this.label, this.tools);
  final String label;
  final Set<String> tools;
  bool includes(Json tool) => tools.contains(tool['id']);
}

class _ToolIntentFilters extends StatelessWidget {
  const _ToolIntentFilters(this.tools, this.selected, this.onChanged);

  final List<Json> tools;
  final _ToolIntent? selected;
  final ValueChanged<_ToolIntent?> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: StudioStyle.itemGap,
    children: [
      for (final intent in _ToolIntent.values.where(
        (intent) => tools.any(intent.includes),
      ))
        FilterChip(
          label: Text(intent.label),
          selected: selected == intent,
          onSelected: (selected) => onChanged(selected ? intent : null),
        ),
    ],
  );
}

class ToolDirectory extends StatefulWidget {
  const ToolDirectory({
    super.key,
    this.refresh,
    this.api,
    required this.tools,
    required this.search,
    this.onManageFavorites,
    required this.icons,
    required this.onOpen,
  });
  final StudioApi? api;
  final VoidCallback? refresh;
  final List<Json> tools;
  final TextEditingController search;
  final VoidCallback? onManageFavorites;
  final Map<String, IconData> icons;
  final ValueChanged<String>? onOpen;

  @override
  State<ToolDirectory> createState() => _ToolDirectoryState();
}

class _ToolDirectoryState extends State<ToolDirectory> {
  _ToolIntent? intent;

  @override
  void didUpdateWidget(ToolDirectory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (intent case final selection?
        when !widget.tools.any(selection.includes)) {
      intent = null;
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: widget.search,
    builder: (context, query, _) {
      final tools = widget.tools;
      final matches = {
        for (final tool in tools.where(
          (tool) =>
              (intent?.includes(tool) ?? true) && matchesTool(tool, query.text),
        ))
          tool['id'] as String: tool,
      };
      final groups = groupDirectoryTools(
        tools,
      ).entries.where((group) => group.value.any(matches.containsKey)).toList();

      Widget groupCard(MapEntry<String, List<String>> group) {
        final ids = group.value.where(matches.containsKey).toList();
        return _DirectoryGroup(
          title: group.key,
          ids: ids,
          api: widget.api,
          tools: matches,
          icons: widget.icons,
          onOpen: widget.onOpen,
        );
      }

      final actions = Wrap(
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (widget.refresh != null)
            IconButton(
              tooltip: '刷新工具目录',
              onPressed: widget.refresh,
              icon: const Icon(Icons.refresh),
            ),
          if (widget.onManageFavorites != null)
            OutlinedButton.icon(
              onPressed: widget.onManageFavorites,
              icon: const Icon(Icons.star_border_rounded, size: 18),
              label: const Text('管理常用工具'),
            ),
        ],
      );
      final heading = LayoutBuilder(
        builder: (context, box) {
          const title = StudioPageHeading('创作工具', primary: true);
          if (box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 310) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, actions],
            );
          }
          return Row(
            children: [
              const Expanded(child: title),
              actions,
            ],
          );
        },
      );
      final filter = TextField(
        controller: widget.search,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search, size: 20),
          hintText: '按工具、材料或交付物搜索',
          fillColor: StudioStyle.surface,
          suffixIcon: query.text.isEmpty
              ? null
              : IconButton(
                  tooltip: '清空搜索',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: widget.search.clear,
                ),
        ),
      );
      return LayoutBuilder(
        builder: (context, constraints) {
          final wide =
              constraints.maxWidth /
                  MediaQuery.textScalerOf(context).scale(1) >=
              820;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (wide)
                Row(
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: 12),
                    SizedBox(width: 320, child: filter),
                  ],
                )
              else ...[
                heading,
                const SizedBox(height: 12),
                filter,
              ],
              if (tools.isNotEmpty) ...[
                const SizedBox(height: StudioStyle.itemGap),
                _ToolIntentFilters(
                  tools,
                  intent,
                  (value) => setState(() => intent = value),
                ),
              ],
              if (matches.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    tools.isEmpty ? '暂无开放的创作工具' : '没有匹配的工具。试试调整关键词或取消筛选。',
                  ),
                )
              else ...[
                const SizedBox(height: 16),
                if (wide && groups.length > 1)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (index, column) in [
                        groups.take((groups.length + 1) ~/ 2),
                        groups.skip((groups.length + 1) ~/ 2),
                      ].indexed) ...[
                        if (index > 0) const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final group in column)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 16),
                                  child: groupCard(group),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  )
                else
                  for (final group in groups)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: groupCard(group),
                    ),
              ],
            ],
          );
        },
      );
    },
  );
}

const _categoryIcons = {
  '设计与改款': Icons.design_services_outlined,
  '面料打样': Icons.grid_on_rounded,
  '商品搭配与拍摄': Icons.photo_camera_outlined,
  '生产交付': Icons.straighten_outlined,
  '图案与面料': Icons.texture,
  '模特与试衣': Icons.checkroom_outlined,
  '商品视觉': Icons.photo_camera_outlined,
  '图像处理': Icons.tune,
};

class _DirectoryGroup extends StatelessWidget {
  const _DirectoryGroup({
    required this.title,
    required this.ids,
    required this.api,
    required this.tools,
    required this.icons,
    required this.onOpen,
  });
  final String title;
  final List<String> ids;
  final StudioApi? api;
  final Map<String, Json> tools;
  final Map<String, IconData> icons;
  final ValueChanged<String>? onOpen;

  @override
  Widget build(BuildContext context) {
    return StudioPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: StudioStyle.lilacSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    _categoryIcons[title] ?? Icons.grid_view_rounded,
                    size: 22,
                    color: StudioStyle.ink,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(title, style: StudioStyle.sectionTitle(context)),
                ),
                Text(
                  '${ids.length} 项',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: StudioStyle.muted),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: ModuleButtons(
              height:
                  178.0 +
                  64 *
                      (MediaQuery.textScalerOf(context).scale(14) / 14 - 1)
                          .clamp(0.0, double.infinity),
              minWidth: 150,
              maxColumns: 3,
              reserveColumns: true,
              spacing: 8,
              children: [
                for (final id in ids)
                  Tooltip(
                    message: tools[id]!['description'] ?? '',
                    child: OutlinedButton(
                      key: ValueKey('directory-tool-$id'),
                      style: ButtonStyle(
                        textStyle: WidgetStatePropertyAll(
                          Theme.of(context).textTheme.titleMedium,
                        ),
                        padding: const WidgetStatePropertyAll(
                          EdgeInsets.fromLTRB(8, 10, 8, 6),
                        ),
                        alignment: Alignment.topCenter,
                        foregroundBuilder: (_, _, child) => child!,
                      ),
                      onPressed: onOpen == null ? null : () => onOpen!(id),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 88,
                            width: double.infinity,
                            child: api != null && tools[id]!['cover'] is String
                                ? ToolCoverImage(
                                    key: ValueKey(tools[id]!['cover']),
                                    api: api!,
                                    digest: tools[id]!['cover'],
                                    icon: directoryToolIcon(tools[id]!, icons),
                                  )
                                : Icon(
                                    directoryToolIcon(tools[id]!, icons),
                                    size: 32,
                                  ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                directoryToolIcon(tools[id]!, icons),
                                size: 16,
                                color: StudioStyle.muted,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  tools[id]!['name'],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            directorySummary(tools[id]!),
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: StudioStyle.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The creation picker and the home shortcut editor follow the directory's categories.
class GroupedToolChoices extends StatelessWidget {
  const GroupedToolChoices({
    super.key,
    required this.tools,
    required this.icons,
    required this.onChoose,
    this.selected,
  });
  final List<Json> tools;
  final Map<String, IconData> icons;
  final ValueChanged<String>? onChoose;
  final Set<String>? selected;

  @override
  Widget build(BuildContext context) {
    final byId = {for (final tool in tools) tool['id']: tool};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final group in groupDirectoryTools(tools).entries)
          if (group.value.any(byId.containsKey)) ...[
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 6),
              child: Semantics(
                header: true,
                child: Text(
                  group.key,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            for (final id in group.value.where(byId.containsKey))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Material(
                  color: selected?.contains(id) == true
                      ? StudioStyle.lilacSoft
                      : StudioStyle.rowFill,
                  borderRadius: BorderRadius.circular(
                    StudioStyle.controlRadius,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: selected != null
                      ? CheckboxListTile(
                          key: ValueKey('favorite-$id'),
                          secondary: Icon(
                            directoryToolIcon(byId[id]!, icons),
                            size: 21,
                            color: StudioStyle.ink,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                          ),
                          controlAffinity: ListTileControlAffinity.trailing,
                          title: Text(byId[id]!['name']),
                          value: selected!.contains(id),
                          checkColor: StudioStyle.surface,
                          side: const BorderSide(
                            color: StudioStyle.muted,
                            width: 1.5,
                          ),
                          fillColor: WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? StudioStyle.ink
                                : Colors.transparent,
                          ),
                          onChanged: onChoose == null
                              ? null
                              : (_) => onChoose!(id),
                        )
                      : ListTile(
                          key: ValueKey('create-tool-$id'),
                          leading: Icon(
                            directoryToolIcon(byId[id]!, icons),
                            size: 21,
                            color: StudioStyle.ink,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                          ),
                          title: Text(byId[id]!['name']),
                          subtitle: Text(directorySummary(byId[id]!)),
                          trailing: const Icon(Icons.chevron_right, size: 18),
                          onTap: onChoose == null ? null : () => onChoose!(id),
                        ),
                ),
              ),
          ],
      ],
    );
  }
}

Future<String?> pickNewTool(
  BuildContext context,
  List<Json> tools,
  Map<String, IconData> icons,
) {
  var query = '';
  _ToolIntent? intent;
  return showDialog<String>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) {
        final matches = tools
            .where(
              (tool) =>
                  (intent?.includes(tool) ?? true) && matchesTool(tool, query),
            )
            .toList();
        return AlertDialog(
          title: const Text('选择创作工具'),
          content: SizedBox(
            width: 448,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '搜索名称、材料或用途',
                  ),
                  onChanged: (value) => update(() => query = value),
                ),
                const SizedBox(height: StudioStyle.itemGap),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _ToolIntentFilters(
                    tools,
                    intent,
                    (value) => update(() => intent = value),
                  ),
                ),
                const SizedBox(height: StudioStyle.itemGap),
                if (matches.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('没有匹配的工具。试试调整关键词或取消筛选。'),
                  )
                else
                  Flexible(
                    child: SingleChildScrollView(
                      key: ValueKey((query, intent)),
                      child: GroupedToolChoices(
                        tools: matches,
                        icons: icons,
                        onChoose: (id) => Navigator.pop(dialog, id),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            DialogButtons(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('取消'),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
