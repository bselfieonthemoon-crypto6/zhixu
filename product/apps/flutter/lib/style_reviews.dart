import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:uuid/uuid.dart';
import 'account_controls.dart' show collectFields, InputSpec, announce;
import 'customer_review.dart';
import 'record_pager.dart';
import 'studio_api.dart';
import 'studio_theme.dart';
import 'workbench/draft.dart' show Json, records;

const _linkDuration = InputSpec(
  'days',
  '链接有效期',
  initial: '7',
  choices: {'1': '1 天', '7': '7 天', '30': '30 天'},
);

Future<Json?> _saveReview(
  BuildContext c,
  StudioApi api,
  List<String> ids,
  String? winner,
  String name, {
  String keep = '',
}) async {
  final fields = await collectFields(c, winner == null ? '创建客户选款' : '定为主方案', [
    InputSpec('name', '款式名称', initial: name),
    InputSpec(
      'keep',
      '继续创作时要保留的细节（选填）',
      initial: keep,
      optional: true,
      multiline: true,
    ),
    if (winner == null) _linkDuration,
  ], submit: winner == null ? '创建选款链接' : '保存主方案');
  if (fields == null) return null;
  if (fields['keep']!.trim().length > 600)
    throw const FormatException('保留要求最多 600 字');
  final result = await api.post('/style-reviews', {
    'requestId': const Uuid().v4(),
    'name': fields['name']!.trim(),
    'keep': fields['keep']!.trim(),
    'candidates': ids,
    'winner': winner,
  });
  return {
    ...Map<String, dynamic>.from(result),
    if (fields['days'] != null) 'linkDays': int.parse(fields['days']!),
    'name': fields['name']!.trim(),
    'candidates': ids,
    'keep_text': fields['keep']!.trim(),
    'winner': winner,
  };
}

class StyleComparisonPage extends StatefulWidget {
  const StyleComparisonPage(this.api, this.rows, {super.key});
  final StudioApi api;
  final List<Json> rows;
  @override
  State<StyleComparisonPage> createState() => _ComparisonState();
}

class _ComparisonState extends State<StyleComparisonPage> {
  final zoom = TransformationController();
  late final sources = [
    for (final r in widget.rows)
      widget.api.bytes('/gallery/${r['id']}/content'),
  ];
  late final differences = [
    for (final row in widget.rows)
      Map<String, String>.from(row['comparisonSettings'] ?? const {}),
  ];
  late final differentFields = differences
      .expand((settings) => settings.keys)
      .toSet()
      .where(
        (field) =>
            differences
                .map((settings) => settings[field])
                .nonNulls
                .toSet()
                .length >
            1,
      )
      .toList();
  Json? savedVersion;
  bool busy = false;
  @override
  void dispose() {
    zoom.dispose();
    super.dispose();
  }

