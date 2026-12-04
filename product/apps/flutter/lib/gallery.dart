import 'image_spec_caption.dart';
import 'creation_tool_names.dart';
import 'dart:async';
import 'dart:typed_data';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'account_controls.dart' show collectFields, InputSpec, announce;
import 'collections.dart';
import 'dialog_buttons.dart';
import 'gallery_actions.dart';
import 'gallery_adjust.dart';
import 'management_widgets.dart';
import 'module_buttons.dart';
import 'record_pager.dart';
import 'task_policy.dart' show imageProgressInterval;
import 'studio_api.dart';
import 'studio_theme.dart';
import 'studio_select.dart';
import 'studio_thumbnail.dart';
import 'workbench/draft.dart' show WorkCatalog, records;
import 'workbench/result_destination.dart';

class GalleryFolderIcon extends StatelessWidget {
  const GalleryFolderIcon({super.key});

  static const double _width = 26 * 0.93;
  static const double _aspectRatio = 28 / 26;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/icons/gallery-folder.png',
    width: _width,
    height: _width / _aspectRatio,
    fit: BoxFit.fill,
    excludeFromSemantics: true,
  );
}

Future<bool> addGalleryToMaterials(
  BuildContext context,
  StudioApi api,
  List<String> ids,
) async {
  final folder = await Navigator.push<String>(
    context,
    MaterialPageRoute(
      builder: (_) => CollectionPage(
        api: api,
        onContinue: (_) {},
        fixedKind: 'material',
        selecting: true,
      ),
    ),
  );
  if (folder == null) return false;
  await api.post('/collections/$folder/results', {'itemIds': ids});
  return true;
}

class GalleryPage extends StatefulWidget {
  final StudioApi api;
  final ValueChanged<PickedFileData> onContinue;
  final ValueChanged<String>? onCollection;
  const GalleryPage({
    super.key,
    required this.api,
    required this.onContinue,
    this.onCollection,
  });
  @override
  State<GalleryPage> createState() => _GalleryPageState();
}

const _filters = ['全部', '已归款', '收藏', '回收站'];
const _favoriteRed = Color(0xffd42f46);

bool _allows(Map row, String op) =>
    row['actions'] is! List || (row['actions'] as List).contains(op);
String? _denial(Map row, String op) => _allows(row, op)
    ? null
    : row['unavailableActions']?[op] as String? ?? '当前图片不可执行此操作';
const _singleMenu = {
  'style': '归入款式',
  'metadata': '名称、标签与选图状态',
  'history': '版本记录',
  'material': '加入素材库',
  'adjust': '编辑图片',
  'preview_edit': 'AI 文字编辑',
  'preview_hd': 'AI 高清重绘',
  'download': '导出图片',
};
const _batchMenu = {
  'style': '归入款式',
  'material': '加入素材库',
  'pick': '标记选图状态',
  'favorite': '收藏',
  'download': '下载 ZIP',
};
StudioMenuItem<String> _actionItem(String key, String label, String? reason) =>
    StudioMenuItem<String>(
      value: key,
      enabled: reason == null,
      child: Text(reason == null ? label : '$label · $reason'),
    );

class _GalleryPageState extends State<GalleryPage> {
  int filter = 0, revision = 0, page = 0;
  final galleryCursor = RecordCursor();
  int? retryPage;
  bool hasNext = false;
  final scroll = ScrollController();
  final rows = <Map<String, dynamic>>[];
  String? sinceDate, problem, busy;
  bool loading = false;
  bool get selecting => selection.isNotEmpty;
  bool get inTrash => filter == 3;
  bool get filtered => pick.isNotEmpty || tool.isNotEmpty || since.isNotEmpty;
  Timer? searchDebounce, pendingImagesTimer;
  bool refreshingImages = false;

  bool get showingNewest =>
      page == 0 && filter == 0 && !filtered && search.isEmpty;
  bool get canRefreshImages =>
      showingNewest &&
      !selecting &&
      busy == null &&
      !loading &&
      searchDebounce?.isActive != true &&
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  void watchImages(bool pending) {
    if (!pending || !showingNewest) {
      pendingImagesTimer?.cancel();
      pendingImagesTimer = null;
      return;
    }
    pendingImagesTimer ??= Timer.periodic(imageProgressInterval, (_) {
      if (!refreshingImages && canRefreshImages) load(background: true);
    });
  }

  String search = '', pick = '', tool = '', since = '';
  final selection = <String, Map<String, dynamic>>{};
  final searchController = TextEditingController();
  @override
  void dispose() {
    searchDebounce?.cancel();
    pendingImagesTimer?.cancel();
    searchController.dispose();
    scroll.dispose();
    super.dispose();
  }

