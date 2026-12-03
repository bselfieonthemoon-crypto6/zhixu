import '../creation_tool_names.dart';
import '../gallery.dart' show GalleryDetail;
import 'favorite_tools.dart';
import 'tool_directory.dart' show directoryToolIcon;
import 'package:flutter/services.dart' show Uint8List;
import 'package:material_ui/material_ui.dart';
import '../studio_theme.dart';
import '../studio_thumbnail.dart';
import '../studio_api.dart';
import '../module_buttons.dart';

import 'draft.dart' show WorkCatalog;

typedef OverviewDraft = ({
  int editedAt,
  String id,
  String title,
  String tool,
  String toolId,
  Uint8List? preview,
});

class WorkspaceOverview extends StatelessWidget {
  final StudioApi? api;
  final ValueChanged<String>? onNavigate;
  final List<OverviewDraft> drafts;
  final bool signedIn, unavailable;
  final VoidCallback? onNew, onPages, onRetry;
  final FavoriteTools favorites;
  final Future<WorkCatalog> catalog;
  final Map<String, IconData> icons;
  final VoidCallback onManage;
  final ValueChanged<PickedFileData> onContinue;
  final ValueChanged<String> onResume, onTool;
  const WorkspaceOverview({
    super.key,
    this.api,
    this.onNavigate,
    required this.drafts,
    required this.signedIn,
    required this.unavailable,
    this.onRetry,
    required this.onNew,
    required this.onPages,
    required this.favorites,
    required this.catalog,
    required this.icons,
    required this.onManage,
    required this.onContinue,
    required this.onResume,
    required this.onTool,
  });