  Future<void> save(String? winner) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result =
          (winner == null ? savedVersion : null) ??
          await _saveReview(
            context,
            widget.api,
            widget.rows.map((r) => r['id'] as String).toList(),
            winner,
            widget.rows
                    .map((r) => r['styleName'])
                    .whereType<String>()
                    .firstOrNull ??
                '',
          );
      if (!mounted || result == null) return;
      savedVersion = result;
      if (winner != null) {
        announce(context, '已保存至「${result['name']}」的主方案');
        return;
      }
      final days = result.remove('linkDays');
      if (days != null) {
        try {
          await widget.api.post('/style-reviews/${result['id']}/links', {
            'days': days,
          });
        } catch (_) {
          if (!mounted) return;
          announce(context, '选款版本已保存。请核对有效链接，如列表为空，可重新创建。');
        }
        if (!mounted) return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _FeedbackPage(widget.api, result, result['name']),
        ),
      );
    } catch (e) {
      if (mounted) announce(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      title: Text('并排比较 · ${widget.rows.length} 张'),
      actions: [
        IconButton(
          tooltip: '复位视图',
          onPressed: () => zoom.value = Matrix4.identity(),
          icon: const Icon(Icons.center_focus_strong),
        ),
      ],
    ),
    body: ListView(
      padding: StudioStyle.pageInsets(c),
      children: [
        const Text('放大或拖动任一图片，同步查看各方案的细节。'),
        if (differentFields.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('设置差异 · ${differentFields.join('、')}'),
        ],
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (c, b) {
            final columns = b.maxWidth < 740 ? 2 : widget.rows.length;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final (i, r) in widget.rows.indexed)
                  SizedBox(
                    width: (b.maxWidth - 12 * (columns - 1)) / columns,
                    child: StudioPanel(
                      child: Column(
                        children: [
                          AspectRatio(
                            aspectRatio: 3 / 4,
                            child: FutureBuilder<Uint8List>(
                              future: sources[i],
                              builder: (_, s) => s.hasData
                                  ? InteractiveViewer(
                                      transformationController: zoom,
                                      maxScale: 7,
                                      child: SizedBox.expand(
                                        child: Image.memory(
                                          s.data!,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    )
                                  : Center(
                                      child: s.hasError
                                          ? IconButton(
                                              tooltip: '重新加载方案 ${i + 1}',
                                              icon: const Icon(Icons.refresh),
                                              onPressed: () => setState(() {
                                                sources[i] = widget.api.bytes(
                                                  '/gallery/${r['id']}/content',
                                                );
                                              }),
                                            )
                                          : const CircularProgressIndicator.adaptive(),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '方案 ${i + 1} · ${r['label']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (differentFields.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 4,
                                children: [
                                  for (final field in differentFields)
                                    Text(
                                      '$field  ${differences[i][field] ?? '无记录'}',
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(c).textTheme.bodySmall,
                                    ),
                                ],
                              ),
                            ),
                          TextButton(
                            onPressed: busy ? null : () => save(r['id']),
                            child: const Text('定为主方案'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: busy ? null : () => save(null),
          icon: const Icon(Icons.ios_share),
          label: const Text('发给客户选款'),
        ),
      ],
    ),
  );
}

class StyleReviewPanel extends StatefulWidget {
  const StyleReviewPanel(
    this.api,
    this.id,
    this.name, {
    this.onCompare,
    super.key,
  });
  final StudioApi api;
  final String id, name;
  final Future<void> Function()? onCompare;
  @override
  State<StyleReviewPanel> createState() => _PanelState();
}

class _PanelState extends State<StyleReviewPanel> {
  late Future<dynamic> data = load();
  bool busy = false;
  Future<dynamic> load() => widget.api.get('/collections/${widget.id}/reviews');
  Future<void> open() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _HistoryPage(widget.api, widget.id, widget.name),
      ),
    );
    if (mounted) setState(() => data = load());
  }

  Future<void> use(Json main) async {
    setState(() => busy = true);
    try {
      final id = main['winner'];
      final bytes = await widget.api.bytes('/gallery/$id/content');
      if (mounted)
        Navigator.pop(
          context,
          PickedFileData(
            '${widget.name} V${main['version']}',
            bytes,
            lookupMimeType('', headerBytes: bytes) ?? 'image/png',
            galleryId: id,
            preserveDetails: main['keep_text'],
          ),
        );
    } catch (e) {
      if (mounted) announce(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => FutureBuilder(
    future: data,
    builder: (c, s) {
      if (s.hasError)
        return TextButton(
          onPressed: () => setState(() => data = load()),
          child: const Text('选款记录加载失败 · 重试'),
        );
      final main = s.data?['main'] as Json?;
      final history = records(s.data?['items']).isNotEmpty;
      if (!history && widget.onCompare == null) return const SizedBox.shrink();
      return StudioPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (main != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(
                  width: 52,
                  child: ClipRect(
                    child: ReviewImage(
                      widget.api,
                      '/gallery/${main['winner']}/preview',
                    ),
                  ),
                ),
                title: Text('当前主方案 · V${main['version']}'),
                subtitle: (main['keep_text'] as String).isEmpty
                    ? null
                    : Text(main['keep_text']),
              ),
            if (main != null)
              FilledButton(
                onPressed: busy ? null : () => use(main),
                child: const Text('从主方案继续创作'),
              ),
            if (widget.onCompare != null)
              TextButton.icon(
                onPressed: () async {
                  await widget.onCompare!();
                  if (mounted) setState(() => data = load());
                },
                icon: const Icon(Icons.compare),
                label: const Text('对比选款'),
              ),
            if (history)
              TextButton(onPressed: open, child: const Text('版本与客户选款')),
          ],
        ),
      );
    },
  );
}

class _HistoryPage extends StatefulWidget {
  const _HistoryPage(this.api, this.id, this.name);
  final StudioApi api;
  final String id, name;
  @override
  State<_HistoryPage> createState() => _HistoryState();
}

class _HistoryState extends State<_HistoryPage> {
  int page = 1;
  late Future<dynamic> data = load();
  Future<dynamic> load() =>
      widget.api.get('/collections/${widget.id}/reviews?page=$page');
  void change(int p) => setState(() {
    page = p;
    data = load();
  });
  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: Text('${widget.name} · 选款版本')),
    body: FutureBuilder(
      future: data,
      builder: (c, s) {
        if (s.hasError)
          return Center(
            child: TextButton(
              onPressed: () => change(page),
              child: Text('${s.error} · 重试'),
            ),
          );
        if (!s.hasData)
          return const Center(child: CircularProgressIndicator.adaptive());
        return ListView(
          padding: StudioStyle.pageInsets(c),
          children: [
            for (final r in records(s.data['items']))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: StudioPanel(
                  child: ListTile(
                    title: Text(
                      'V${r['version']} · ${r['winner'] == null ? '待选款' : '已定版'}',
                    ),
                    subtitle: Text(
                      '${r['candidates'].length} 张候选图 · ${r['replies']} 条客户反馈',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await Navigator.push(
                        c,
                        MaterialPageRoute(
                          builder: (_) =>
                              _FeedbackPage(widget.api, r, widget.name),
                        ),
                      );
                      if (mounted) change(page);
                    },
                  ),
                ),
              ),
            RecordPager(
              page: page - 1,
              hasNext: s.data['hasNext'] == true,
              busy: s.connectionState != ConnectionState.done,
              onPrevious: () => change(page - 1),
              onNext: () => change(page + 1),
            ),
          ],
        );
      },
    ),
  );
}

class _FeedbackPage extends StatefulWidget {
  const _FeedbackPage(this.api, this.review, this.name);
  final StudioApi api;
  final Json review;
  final String name;
  @override
  State<_FeedbackPage> createState() => _FeedbackState();
}

class _FeedbackState extends State<_FeedbackPage> {
  int page = 1;
  bool busy = false;
  late Future<dynamic> data = load();
  String get path => '/style-reviews/${widget.review['id']}';
  Future<dynamic> load() => widget.api.get('$path/feedback?page=$page');
  void change(int p) => setState(() {
    page = p;
    data = load();
  });
  Future<void> action(Future<void> Function() op) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await op();
      if (mounted) change(page);
    } catch (e) {
      if (mounted) announce(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> createLink() async {
    final fields = await collectFields(context, '发给客户选款', [
      _linkDuration,
    ], submit: '创建链接');
    if (fields != null)
      await widget.api.post('$path/links', {
        'days': int.parse(fields['days']!),
      });
  }

  Future<void> copy(Json link, String? site) async {
    final base = site != null && site.isNotEmpty
        ? Uri.parse(site)
        : kIsWeb
        ? Uri.base
        : null;
    if (base == null) throw const FormatException('请先在后台配置用户端公网地址');
    final url = base
        .replace(queryParameters: {}, fragment: 'review/${link['token']}')
        .toString()
        .replaceFirst('?#', '#');
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) announce(context, '已复制选款链接');
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      title: const Text('客户选款与反馈'),
      actions: [
        IconButton(
          tooltip: '刷新',
          onPressed: () => change(page),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder(
      future: data,
      builder: (c, s) {
        if (s.hasError)
          return Center(
            child: TextButton(
              onPressed: () => change(page),
              child: Text('${s.error} · 重试'),
            ),
          );
        if (!s.hasData)
          return const Center(child: CircularProgressIndicator.adaptive());
        final ids = List<String>.from(widget.review['candidates']),
            replies = records(s.data['items']);
        return ListView(
          padding: StudioStyle.pageInsets(c),
          children: [
            Text(widget.name, style: Theme.of(c).textTheme.titleLarge),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, id) in ids.indexed)
                  SizedBox(
                    width: 90,
                    child: Column(
                      children: [
                        AspectRatio(
                          aspectRatio: 3 / 4,
                          child: ClipRect(
                            child: ReviewImage(
                              widget.api,
                              '/gallery/$id/preview',
                            ),
                          ),
                        ),
                        Text(
                          '方案 ${i + 1}${widget.review['winner'] == id ? ' · 主' : ''}',
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: busy ? null : () => action(createLink),
              icon: const Icon(Icons.link),
              label: const Text('创建客户选款链接'),
            ),
            if (records(s.data['links']).isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('当前没有有效链接。创建后即可复制给客户。'),
              ),
            for (final l in records(s.data['links']))
              ListTile(
                title: Text(
                  '有效至 ${l['expires_at'].toString().split('T').first}',
                ),
                trailing: Wrap(
                  children: [
                    IconButton(
                      tooltip: '复制链接',
                      onPressed: busy
                          ? null
                          : () => action(() => copy(l, s.data['site'])),
                      icon: const Icon(Icons.copy),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => action(() async {
                              await widget.api.delete(
                                '/style-review-links/${l['id']}',
                              );
                            }),
                      child: const Text('撤回'),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 18),
            Text('客户意见', style: Theme.of(c).textTheme.titleMedium),
            if (replies.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('还没有客户提交选款意见'),
              ),
            for (final r in replies)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: StudioPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${r['reviewer'] == '' ? '客户' : r['reviewer']} 选中了方案 ${ids.indexOf(r['choice']) + 1}',
                      ),
                      for (final id in ids.where(
                        (id) => records(
                          r['annotations'],
                        ).any((n) => n['image'] == id),
                      )) ...[
                        Text('方案 ${ids.indexOf(id) + 1} 的标注'),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 360),
                            child: ReviewImage(
                              widget.api,
                              '/gallery/$id/content',
                              notes: records(
                                r['annotations'],
                              ).where((n) => n['image'] == id).toList(),
                            ),
                          ),
                        ),
                        for (final (i, n) in records(
                          r['annotations'],
                        ).where((n) => n['image'] == id).indexed)
                          Text('${i + 1}. ${n['text']}'),
                      ],
                      if (widget.review['winner'] != r['choice'])
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => action(() async {
                                  final saved = await _saveReview(
                                    c,
                                    widget.api,
                                    ids,
                                    r['choice'],
                                    widget.name,
                                    keep: widget.review['keep_text'] ?? '',
                                  );
                                  if (mounted && saved != null)
                                    announce(context, '已另存为新版本的主方案');
                                }),
                          child: const Text('按此选款定为主方案'),
                        ),
                    ],
                  ),
                ),
              ),
            RecordPager(
              page: page - 1,
              hasNext: s.data['hasNext'] == true,
              busy: s.connectionState != ConnectionState.done,
              onPrevious: () => change(page - 1),
              onNext: () => change(page + 1),
            ),
          ],
        );
      },
    ),
  );
}