  void toggle(Map<String, dynamic> row) {
    if (busy != null) return;
    final id = row['id'] as String;
    if (!selection.containsKey(id) && selection.length >= 100) {
      announce(context, '每批最多 100 张');
      return;
    }
    searchDebounce?.cancel();
    if (searchController.text.trim() != search) searchController.text = search;
    setState(() {
      if (selection.remove(id) == null) selection[id] = row;
    });
  }

  Future<void> changeFilters() async {
    final toolNames = {'': '所有工具'};
    try {
      final catalog = await widget.api
          .get('/catalog')
          .timeout(const Duration(seconds: 8));
      toolNames.addEntries(
        records(
          catalog['tools'] ?? catalog['studioTools'],
        ).map((t) => MapEntry(t['id'] as String, t['name'] as String)),
      );
    } catch (_) {
      toolNames.addAll(creationToolNames);
    }
    for (final row in rows) {
      if (row['toolId'] case final String id)
        toolNames.putIfAbsent(id, () => galleryToolTitle(row));
    }
    if (!mounted) return;
    final values = await collectFields(context, '筛选记录', [
      InputSpec(
        'pick',
        '选图状态',
        initial: pick,
        choices: {'': '全部', 'pending': '待选', 'selected': '已选', 'revise': '需修改'},
      ),
      InputSpec('tool', '创作工具', initial: tool, choices: toolNames),
      InputSpec(
        'days',
        '时间',
        initial: since,
        choices: {'': '全部时间', '7': '最近 7 天', '30': '最近 30 天'},
      ),
    ]);
    if (values == null || !mounted) return;
    setState(() {
      pick = values['pick']!;
      tool = values['tool']!;
      since = values['days']!;
      selection.clear();
    });
    await load(reset: true);
  }