  Widget heading(
    BuildContext context,
    String title,
    String link,
    VoidCallback? callback,
  ) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 40),
    child: Row(
      children: [
        Expanded(child: Text(title, style: StudioStyle.sectionTitle(context))),
        if (callback != null)
          TextButton(
            onPressed: callback,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(link),
                const SizedBox(width: 3),
                const Icon(Icons.chevron_right, size: 16),
              ],
            ),
          ),
      ],
    ),
  );

  Widget recent(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading(context, '最近创作', '全部工作页', onPages),
      const SizedBox(height: 8),
      for (final draft in drafts.skip(1))
        StudioListRow(
          child: ListTile(
            minTileHeight: 76,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 56 * StudioStyle.thumbnailAspect,
                height: 56,
                color: StudioStyle.lilacSoft,
                child: draft.preview == null
                    ? const Icon(
                        Icons.layers_outlined,
                        size: 21,
                        color: StudioStyle.ink,
                      )
                    : Image.memory(
                        draft.preview!,
                        fit: StudioStyle.thumbnailFit,
                        cacheWidth: 112,
                        excludeFromSemantics: true,
                      ),
              ),
            ),
            title: Text(
              draft.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: draft.title == draft.tool || draft.tool.isEmpty
                ? null
                : Text(draft.tool),
            trailing: const Icon(Icons.north_east, size: 16),
            onTap: onNew == null ? null : () => onResume(draft.id),
          ),
        ),
    ],
  );

  Widget tools(BuildContext context) => ListenableBuilder(
    listenable: favorites,
    builder: (_, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading(context, '常用工具', '管理', favorites.ids.isEmpty ? null : onManage),
        const SizedBox(height: 8),
        if (!favorites.ready && favorites.error != null)
          StudioPanel(
            child: TextButton(
              onPressed: favorites.load,
              child: const Text('常用工具读取失败 · 重试'),
            ),
          )
        else if (!favorites.ready)
          const StudioPanel(child: LinearProgressIndicator())
        else if (favorites.ids.isEmpty)
          StudioPanel(
            child: Row(
              children: [
                const Icon(Icons.star_border_rounded, color: StudioStyle.muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '把常用的创作工具放在这里。',
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: StudioStyle.muted),
                  ),
                ),
                TextButton(onPressed: onManage, child: const Text('选择工具')),
              ],
            ),
          )
        else
          FutureBuilder<WorkCatalog>(
            future: catalog,
            builder: (_, snap) {
              if (!snap.hasData) return const LinearProgressIndicator();
              final ids = favorites.ids.map(snap.data!.directoryId).toSet();
              final entries = snap.data!.directoryTools.where(
                (tool) => ids.contains(tool['id']),
              );
              if (entries.isEmpty) {
                return StudioPanel(
                  child: TextButton(
                    onPressed: onManage,
                    child: const Text('选择常用工具'),
                  ),
                );
              }
              return ModuleButtons(
                height: 66,
                minWidth: 128,
                maxColumns: 3,
                reserveColumns: true,
                children: [
                  for (final tool in entries)
                    OutlinedButton(
                      key: ValueKey('home-tool-${tool['id']}'),
                      style: StudioStyle.shortcutButton.copyWith(
                        foregroundBuilder: (_, _, child) => child!,
                      ),
                      onPressed: onNew == null
                          ? null
                          : () => onTool(tool['id'] as String),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(directoryToolIcon(tool, icons), size: 18),
                          const SizedBox(height: 4),
                          Text(
                            tool['name'],
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final compact = bounds.maxWidth < 760;
      return SingleChildScrollView(
        key: const PageStorageKey('studio-overview'),
        padding: StudioStyle.pageInsets(context),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1220),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const StudioPageHeading('工作概览', primary: true),
                const SizedBox(height: 16),
                _StartProject(
                  onNew: onNew,
                  draft: drafts.firstOrNull,
                  onResume: onNew == null ? null : onResume,
                ),
                const SizedBox(height: 20),
                if (drafts.length <= 1) ...[
                  tools(context),
                  if (unavailable)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: TextButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh),
                        label: const Text('工作页读取失败，点击重试'),
                      ),
                    ),
                ] else if (compact) ...[
                  recent(context),
                  const SizedBox(height: 16),
                  tools(context),
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: recent(context)),
                      const SizedBox(width: 24),
                      Expanded(child: tools(context)),
                    ],
                  ),
                const SizedBox(height: 24),
                if (signedIn && api != null && onNavigate != null)
                  _RecentResults(
                    api: api!,
                    navigate: onNavigate!,
                    onContinue: onContinue,
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _StartProject extends StatelessWidget {
  const _StartProject({
    required this.onNew,
    required this.draft,
    required this.onResume,
  });
  final VoidCallback? onNew;
  final OverviewDraft? draft;
  final ValueChanged<String>? onResume;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final small = bounds.maxWidth < 600;
      final inset = small ? 16.0 : 32.0;
      // Reserve room for stacked actions when the left column is narrow.
      final cardHeight = bounds.maxWidth < 420
          ? 232.0
          : small
          ? 184.0
          : 250.0;
      if (draft == null) {
        return SizedBox(
          height: cardHeight,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(StudioStyle.panelRadius),
              ),
            ),
            onPressed: onNew,
            icon: const Icon(Icons.add),
            label: const Text('新建创作'),
          ),
        );
      }
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(StudioStyle.panelRadius),
          color: StudioStyle.navDark,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(StudioStyle.panelRadius),
          child: Stack(
            children: [
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FractionallySizedBox(
                    widthFactor: small ? .38 : .50,
                    heightFactor: 1,
                    child: ColoredBox(
                      color: StudioStyle.lilac,
                      child: draft?.preview == null
                          ? null
                          : Image.memory(
                              draft!.preview!,
                              fit: StudioStyle.thumbnailFit,
                              cacheWidth: 480,
                              excludeFromSemantics: true,
                            ),
                    ),
                  ),
                ),
              ),
              FractionallySizedBox(
                widthFactor: small ? .62 : .50,
                child: Padding(
                  padding: EdgeInsets.all(inset),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: cardHeight - 2 * inset,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '继续上次创作',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(color: StudioStyle.onDark),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          draft!.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: StudioStyle.onDarkMuted),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            FilledButton.icon(
                              onPressed: onResume == null
                                  ? null
                                  : () => onResume!(draft!.id),
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
                              ),
                              label: const Text('继续编辑'),
                            ),
                            TextButton(
                              onPressed: onNew,
                              style: TextButton.styleFrom(
                                foregroundColor: StudioStyle.onDark,
                              ),
                              child: const Text('新建创作'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _RecentResults extends StatefulWidget {
  const _RecentResults({
    required this.api,
    required this.navigate,
    required this.onContinue,
  });
  final StudioApi api;
  final ValueChanged<String> navigate;
  final ValueChanged<PickedFileData> onContinue;
  @override
  State<_RecentResults> createState() => _RecentResultsState();
}

class _RecentResultsState extends State<_RecentResults> {
  late Future<dynamic> data = widget.api.get('/studio-overview');
  void refresh() => setState(() {
    data = widget.api.get('/studio-overview');
  });
  Future<void> preview(Map image) async {
    try {
      final row = await widget.api.get('/gallery/${image['id']}/summary');
      if (!mounted) return;
      final changed = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => GalleryDetail(
            api: widget.api,
            row: row,
            onContinue: widget.onContinue,
          ),
        ),
      );
      if (mounted && changed == true) refresh();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('图片暂时无法打开，请刷新后重试。')));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: data,
    builder: (c, s) {
      final counts = s.data as Map?;
      final recent = counts?['recent'] as List? ?? [];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('最近生成', style: StudioStyle.sectionTitle(c))),
              if (s.hasError)
                IconButton(
                  tooltip: '重新读取最近生成',
                  onPressed: refresh,
                  icon: const Icon(Icons.refresh),
                ),
              TextButton(
                onPressed: () => widget.navigate('records'),
                child: const Text('全部记录'),
              ),
            ],
          ),
          if (s.hasError) const Text('最近生成暂时无法读取'),
          if (s.connectionState == ConnectionState.waiting && counts == null)
            const LinearProgressIndicator(),
          if (recent.isEmpty && counts != null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('还没有生成记录'),
            ),
          if (recent.isNotEmpty)
            LayoutBuilder(
              builder: (_, bounds) {
                final n = bounds.maxWidth < 550 ? 2 : 4;
                final width = (bounds.maxWidth - (n - 1) * 8) / n;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in recent)
                      SizedBox(
                        width: width,
                        child: _RecentResult(
                          key: ValueKey(item['id']),
                          api: widget.api,
                          row: item,
                          onTap: () => preview(item),
                        ),
                      ),
                  ],
                );
              },
            ),
          const SizedBox(height: 16),
        ],
      );
    },
  );
}

class _RecentResult extends StatelessWidget {
  const _RecentResult({
    super.key,
    required this.api,
    required this.row,
    required this.onTap,
  });
  final StudioApi api;
  final Map row;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CloudResultThumbnail(
            api: api,
            id: row['id'],
            cacheWidth: 360,
            loading: const Icon(Icons.image_outlined),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              galleryToolTitle(row),
              style: Theme.of(context).textTheme.titleSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
}