  String? batchReason(String op) => selection.values
      .map((row) => _denial(row, op))
      .whereType<String>()
      .firstOrNull;
  VoidCallback? batchAction(String op) =>
      busy != null || batchReason(op) != null ? null : () => batch(op);
  Future<void> batch(String op) async {
    if (busy != null || selection.isEmpty || batchReason(op) != null) return;
    final images = selection.values.toList(),
        ids = List<String>.of(selection.keys);
    setState(() => busy = '正在处理 ${images.length} 张图片');
    try {
      if (op == 'trash' || op == 'purge' || op == 'restore') {
        final changed = op == 'restore'
            ? await restoreGalleryImages(context, widget.api, ids)
            : await removeGalleryImages(
                context,
                widget.api,
                ids,
                permanent: op == 'purge',
              );
        if (changed && mounted) {
          setState(() => selection.clear());
          await load();
        }
        return;
      }
      if (op == 'material') {
        if (await addGalleryToMaterials(context, widget.api, ids) && mounted) {
          setState(() => selection.clear());
          announce(context, '已加入素材库');
        }
        return;
      }
      if (op == 'compare') {
        await compareImages(context, widget.api, images);
        if (mounted) await load();
        return;
      }
      if (op == 'download') {
        await exportImages(widget.api, images);
        return;
      }
      final Map<String, dynamic> changes;
      if (op == 'style') {
        final x = await collectFields(context, '批量归款', [
          const InputSpec('name', '款式名称'),
        ]);
        if (x == null) return;
        changes = {'styleName': x['name']};
      } else if (op == 'pick') {
        final x = await collectFields(context, '批量标记', [
          const InputSpec(
            'status',
            '选图状态',
            choices: {'selected': '已选', 'pending': '待选', 'revise': '需修改'},
          ),
        ]);
        if (x == null) return;
        changes = {'pickStatus': x['status']};
      } else {
        changes = {'favorite': true};
      }
      await widget.api.patch('/gallery/batch', {
        'itemIds': ids,
        'changes': changes,
      });
      if (mounted) {
        setState(() => selection.clear());
        await load();
      }
    } catch (e) {
      if (mounted) setState(() => problem = e.toString());
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({
    int? targetPage,
    bool reset = false,
    bool background = false,
  }) async {
    final token = ++revision;
    var requested = reset ? 0 : targetPage ?? page;
    final previousPage = page;
    if (background) {
      refreshingImages = true;
    } else {
      watchImages(false);
      setState(() {
        loading = true;
        problem = null;
        retryPage = requested;
        if (reset) {
          galleryCursor.reset();
          page = 0;
          hasNext = false;
          rows.clear();
          selection.clear();
          sinceDate = since.isEmpty
              ? null
              : DateTime.now()
                    .toUtc()
                    .subtract(Duration(days: int.parse(since)))
                    .toIso8601String();
        }
      });
    }
    final query = {
      'limit': '$recordPageSize',
      if (inTrash) 'trashed': 'true',
      if (search.isNotEmpty) 'search': search,
      if (pick.isNotEmpty) 'pickStatus': pick,
      if (tool.isNotEmpty) 'toolId': tool,
      if (sinceDate != null) 'since': sinceDate!,
      if (filter == 1) 'archived': 'true',
      if (filter == 2) 'favorite': 'true',
    };
    try {
      while (mounted && token == revision) {
        final cursor = galleryCursor.start(requested);
        if (cursor == null) {
          query.remove('cursor');
        } else {
          query['cursor'] = cursor;
        }
        final res = await widget.api.get(
          '/gallery?${Uri(queryParameters: query).query}',
        );
        if (!mounted || token != revision) return;
        if (background && !canRefreshImages) return;
        final items = (res['items'] as List).cast<Map<String, dynamic>>();
        if (items.isEmpty && requested > 0) {
          requested--;
          continue;
        }
        setState(() {
          rows
            ..clear()
            ..addAll(items);
          page = requested;
          galleryCursor.accept(page, res['nextCursor'] as String?);
          hasNext = galleryCursor.hasNext;
          retryPage = null;
        });
        watchImages(res['pendingImages'] == true);
        if ((reset || page != previousPage) && scroll.hasClients)
          scroll.jumpTo(0);
        return;
      }
    } catch (e) {
      if (!background && mounted && token == revision)
        setState(() => problem = e.toString());
    } finally {
      if (background) refreshingImages = false;
      if (!background && mounted && token == revision)
        setState(() => loading = false);
    }
  }

  Future<void> removeRow(Map<String, dynamic> row) async {
    if (busy != null) return;
    setState(() => busy = '处理中');
    try {
      final changed = await removeGalleryImages(context, widget.api, [
        row['id'] as String,
      ], permanent: inTrash);
      if (changed && mounted) await load();
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  Future<void> openImage(Map<String, dynamic> row) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => GalleryDetail(
          api: widget.api,
          row: row,
          onContinue: widget.onContinue,
        ),
      ),
    );
    if (mounted) await load();
  }

  void searchFor(String value, {bool immediately = false}) {
    searchDebounce?.cancel();
    void apply() {
      if (value.trim() == search) return;
      search = value.trim();
      load(reset: true);
    }

    if (immediately) {
      apply();
    } else {
      searchDebounce = Timer(const Duration(milliseconds: 320), apply);
    }
  }

  void clearFilters() {
    searchDebounce?.cancel();
    searchController.clear();
    search = pick = tool = since = '';
    load(reset: true);
  }

  Widget browseTools() {
    final tabs = ModuleButtons(
      minWidth: 62,
      maxColumns: 4,
      children: [
        for (final (index, label) in _filters.indexed)
          ChoiceChip(
            label: Text(label),
            selected: index == filter,
            onSelected: busy != null
                ? null
                : (_) {
                    if (filter == index) return;
                    filter = index;
                    load(reset: true);
                  },
          ),
      ],
    );
    final searchBar = Row(
      children: [
        Expanded(
          child: TextField(
            controller: searchController,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: '搜索名称或标签',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable: searchController,
                builder: (context, value, _) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: '清除搜索',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          searchController.clear();
                          searchFor('', immediately: true);
                        },
                      ),
              ),
            ),
            onChanged: searchFor,
            onSubmitted: (v) => searchFor(v, immediately: true),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: busy == null ? changeFilters : null,
          icon: Icon(filtered ? Icons.filter_alt : Icons.tune, size: 18),
          label: Text(filtered ? '已筛选' : '筛选'),
        ),
      ],
    );
    return StudioPanel(
      padding: const EdgeInsets.all(12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          if (constraints.maxWidth / scale >= 700) {
            return Row(
              children: [
                SizedBox(width: 320 * scale, child: tabs),
                const Spacer(),
                const SizedBox(width: 24),
                SizedBox(width: 304 * scale, child: searchBar),
              ],
            );
          }
          return Column(
            children: [tabs, const SizedBox(height: 12), searchBar],
          );
        },
      ),
    );
  }

  Widget selectionTools() => StudioPanel(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '退出选择',
              onPressed: busy == null ? () => setState(selection.clear) : null,
              icon: const Icon(Icons.close),
            ),
            Expanded(
              child: Text(
                '已选 ${selection.length} 张',
                style: StudioStyle.sectionTitle(context),
              ),
            ),
            TextButton(
              onPressed: busy != null
                  ? null
                  : () => setState(() {
                      for (final row in rows) {
                        if (selection.length >= 100) break;
                        selection[row['id']] = row;
                      }
                    }),
              child: const Text('全选当前页'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ModuleButtons(
          minWidth: 92,
          maxColumns: 3,
          children: [
            if (inTrash)
              OutlinedButton.icon(
                onPressed: batchAction('restore'),
                icon: const Icon(Icons.restore),
                label: const Text('还原'),
              ),
            if (selection.length >= 2 && selection.length <= 4)
              OutlinedButton.icon(
                onPressed: batchAction('compare'),
                icon: const Icon(Icons.compare),
                label: const Text('并排比较'),
              ),
            if (!inTrash)
              PopupMenuButton<String>(
                tooltip: '批量操作',
                enabled: busy == null,
                onSelected: batch,
                itemBuilder: (_) => [
                  for (final entry in _batchMenu.entries)
                    _actionItem(entry.key, entry.value, batchReason(entry.key)),
                ],
                child: const Center(child: Text('批量操作 ▾')),
              )
            else
              OutlinedButton.icon(
                onPressed: batchAction('download'),
                label: const Text('下载 ZIP'),
                icon: const Icon(Icons.file_download_outlined),
              ),
            for (final reason in {
              for (final op in [
                if (inTrash) ...['restore', 'download', 'purge'] else 'trash',
                if (selection.length >= 2 && selection.length <= 4) 'compare',
              ])
                if (batchReason(op) case final String message) message,
            })
              Text(reason),
            FilledButton.icon(
              style: galleryDeleteStyle(context),
              onPressed: batchAction(inTrash ? 'purge' : 'trash'),
              icon: const Icon(Icons.delete_outline),
              label: Text(inTrash ? '永久删除' : '移至回收站'),
            ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final gutter = StudioStyle.pageGutter(context);
    final noMatch = filtered || search.isNotEmpty;
    return CustomScrollView(
      controller: scroll,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            StudioStyle.pageInsets(context).top,
            gutter,
            0,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioPageHeading(
                  '生成记录',
                  primary: true,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.onCollection != null && !selecting)
                        PopupMenuButton<String>(
                          tooltip: '图片库',
                          constraints: const BoxConstraints(
                            minWidth: 168,
                            maxWidth: 240,
                          ),
                          icon: const GalleryFolderIcon(),
                          onSelected: widget.onCollection,
                          itemBuilder: (_) => const [
                            StudioMenuItem(
                              value: 'styles',
                              icon: Icons.checkroom,
                              iconFill: StudioStyle.lime,
                              child: Text('款式管理'),
                            ),
                            StudioMenuItem(
                              value: 'materials',
                              icon: Icons.folder_outlined,
                              iconFill: StudioStyle.lilacSoft,
                              child: Text('素材库'),
                            ),
                          ],
                        ),
                      IconButton(
                        tooltip: '刷新',
                        icon: const Icon(Icons.refresh),
                        onPressed: loading || busy != null || selecting
                            ? null
                            : () => load(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (!selecting) browseTools(),
                if (rows.isNotEmpty && !selecting)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      inTrash ? '回收站中的图片可还原或永久删除' : '点击图片查看大图，长按可批量操作',
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: StudioStyle.muted),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (selecting)
          PinnedHeaderSliver(
            child: ColoredBox(
              color: StudioStyle.canvas,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 4),
                child: selectionTools(),
              ),
            ),
          ),
        if (problem != null)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 0),
            sliver: SliverToBoxAdapter(
              child: StudioPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: StudioStyle.itemGap,
                  children: [
                    Text(problem!),
                    TextButton(
                      onPressed: loading
                          ? null
                          : () => load(targetPage: retryPage),
                      child: const Text('重新加载'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (!loading && rows.isEmpty && problem == null)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 0),
            sliver: SliverToBoxAdapter(
              child: StudioPanel(
                child: Column(
                  children: [
                    ManagementEmpty(
                      noMatch
                          ? '没有符合条件的图片'
                          : [
                              '还没有生成记录',
                              '还没有归入款式的图片',
                              '还没有收藏图片',
                              '回收站为空',
                            ][filter],
                      embedded: true,
                      icon: noMatch
                          ? Icons.search_off
                          : [
                              Icons.image_outlined,
                              Icons.checkroom,
                              Icons.favorite_border,
                              Icons.delete_outline,
                            ][filter],
                    ),
                    if (noMatch)
                      TextButton(
                        onPressed: clearFilters,
                        child: const Text('清除搜索和筛选'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 12),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              const gap = StudioStyle.groupGap;
              final width = constraints.crossAxisExtent;
              final columns = ((width + gap) / (280 + gap)).ceil();
              final tileWidth = (width - (columns - 1) * gap) / columns;
              final scaler = MediaQuery.textScalerOf(context);
              final captionHeight =
                  20 + scaler.scale(14) * 1.55 + scaler.scale(12) * 1.55;
              return SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent:
                      tileWidth / StudioStyle.thumbnailAspect + captionHeight,
                  mainAxisSpacing: gap,
                  crossAxisSpacing: gap,
                ),
                itemCount: rows.length,
                itemBuilder: (_, i) {
                  final row = rows[i];
                  return _ResultTile(
                    key: ValueKey(row['id']),
                    row: row,
                    api: widget.api,
                    selecting: selecting,
                    selected: selection.containsKey(row['id']),
                    onTap:
                        busy != null ||
                            loading ||
                            !selecting && !_allows(row, 'view')
                        ? null
                        : () => selecting ? toggle(row) : openImage(row),
                    onLongPress: busy != null || loading
                        ? null
                        : () => toggle(row),
                    onDelete:
                        inTrash &&
                            _allows(row, 'purge') &&
                            !selecting &&
                            busy == null &&
                            !loading
                        ? () => removeRow(row)
                        : null,
                  );
                },
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: Center(
            child: loading
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator.adaptive(),
                  )
                : busy != null
                ? Text(busy!)
                : RecordPager(
                    page: page,
                    hasNext: hasNext,
                    onPrevious: page > 0
                        ? () => load(targetPage: page - 1)
                        : null,
                    onNext: hasNext ? () => load(targetPage: page + 1) : null,
                  ),
          ),
        ),
      ],
    );
  }
}

String _date(dynamic date) =>
    DateTime.tryParse(date.toString())?.toLocal().toString().substring(0, 16) ??
    '';

class _GalleryVersionsDialog extends StatefulWidget {
  const _GalleryVersionsDialog({required this.api, required this.itemId});
  final StudioApi api;
  final String itemId;

  @override
  State<_GalleryVersionsDialog> createState() => _GalleryVersionsState();
}

class _GalleryVersionsState extends State<_GalleryVersionsDialog> {
  int page = 0, requested = 0;
  bool loading = true, hasNext = false;
  String? problem;
  List<Map<String, dynamic>> versions = [];
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    load(0);
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> load(int target) async {
    setState(() {
      loading = true;
      requested = target;
      problem = null;
    });
    try {
      while (mounted) {
        final response = await widget.api.get(
          '/gallery/${widget.itemId}/versions?limit=$recordPageSize&offset=${target * recordPageSize}',
        );
        if (!mounted) return;
        final items = (response['items'] as List).cast<Map<String, dynamic>>();
        if (items.isEmpty && target > 0) {
          target--;
          continue;
        }
        setState(() {
          versions = items;
          page = target;
          hasNext = response['hasMore'] == true;
        });
        if (scroll.hasClients) scroll.jumpTo(0);
        break;
      }
    } catch (error) {
      if (mounted) setState(() => problem = error.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('版本记录'),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading) const LinearProgressIndicator(),
          if (problem != null) ...[
            Text(problem!),
            TextButton(
              onPressed: () => load(requested),
              child: const Text('重新加载'),
            ),
          ],
          if (versions.isNotEmpty)
            Flexible(
              child: SingleChildScrollView(
                controller: scroll,
                child: Column(
                  children: [
                    for (final version in versions)
                      StudioListRow(
                        child: ListTile(
                          title: Text(version['label'] as String),
                          subtitle: Text(_date(version['createdAt'])),
                          trailing: Icon(
                            version['id'] == widget.itemId
                                ? Icons.check
                                : Icons.chevron_right,
                          ),
                          onTap: loading
                              ? null
                              : () => Navigator.pop(context, version),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (!loading && problem == null && versions.isEmpty)
            const Text('暂无版本记录'),
          RecordPager(
            page: page,
            hasNext: hasNext,
            busy: loading,
            onPrevious: () => load(page - 1),
            onNext: () => load(page + 1),
          ),
        ],
      ),
    ),
    actions: [
      DialogButtons(
        children: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    ],
  );
}

class _ResultTile extends StatefulWidget {
  final Map<String, dynamic> row;
  final StudioApi api;
  final VoidCallback? onTap, onLongPress, onDelete;
  final bool selecting, selected;
  const _ResultTile({
    super.key,
    required this.row,
    required this.api,
    required this.onTap,
    required this.onLongPress,
    required this.onDelete,
    required this.selecting,
    required this.selected,
  });
  @override
  State<_ResultTile> createState() => _ResultTileState();
}

class _ResultTileState extends State<_ResultTile> {
  late final Future<Uint8List> photo = widget.api.bytes(
    '/gallery/${widget.row["id"]}/preview',
  );
  @override
  Widget build(BuildContext context) => Card(
    color: widget.selected
        ? Color.alphaBlend(
            StudioStyle.lime.withValues(alpha: .20),
            StudioStyle.surface,
          )
        : null,
    clipBehavior: Clip.antiAlias,
    margin: EdgeInsets.zero,
    child: Stack(
      fit: StackFit.expand,
      children: [
        CallbackShortcuts(
          bindings: {
            if (widget.onLongPress != null)
              const SingleActivator(LogicalKeyboardKey.enter, shift: true):
                  widget.onLongPress!,
          },
          child: Semantics(
            container: true,
            button: true,
            selected: widget.selecting ? widget.selected : null,
            child: InkWell(
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              onSecondaryTap: widget.onLongPress,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StudioThumbnail(bytes: photo),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                galleryToolTitle(widget.row),
                                style: Theme.of(context).textTheme.titleSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (widget.row['favorite'] == true)
                              const Icon(
                                Icons.favorite,
                                size: 16,
                                color: _favoriteRed,
                                semanticLabel: '已收藏',
                              ),
                          ],
                        ),
                        Text(
                          widget.row['styleName'] ??
                              _date(widget.row['createdAt']),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: StudioStyle.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.selecting)
          Positioned(
            left: 8,
            top: 8,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.selected
                        ? StudioStyle.lime
                        : StudioStyle.surface,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    widget.selected
                        ? Icons.check_rounded
                        : Icons.radio_button_unchecked,
                    color: StudioStyle.ink,
                  ),
                ),
              ),
            ),
          ),
        if (widget.onDelete != null)
          Positioned(
            right: 6,
            top: 6,
            child: Material(
              color: StudioStyle.surface,
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: '永久删除',
                onPressed: widget.onDelete,
                icon: Icon(
                  Icons.delete_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class GalleryDetail extends StatefulWidget {
  final StudioApi api;
  final Map<String, dynamic> row;
  final ValueChanged<PickedFileData> onContinue;
  final WorkCatalog? catalog;
  const GalleryDetail({
    super.key,
    required this.api,
    required this.row,
    required this.onContinue,
    this.catalog,
  });
  @override
  State<GalleryDetail> createState() => _GalleryDetailState();
}

enum _RepeatView {
  original('原图', 1, 1),
  grid('四方平铺', 3, 3),
  horizontal('横向平铺', 2, 1),
  vertical('纵向平铺', 1, 2);

  const _RepeatView(this.label, this.columns, this.rows);
  final String label;
  final int columns, rows;
}

class _RepeatPreview extends StatelessWidget {
  const _RepeatPreview({required this.bytes, required this.view});
  final Uint8List bytes;
  final _RepeatView view;

  @override
  Widget build(BuildContext context) {
    final tile = ResizeImage(
      MemoryImage(bytes),
      width: 512,
      height: 512,
      policy: ResizeImagePolicy.fit,
    );
    // Every cell paints the same downsampled image. The original bytes also
    // remain available for the full-size viewer and exact download.
    return InteractiveViewer(
      key: ValueKey(view),
      maxScale: 4,
      child: Center(
        child: FittedBox(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var y = 0; y < view.rows; y++)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var x = 0; x < view.columns; x++)
                      Image(
                        key: ValueKey(('repeat-cell', x, y)),
                        image: tile,
                        width: 150,
                        frameBuilder: (_, child, frame, _) => frame == null
                            ? const SizedBox.square(dimension: 150)
                            : child,
                        excludeFromSemantics: x != 0 || y != 0,
                        semanticLabel: '纹样单元',
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GalleryDetailState extends State<GalleryDetail> {
  late Map<String, dynamic> row = Map.of(widget.row);
  String get path => '/gallery/${row["id"]}';
  late Future<Uint8List> photo = widget.api.bytes('$path/content');
  bool busy = false, changed = false;
  _RepeatView repeatView = _RepeatView.original;
  WorkCatalog? directory;
  Future<WorkCatalog>? readingDirectory;
  Future<WorkCatalog> resultDirectory() async {
    final existing = widget.catalog ?? directory;
    if (existing != null) return existing;
    return readingDirectory ??= loadDirectory().whenComplete(
      () => readingDirectory = null,
    );
  }

  Future<WorkCatalog> loadDirectory() async {
    final catalog = await WorkCatalog.load(widget.api);
    if (mounted) setState(() => directory = catalog);
    return catalog;
  }

  @override
  void initState() {
    super.initState();
    if (widget.catalog == null && row['trashed'] != true) {
      resultDirectory().ignore();
    }
  }

  ResultRecommendation? get recommendation {
    final suggested = recommendedResultUse(row['toolId']);
    final available = widget.catalog ?? directory;
    if (suggested == null ||
        available == null ||
        !available.tools.any((t) => t['id'] == suggested.destination.tool)) {
      return null;
    }
    return suggested;
  }

  Future<void> action(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(Map<String, dynamic> updates) async {
    final res = await widget.api.patch(path, updates);
    if (mounted)
      setState(() {
        row = Map<String, dynamic>.from(res);
        changed = true;
      });
  }

  Future<void> archive() async {
    var name = row['styleName']?.toString() ?? '';
    final answer = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('归入款式'),
        content: Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.only(top: StudioStyle.groupGap),
            child: TextFormField(
              initialValue: name,
              autofocus: true,
              maxLength: 80,
              onChanged: (s) => name = s,
              decoration: const InputDecoration(labelText: '款式名称'),
            ),
          ),
        ),
        actions: [
          DialogButtons(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, name.trim()),
                child: const Text('保存'),
              ),
            ],
          ),
        ],
      ),
    );
    if (answer != null)
      await edit({'styleName': answer.isEmpty ? null : answer});
  }

  Future<void> versions() async {
    final answer = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) =>
          _GalleryVersionsDialog(api: widget.api, itemId: row['id'] as String),
    );
    if (answer != null && mounted)
      setState(() {
        row = answer;
        photo = widget.api.bytes('$path/content');
      });
  }

  Future<void> metadata() async {
    final data = await collectFields(context, '图片资料', [
      InputSpec('name', '图片名', initial: row['label']),
      InputSpec(
        'tags',
        '标签（以逗号分隔）',
        optional: true,
        initial: (row['tags'] as List? ?? []).join('，'),
      ),
      InputSpec(
        'pick',
        '选图状态',
        initial: row['pickStatus'] ?? 'pending',
        choices: {'pending': '待选', 'selected': '已选', 'revise': '需修改'},
      ),
    ]);
    if (data == null) return;
    await edit({
      'label': data['name'],
      'tags': data['tags']!
          .split(RegExp('[,，]'))
          .map((x) => x.trim())
          .where((x) => x.isNotEmpty)
          .toSet()
          .toList(),
      'pickStatus': data['pick'],
    });
  }

  Future<void> previewAction(String operation) async {
    final pixels = await photo;
    if (!mounted) return;
    if (operation == 'material') {
      if (await addGalleryToMaterials(context, widget.api, [row['id']]) &&
          mounted)
        announce(context, '已加入素材库');
      return;
    }
    if (operation == 'adjust') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (c) => GalleryAdjust(
            api: widget.api,
            label: row['label'],
            bytes: pixels,
          ),
        ),
      );
      return;
    }
    final job = await previewJob(context, widget.api, row, pixels, operation);
    if (job != null && mounted) {
      changed = true;
      announce(context, '任务已提交，完成后可在生成记录中查看');
    }
  }

  Future<void> removeImage() async {
    final changed = await removeGalleryImages(context, widget.api, [
      row['id'] as String,
    ], permanent: row['trashed'] == true);
    if (changed && mounted) Navigator.pop(context, true);
  }

  Future<void> restoreImage() async {
    if (await restoreGalleryImages(context, widget.api, [
          row['id'] as String,
        ]) &&
        mounted) {
      Navigator.pop(context, true);
    }
  }

  Future<void> menuAction(String operation) async {
    switch (operation) {
      case 'continue':
        return continueEditing();
      case 'style':
        return archive();
      case 'metadata':
        return metadata();
      case 'history':
        return versions();
      case 'download':
        final data = await photo;
        await FileSaver.instance.saveAs(
          name: '织序-${row["id"]}',
          fileExtension: ext,
          bytes: data,
          mimeType: MimeType.custom,
          customMimeType: row['mime'],
        );
        return;
      default:
        return previewAction(operation);
    }
  }

  Future<void> continueEditing([ResultDestination? destination]) async {
    if (destination == null) {
      final catalog = await resultDirectory();
      if (!mounted) return;
      destination = await selectResultDestination(context, catalog);
      if (destination == null || !mounted) return;
    }
    final bytes = await photo;
    if (!mounted) return;
    final file = RoutedResult(
      '${row["label"]}.$ext',
      bytes,
      row['mime'],
      galleryId: row['id'],
      destination: destination,
      sourcePage: row['workInstanceId'],
      sourceJob: row['jobId'],
    );
    Navigator.pop(context, changed);
    widget.onContinue(file);
  }

  String get ext =>
      {'image/jpeg': 'jpg', 'image/webp': 'webp'}[row['mime']] ?? 'png';

  Widget resultImage(Uint8List bytes) {
    final original = InteractiveViewer(
      minScale: 1,
      maxScale: 6,
      child: Image.memory(bytes, fit: BoxFit.contain),
    );
    if (row['repeatType'] == null && row['toolId'] != 'seamless-repeat') {
      return original;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            StudioStyle.pageGutter(context),
            StudioStyle.itemGap,
            StudioStyle.pageGutter(context),
            StudioStyle.itemGap,
          ),
          child: StudioSelect<_RepeatView>.row(
            label: '接缝预览',
            initialValue: repeatView,
            items: [
              for (final view in _RepeatView.values)
                DropdownMenuItem(value: view, child: Text(view.label)),
            ],
            onChanged: (view) {
              if (view != null) setState(() => repeatView = view);
            },
          ),
        ),
        Expanded(
          child: repeatView == _RepeatView.original
              ? original
              : _RepeatPreview(bytes: bytes, view: repeatView),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(onPressed: () => Navigator.pop(context, changed)),
      title: Text(
        galleryToolTitle(row),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actionsPadding: const EdgeInsetsDirectional.only(end: 16),
      actions: [
        if (row['trashed'] != true)
          IconButton(
            tooltip:
                _denial(row, 'favorite') ??
                (row['favorite'] == true ? '取消收藏' : '收藏'),
            onPressed: busy || !_allows(row, 'favorite')
                ? null
                : () =>
                      action(() => edit({'favorite': row['favorite'] != true})),
            icon: Icon(
              row['favorite'] == true ? Icons.favorite : Icons.favorite_border,
              color: row['favorite'] == true ? _favoriteRed : null,
            ),
          ),
        IconButton.filled(
          style: galleryDeleteStyle(context),
          tooltip:
              _denial(row, row['trashed'] == true ? 'purge' : 'trash') ??
              (row['trashed'] == true ? '永久删除' : '移至回收站'),
          onPressed:
              busy || !_allows(row, row['trashed'] == true ? 'purge' : 'trash')
              ? null
              : () => action(removeImage),
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: FutureBuilder<Uint8List>(
          future: photo,
          builder: (_, s) => s.hasData
              ? resultImage(s.data!)
              : s.hasError
              ? TextButton(
                  onPressed: () =>
                      setState(() => photo = widget.api.bytes('$path/content')),
                  child: const Text('图片读取失败 · 重试'),
                )
              : const CircularProgressIndicator.adaptive(),
        ),
      ),
    ),
    bottomNavigationBar: Material(
      color: StudioStyle.surface,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .48,
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: StudioStyle.pageGutter(context),
              vertical: 12,
            ),
            child: Column(
              children: [
                if (row['imageSpec'] case final Map spec)
                  ImageSpecCaption(spec),
                if (row['styleName'] != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      row['styleName'],
                      style: StudioStyle.sectionTitle(context),
                    ),
                  ),
                ModuleButtons(
                  minWidth: 96,
                  maxColumns: 3,
                  children: [
                    if (row['trashed'] == true) ...[
                      FilledButton.icon(
                        onPressed: busy || !_allows(row, 'restore')
                            ? null
                            : () => action(restoreImage),
                        icon: const Icon(Icons.restore),
                        label: const Text('还原图片'),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy || !_allows(row, 'download')
                            ? null
                            : () => action(() => menuAction('download')),
                        icon: const Icon(Icons.file_download_outlined),
                        label: const Text('导出图片'),
                      ),
                    ] else ...[
                      if (recommendation case final next?)
                        FilledButton.icon(
                          onPressed: busy || !_allows(row, 'continue')
                              ? null
                              : () => action(
                                  () => continueEditing(next.destination),
                                ),
                          icon: const Icon(Icons.arrow_forward),
                          label: Text(next.label),
                        ),
                      PopupMenuButton<String>(
                        tooltip: '更多图片操作',
                        enabled: !busy,
                        onSelected: (v) => action(() => menuAction(v)),
                        itemBuilder: (_) => [
                          if ((widget.catalog ?? directory)?.tools.isNotEmpty ??
                              true)
                            _actionItem(
                              'continue',
                              '更多用途',
                              _denial(row, 'continue'),
                            ),
                          for (final entry in _singleMenu.entries)
                            _actionItem(
                              entry.key,
                              entry.value,
                              _denial(row, entry.key),
                            ),
                        ],
                        icon: const Icon(Icons.more_horiz),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
