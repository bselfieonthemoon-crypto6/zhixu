import 'style_reviews.dart';
import 'studio_select.dart';
import 'record_pager.dart';
import 'image_input.dart';
import 'management_widgets.dart';
import 'gallery_actions.dart' show galleryImageStateChanges;
import 'studio_theme.dart';
import 'studio_thumbnail.dart';
import 'dialog_buttons.dart';
import 'dart:async';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:archive/archive.dart';
import 'package:file_saver/file_saver.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'studio_api.dart';
import 'module_buttons.dart';

typedef _Row = Map<String, dynamic>;
const _images = XTypeGroup(
  label: '图片',
  extensions: ['jpg', 'jpeg', 'png', 'webp'],
  mimeTypes: ['image/jpeg', 'image/png', 'image/webp'],
  uniformTypeIdentifiers: ['public.jpeg', 'public.png', 'org.webmproject.webp'],
);
List<_Row> _fields(_Row form, String key) =>
    (form[key] as List? ?? []).cast<_Row>();
List<String> _tags(String value) => value
    .split(RegExp('[，,]'))
    .map((part) => part.trim())
    .where((part) => part.isNotEmpty)
    .toSet()
    .toList();
String _url(String path, Map<String, String> query) =>
    '$path?${Uri(queryParameters: query).query}';
List<_Row> _rows(dynamic response) => (response['items'] as List).cast<_Row>();
void _error(BuildContext context, Object error) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(error.toString())));

Future<bool> _confirm(
  BuildContext ctx,
  String title,
  String reason, {
  String confirm = '确认删除',
}) async =>
    await showAdaptiveDialog<bool>(
      context: ctx,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(reason),
        actions: [
          DialogButtons(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(c).colorScheme.error,
                  foregroundColor: Theme.of(c).colorScheme.onError,
                ),
                child: Text(confirm),
              ),
            ],
          ),
        ],
      ),
    ) ??
    false;

Future<_Row?> _edit(
  BuildContext context,
  String title,
  List<_Row> fields, [
  _Row? initial,
]) async {
  final form = GlobalKey<FormState>();
  final values = <String, dynamic>{
    ...?(initial?['details'] as Map?)?.cast<String, dynamic>(),
    'name': initial?['name'] ?? '',
    'role': initial?['role'] ?? '',
  };
  final visible = fields
      .where(
        (f) =>
            f['whenPopulated'] != true ||
            (values[f['id']] ?? '').toString().isNotEmpty,
      )
      .toList();
  for (final f in visible) {
    if (f['type'] == 'tags')
      values[f['id']] = (values[f['id']] as List? ?? []).join('，');
    if (f['type'] == 'select') values[f['id']] ??= f['defaultValue'];
  }
  final originals = Map<String, dynamic>.of(values);
  bool changed(String key) => initial == null || values[key] != originals[key];
  return showDialog<_Row>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: 430,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(top: StudioStyle.groupGap),
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: StudioStyle.groupGap,
                children: [
                  for (final f in visible)
                    if (f['type'] == 'select')
                      StudioSelect<String>.field(
                        initialValue: values[f['id']],
                        decoration: InputDecoration(labelText: f['label']),
                        items: [
                          for (final v in <String>{
                            ...List<String>.from(f['options']),
                            if (values[f['id']] is String) values[f['id']],
                          })
                            DropdownMenuItem(value: v, child: Text(v)),
                        ],
                        onChanged: (v) => values[f['id']] = v,
                      )
                    else
                      TextFormField(
                        initialValue: values[f['id']] ?? '',
                        autofocus: f['id'] == 'name',
                        maxLength: f['maxLength'],
                        maxLines: f['id'] == 'notes' ? 3 : 1,
                        decoration: InputDecoration(
                          labelText: f['label'],
                          counterText: f['id'] == 'name' ? null : '',
                        ),
                        onChanged: (v) => values[f['id']] = v.trim(),
                        validator: (v) {
                          if (!changed(f['id'])) return null;
                          if (f['required'] == true && (v ?? '').trim().isEmpty)
                            return '请填写${f['label']}';
                          if (f['maxLength'] is int &&
                              (v ?? '').trim().length > f['maxLength'])
                            return '最多 ${f['maxLength']} 个字符';
                          if (f['type'] == 'tags') {
                            final tags = _tags(v ?? '');
                            if (tags.length > f['maxItems'])
                              return '最多 ${f['maxItems']} 个标签';
                            if (tags.any((t) => t.length > f['itemMaxLength']))
                              return '每个标签最多 ${f['itemMaxLength']} 个字符';
                          }
                          return null;
                        },
                      ),
                ],
              ),
            ),
          ),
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
              onPressed: () {
                if (form.currentState!.validate())
                  Navigator.pop(c, {
                    if (changed('name')) 'name': values['name'],
                    if (changed('role') &&
                        visible.any((f) => f['id'] == 'role'))
                      'role': values['role'],
                    'details': {
                      for (final f in visible)
                        if (f['id'] != 'name' &&
                            f['id'] != 'role' &&
                            changed(f['id']) &&
                            !(f['type'] == 'select' &&
                                !(f['options'] as List).contains(
                                  values[f['id']],
                                )))
                          f['id']: f['type'] == 'tags'
                              ? _tags(values[f['id']])
                              : values[f['id']] ?? '',
                    },
                  });
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ],
    ),
  );
}

// Limit thumbnail requests across the board and result chooser to the API's download window.
class _PreviewQueue {
  Future<void> tail = Future.value();
  Future<Uint8List> fetch(StudioApi api, String path) {
    final request = tail.then((_) => api.bytes(path));
    tail = request.then<void>((_) {}).catchError((Object _) {});
    return request;
  }
}

class _Thumb extends StatefulWidget {
  final StudioApi api;
  final String path;
  final _PreviewQueue queue;
  final bool compact;
  const _Thumb(this.api, this.path, this.queue, {this.compact = true});
  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  late Future<Uint8List> future = widget.queue.fetch(widget.api, widget.path);
  @override
  void didUpdateWidget(_Thumb old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path || old.api != widget.api) {
      future = widget.queue.fetch(widget.api, widget.path);
    }
  }

  @override
  Widget build(BuildContext context) =>
      StudioThumbnail(bytes: future, compact: widget.compact);
}

class CollectionPage extends StatefulWidget {
  final StudioApi api;
  final ValueChanged<PickedFileData> onContinue;
  final String? fixedKind, pageTitle;
  final bool selecting;
  const CollectionPage({
    super.key,
    required this.api,
    required this.onContinue,
    this.fixedKind,
    this.pageTitle,
    this.selecting = false,
  });
  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  late String kind = widget.fixedKind ?? 'style';
  final items = <_Row>[];
  final paging = RecordCursor();
  int retryPage = 0;
  String? error;
  String search = '', status = '', scope = 'all';
  _Row form = {};
  List<_Row> get fields => _fields(form, 'fields');
  _Row? get statusField => fields.where((f) => f['id'] == 'status').firstOrNull;
  final previews = _PreviewQueue();
  final searchText = TextEditingController();
  late final StreamSubscription<({List<String> ids, String state})>
  galleryUpdates;
  @override
  void dispose() {
    galleryUpdates.cancel();
    searchText.dispose();
    super.dispose();
  }

  int request = 0;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    galleryUpdates = galleryImageStateChanges.listen((_) => load());
    load();
  }

  Future<void> load({int? page}) async {
    final index = page ?? 0;
    retryPage = index;
    final token = ++request;
    setState(() {
      busy = true;
      error = null;
      if (page == null) {
        items.clear();
        paging.reset();
      }
    });
    try {
      final response = await widget.api.get(
        _url('/collections', {
          'kind': kind,
          if (kind == 'material' && scope != 'all') 'scope': scope,
          if (kind == 'style' && status.isNotEmpty) 'status': status,
          if (search.isNotEmpty) 'search': search,
          'limit': '$recordPageSize',
          if (paging.start(index) case final String start) 'cursor': start,
        }),
      );
      if (mounted && token == request)
        setState(() {
          form = Map<String, dynamic>.from(response['form'] ?? {});
          items
            ..clear()
            ..addAll(_rows(response));
          paging.accept(index, response['nextCursor']);
        });
    } catch (e) {
      if (mounted && token == request) setState(() => error = e.toString());
    } finally {
      if (mounted && token == request) setState(() => busy = false);
    }
  }

  Future<void> create() async {
    final input = await _edit(
      context,
      kind == 'style' ? '新建款式' : '新建分类',
      fields,
    );
    if (input == null) return;
    try {
      await widget.api.post('/collections', {'kind': kind, ...input});
      if (!mounted) return;
      if (kind == 'material') {
        scope = 'all';
        search = '';
        searchText.clear();
      }
      await load();
    } catch (e) {
      if (mounted) _error(context, e);
    }
  }

  Future<void> open(_Row row) async {
    if (widget.selecting) {
      Navigator.pop(context, row['id']);
      return;
    }
    final selected = await Navigator.push<PickedFileData>(
      context,
      MaterialPageRoute(
        builder: (c) => _Board(
          api: widget.api,
          row: row,
          form: form,
          scope: kind == 'material' ? scope : 'all',
        ),
      ),
    );
    if (!mounted) return;
    if (selected != null) {
      if (widget.fixedKind == null) Navigator.pop(context);
      widget.onContinue(selected);
    } else {
      await load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final asRoute = widget.fixedKind == null || widget.selecting;
    final title = widget.selecting
        ? '选择素材分类'
        : widget.fixedKind == null
        ? '款式与素材'
        : kind == 'style'
        ? '款式管理'
        : widget.pageTitle ?? '素材库';
    final refresh = IconButton(
      tooltip: '刷新',
      icon: const Icon(Icons.refresh),
      onPressed: busy ? null : load,
    );
    return Scaffold(
      appBar: asRoute ? AppBar(title: Text(title), actions: [refresh]) : null,
      body: _CollectionList(
        key: ValueKey(paging.page),
        header: [
          if (!asRoute) StudioPageHeading(title, trailing: refresh),
          StudioPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (widget.fixedKind == null)
                      Expanded(
                        child: SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'style', label: Text('款式管理')),
                            ButtonSegment(
                              value: 'material',
                              label: Text('素材库'),
                            ),
                          ],
                          selected: {kind},
                          onSelectionChanged: (v) {
                            setState(() {
                              kind = v.first;
                              form = {};
                              search = '';
                              searchText.clear();
                            });
                            load();
                          },
                        ),
                      ),
                    if (widget.fixedKind == null) const SizedBox(width: 12),
                    if (widget.fixedKind != null)
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 200),
                          child: ModuleButtons(
                            children: [
                              FilledButton.icon(
                                onPressed: fields.isEmpty ? null : create,
                                icon: const Icon(Icons.add),
                                label: Text(kind == 'style' ? '新建款式' : '新建分类'),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      IconButton.filled(
                        tooltip: kind == 'style' ? '新建款式' : '新建分类',
                        icon: const Icon(Icons.add),
                        onPressed: fields.isEmpty ? null : create,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                ResourceSearchField(
                  controller: searchText,
                  maxLength: form['searchMaxLength'],
                  label: kind == 'style' ? '搜索名称、款号或客户' : '搜索分类名称或备注',
                  onSearch: (value) {
                    if (search == value) return;
                    search = value;
                    load();
                  },
                ),
                const SizedBox(height: 12),
                if (kind == 'material')
                  ModuleButtons(
                    minWidth: 82,
                    maxColumns: 3,
                    children: [
                      for (final f in _fields(form, 'scopes'))
                        ChoiceChip(
                          selected: scope == f['id'],
                          label: Text(f['label']),
                          onSelected: (_) {
                            scope = f['id'];
                            load();
                          },
                        ),
                    ],
                  ),
                if (statusField != null)
                  StudioSelect<String>.field(
                    initialValue: status,
                    decoration: const InputDecoration(labelText: '款式状态'),
                    items: [
                      for (final v in <String>[
                        '',
                        ...List<String>.from(statusField!['options']),
                      ])
                        DropdownMenuItem(
                          value: v,
                          child: Text(v.isEmpty ? '全部状态' : v),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        status = v;
                        load();
                      }
                    },
                  ),
              ],
            ),
          ),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            TextButton(
              onPressed: () => load(page: retryPage),
              child: Text('$error · 重试'),
            ),
          if (items.isEmpty && !busy && error == null)
            ManagementEmpty(
              search.isNotEmpty ||
                      (kind == 'style' ? status.isNotEmpty : scope != 'all')
                  ? '没有符合条件的结果'
                  : kind == 'style'
                  ? '还没有款式'
                  : '还没有素材分类',
              icon: kind == 'style' ? Icons.checkroom : Icons.folder_outlined,
            ),
        ],
        itemCount: items.length,
        footer: paging.controls(busy, (n) => load(page: n)),
        itemBuilder: (c, i) {
          final r = items[i], meta = r['details'] as Map;
          return ListTile(
            leading: r['coverId'] != null
                ? _Thumb(
                    widget.api,
                    '/collections/${r['id']}/members/${r['coverId']}/preview',
                    previews,
                  )
                : kind == 'style'
                ? const Icon(Icons.checkroom)
                : MaterialCategoryIcon(r['name']),
            title: Text(r['name']),
            subtitle: Text(
              [
                if ((meta['category'] ?? '').isNotEmpty) meta['category'],
                if (statusField != null)
                  meta['status'] ?? statusField!['defaultValue'],
                '${r['count']} 张图片',
              ].join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(r),
          );
        },
      ),
    );
  }
}

class _CollectionList extends StatelessWidget {
  const _CollectionList({
    super.key,
    required this.header,
    required this.itemCount,
    required this.itemBuilder,
    this.photoGrid = false,
    this.footer,
  });
  final bool photoGrid;
  final Widget? footer;
  final List<Widget> header;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: CustomScrollView(
      slivers: [
        SliverPadding(
          padding: StudioStyle.pageInsets(context),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: StudioStyle.groupGap,
                  children: header,
                ),
              ),
              if (itemCount > 0)
                SliverPadding(
                  padding: EdgeInsets.only(
                    top: header.isEmpty ? 0 : StudioStyle.groupGap,
                  ),
                  sliver: photoGrid
                      ? SliverLayoutBuilder(
                          builder: (context, constraints) {
                            final textScale =
                                MediaQuery.textScalerOf(context).scale(14) / 14;
                            final columns =
                                (constraints.crossAxisExtent /
                                        (158 * textScale.clamp(1, 1.8)))
                                    .floor()
                                    .clamp(1, 6)
                                    .toInt();
                            final tileWidth =
                                (constraints.crossAxisExtent -
                                    (columns - 1) * 12) /
                                columns;
                            return SliverGrid.builder(
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    mainAxisSpacing: 12,
                                    crossAxisSpacing: 12,
                                    mainAxisExtent:
                                        tileWidth /
                                            StudioStyle.thumbnailAspect +
                                        32 +
                                        42 * textScale,
                                  ),
                              itemCount: itemCount,
                              itemBuilder: itemBuilder,
                            );
                          },
                        )
                      : SliverList.builder(
                          itemCount: itemCount,
                          itemBuilder: (context, index) =>
                              StudioListRow(child: itemBuilder(context, index)),
                        ),
                ),
              if (footer != null)
                SliverPadding(
                  padding: EdgeInsets.only(
                    top: photoGrid ? StudioStyle.groupGap : 0,
                  ),
                  sliver: SliverToBoxAdapter(child: footer!),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Board extends StatefulWidget {
  final StudioApi api;
  final _Row row, form;
  final String scope;
  const _Board({
    required this.api,
    required this.row,
    required this.form,
    required this.scope,
  });
  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> {
  late _Row row = Map.of(widget.row);
  late final path = '/collections/${row['id']}';
  final members = <_Row>[], queue = _PreviewQueue();
  final paging = RecordCursor();
  int retryPage = 0;
  String? error, progress;
  bool busy = false, loading = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({int? page}) async {
    final index = page ?? 0;
    retryPage = index;
    setState(() {
      busy = true;
      loading = true;
      error = null;
    });
    try {
      final response = await widget.api.get(
        _url('$path/members', {
          if (widget.scope != 'all') 'scope': widget.scope,
          'limit': '$recordPageSize',
          if (paging.start(index) case final String start) 'cursor': start,
        }),
      );
      if (mounted)
        setState(() {
          members
            ..clear()
            ..addAll(_rows(response));
          paging.accept(index, response['nextCursor']);
        });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted)
        setState(() {
          busy = false;
          loading = false;
        });
    }
  }

  Future<void> run(Future<void> Function() f) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) _error(context, e);
    } finally {
      if (mounted)
        setState(() {
          busy = false;
          progress = null;
        });
    }
  }

  Future<void> editBoard() async {
    if (_fields(widget.form, 'fields').isEmpty) return;
    final input = await _edit(
      context,
      '编辑资料',
      _fields(widget.form, 'fields'),
      row,
    );
    if (input == null) return;
    final result = await widget.api.patch(path, input);
    if (mounted) setState(() => row = Map.from(result));
  }

  Future<void> removeBoard() async {
    if (!await _confirm(
      context,
      '删除「${row['name']}」？',
      '此处的图片关联将移除。仅存于此处的上传素材也将删除，生成记录保留。',
    ))
      return;
    await widget.api.delete(path);
    if (mounted) Navigator.pop(context);
  }

  Future<void> addImages() async {
    final fromDevice = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('添加图片', style: StudioStyle.sectionTitle(sheet)),
                  ),
                  CloseButton(onPressed: () => Navigator.pop(sheet)),
                ],
              ),
              const SizedBox(height: 8),
              StudioListRow(
                child: ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('从设备选图'),
                  onTap: () => Navigator.pop(sheet, true),
                ),
              ),
              StudioListRow(
                child: ListTile(
                  leading: const Icon(Icons.collections_outlined),
                  title: const Text('从生成记录添加'),
                  onTap: () => Navigator.pop(sheet, false),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (fromDevice == null || !mounted) return;
    if (fromDevice) {
      await upload();
    } else {
      await addResults();
    }
  }

  Future<void> startReview() async {
    final ids = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => _ResultPicker(
          api: widget.api,
          style: true,
          reviewCollection: row['id'],
        ),
      ),
    );
    if (!mounted || ids == null) return;
    final rows = [
      for (final id in ids)
        {'id': id, 'label': row['name'], 'styleName': row['name']},
    ];
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => StyleComparisonPage(widget.api, rows)),
    );
    if (mounted) await load();
  }

  Future<void> addResults() async {
    final ids = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _ResultPicker(api: widget.api, style: row['kind'] == 'style'),
      ),
    );
    if (ids == null || ids.isEmpty) return;
    await widget.api.post('$path/results', {'itemIds': ids});
    if (mounted) await load();
  }

  Future<void> exportBoard() async {
    final archive = Archive();
    int bytes = 0;
    String? next;
    do {
      final page = await widget.api.get(
        _url('$path/members', {
          'limit': '30',
          if (next != null) 'cursor': next,
        }),
      );
      for (final m in _rows(page)) {
        if (!mounted) return;
        final data = await widget.api.bytes(
          '$path/members/${m['id']}/content',
          maxBytes: studioOutputByteLimit,
        );
        bytes += data.length;
        if (bytes > 192 * 1024 * 1024)
          throw StateError('整组图片超过 192 MiB，请分批从生成记录导出');
        final name = m['name'].toString().replaceAll(
          RegExp(r'[^a-zA-Z0-9一-鿿_-]'),
          '_',
        );
        final ext =
            {'image/jpeg': 'jpg', 'image/webp': 'webp'}[m['mime']] ?? 'png';
        archive.addFile(ArchiveFile.bytes('$name-${m['id']}.$ext', data));
        if (mounted) setState(() => progress = '正在打包 ${archive.length} 张');
      }
      next = page['nextCursor'];
    } while (next != null);
    if (archive.isEmpty) return;
    await FileSaver.instance.saveAs(
      name: row['name'].toString().replaceAll(RegExp(r'[/\\]'), '_'),
      fileExtension: 'zip',
      bytes: ZipEncoder().encodeBytes(archive, level: 0),
      mimeType: MimeType.custom,
      customMimeType: 'application/zip',
    );
  }

  Future<void> upload() async {
    final files = await openFiles(acceptedTypeGroups: const [_images]);
    int n = 0;
    try {
      for (final file in files) {
        if (!mounted) return;
        setState(() => progress = '正在上传 ${++n} / ${files.length}');
        if (await file.length() > studioInputByteLimit)
          throw StateError('${file.name} 超过 12 MiB');
        final bytes = await file.readAsBytes(),
            mime = lookupMimeType(file.name, headerBytes: bytes);
        if (!['image/png', 'image/jpeg', 'image/webp'].contains(mime))
          throw StateError('请选择 JPG、PNG 或 WebP 图片');
        await studioInputAspect(bytes);
        final label = String.fromCharCodes(file.name.runes.take(100));
        await widget.api.putBytes(
          _url('$path/files/${sha256.convert(bytes)}', {'name': label}),
          bytes,
          mime: mime!,
        );
      }
    } finally {
      if (mounted && files.isNotEmpty) await load();
    }
  }

  String get removeLabel => row['kind'] == 'style' ? '从此款式移除' : '从此素材夹移除';

  Future<bool> confirmRemoval(_Row m) => _confirm(
    context,
    '$removeLabel？',
    m['itemId'] != null
        ? '「${m['name']}」将移出「${row['name']}」。原图仍可在生成记录中查看。'
        : '「${m['name']}」将移出「${row['name']}」。如果这是该上传素材的最后一份引用，服务器上的这份文件也会删除。',
    confirm: '确认移除',
  );

  Future<void> removeMember(_Row m) async {
    await widget.api.delete('$path/members/${m['id']}');
    if (!mounted) return;
    if (row['coverId'] == m['id']) row = {...row, 'coverId': null};
    await load();
  }

  Future<void> action(_Row m, String choice) async {
    final member = '$path/members/${m['id']}';
    if (choice == 'favorite') {
      await widget.api.patch(member, {
        'details': {'favorite': m['details']?['favorite'] != true},
      });
      if (mounted) await load();
      return;
    }
    if (choice == 'cover') {
      final r = await widget.api.patch('$path/cover', {'memberId': m['id']});
      if (mounted) setState(() => row = Map.from(r));
      return;
    }
    if (choice == 'remove') {
      if (await confirmRemoval(m) && mounted) await removeMember(m);
    } else if (choice == 'edit') {
      if (_fields(widget.form, 'memberFields').isEmpty) return;
      final edited = await _edit(
        context,
        '编辑图片',
        _fields(widget.form, 'memberFields'),
        m,
      );
      if (edited == null) return;
      await widget.api.patch(member, edited);
      if (mounted) await load();
    } else {
      final bytes = await widget.api.bytes(
        '$member/content',
        maxBytes: 12 * 1024 * 1024,
      );
      if (!mounted) return;
      final outcome = choice == 'continue'
          ? 'continue'
          : await showDialog<String>(
              context: context,
              builder: (c) => Dialog(
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 20,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 920,
                    maxHeight: 740,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                m['name'],
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: StudioStyle.sectionTitle(c),
                              ),
                            ),
                            IconButton(
                              tooltip: '关闭预览',
                              onPressed: () => Navigator.pop(c),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Flexible(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: ColoredBox(
                              color: StudioStyle.paper,
                              child: Center(
                                child: InteractiveViewer(
                                  maxScale: 8,
                                  child: Image.memory(
                                    bytes,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        ModuleButtons(
                          minWidth: 110,
                          maxColumns: 2,
                          children: [
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Theme.of(c).colorScheme.error,
                              ),
                              onPressed: () async {
                                if (await confirmRemoval(m) && c.mounted)
                                  Navigator.pop(c, 'remove');
                              },
                              icon: const Icon(Icons.remove_circle_outline),
                              label: Text(removeLabel),
                            ),
                            FilledButton.icon(
                              onPressed: () => Navigator.pop(c, 'continue'),
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('继续创作'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
      if (!mounted || outcome == null) return;
      if (outcome == 'remove') {
        await removeMember(m);
        return;
      }
      if (row['kind'] == 'material') await widget.api.post('$member/use', {});
      if (mounted)
        Navigator.pop(
          context,
          PickedFileData(m['name'], bytes, m['mime'], galleryId: m['itemId']),
        );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(row['name']),
      actions: [
        PopupMenuButton<String>(
          enabled: !busy,
          tooltip: row['kind'] == 'style' ? '款式操作' : '分类操作',
          onSelected: (v) => run(switch (v) {
            'edit' => editBoard,
            'export' => exportBoard,
            _ => removeBoard,
          }),
          itemBuilder: (c) => [
            StudioMenuItem(
              value: 'export',
              enabled: members.isNotEmpty,
              child: const Text('打包导出'),
            ),
            if (_fields(widget.form, 'fields').isNotEmpty)
              const StudioMenuItem(value: 'edit', child: Text('编辑资料')),
            StudioMenuItem(value: 'delete', child: Text('删除')),
          ],
        ),
      ],
    ),
    body: _CollectionList(
      key: ValueKey(paging.page),
      header: [
        if (row['kind'] == 'style')
          StyleReviewPanel(
            widget.api,
            row['id'],
            row['name'],
            onCompare:
                members.where((m) => m['itemId'] != null).length >= 2 ||
                    paging.page > 0 ||
                    (row['count'] as num? ?? 0) >= 2
                ? startReview
                : null,
          ),
        StudioPanel(
          padding: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.add_photo_alternate_outlined),
            title: const Text('添加图片'),
            trailing: const Icon(Icons.add),
            enabled: !busy,
            onTap: busy ? null : () => run(addImages),
          ),
        ),
        if (loading || progress != null) const LinearProgressIndicator(),
        if (progress != null) Text(progress!),
        if (error != null)
          TextButton(
            onPressed: () => load(page: retryPage),
            child: Text('$error · 重试'),
          ),
        if (members.isEmpty && !busy && error == null)
          const ManagementEmpty('还没有图片', icon: Icons.image_outlined),
      ],
      photoGrid: true,
      itemCount: members.length,
      footer: paging.controls(busy, (n) => load(page: n)),
      itemBuilder: (c, i) {
        final m = members[i];
        final role = m['role']?.toString() ?? '';
        final caption = [
          if (row['coverId'] == m['id']) '主图',
          role.isNotEmpty
              ? role
              : m['itemId'] != null
              ? '生成结果'
              : '上传素材',
          if ((m['details']?['category'] ?? '').isNotEmpty)
            m['details']['category'],
          ...(m['details']?['tags'] as List? ?? []),
          if ((m['details']?['notes'] ?? '').isNotEmpty) m['details']['notes'],
        ].join(' · ');
        return Card(
          key: ValueKey(m['id']),
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Positioned.fill(
                child: InkWell(
                  onTap: busy ? null : () => run(() => action(m, 'preview')),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Thumb(
                        widget.api,
                        '$path/members/${m['id']}/preview',
                        queue,
                        compact: false,
                      ),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m['name'],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(c).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              caption,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(c).textTheme.bodySmall?.copyWith(
                                color: StudioStyle.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: Material(
                  color: StudioStyle.surface,
                  shape: const CircleBorder(),
                  child: PopupMenuButton<String>(
                    tooltip: '图片操作',
                    enabled: !busy,
                    icon: const Icon(Icons.more_horiz),
                    onSelected: (v) => run(() => action(m, v)),
                    itemBuilder: (c) => [
                      const StudioMenuItem(
                        value: 'continue',
                        child: Text('继续创作'),
                      ),
                      if (_fields(widget.form, 'memberFields').isNotEmpty)
                        const StudioMenuItem(
                          value: 'edit',
                          child: Text('编辑图片资料'),
                        ),
                      if (row['kind'] == 'material')
                        StudioMenuItem(
                          value: 'favorite',
                          child: Text(
                            m['details']?['favorite'] == true ? '取消收藏' : '收藏素材',
                          ),
                        ),
                      if (row['kind'] == 'style' && row['coverId'] != m['id'])
                        const StudioMenuItem(
                          value: 'cover',
                          child: Text('设为款式主图'),
                        ),
                      const PopupMenuDivider(),
                      StudioMenuItem(
                        value: 'remove',
                        child: Text(
                          removeLabel,
                          style: TextStyle(
                            color: Theme.of(c).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _ResultPicker extends StatefulWidget {
  final StudioApi api;
  final bool style;
  final String? reviewCollection;
  const _ResultPicker({
    required this.api,
    required this.style,
    this.reviewCollection,
  });
  @override
  State<_ResultPicker> createState() => _ResultPickerState();
}

class _ResultPickerState extends State<_ResultPicker> {
  final results = <_Row>[], selected = <String>{}, queue = _PreviewQueue();
  final paging = RecordCursor();
  int retryPage = 0;
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({int page = 0}) async {
    retryPage = page;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await widget.api.get(
        _url(
          widget.reviewCollection == null
              ? '/gallery'
              : '/collections/${widget.reviewCollection}/members',
          {
            'limit': '$recordPageSize',
            if (paging.start(page) case final String start) 'cursor': start,
          },
        ),
      );
      if (mounted)
        setState(() {
          results
            ..clear()
            ..addAll(
              widget.reviewCollection == null
                  ? _rows(r)
                  : [
                      for (final m in _rows(r))
                        if (m['itemId'] != null)
                          {'id': m['itemId'], 'label': m['name']},
                    ],
            );
          paging.accept(page, r['nextCursor']);
        });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.reviewCollection == null ? '选择生成结果' : '选择 2–4 张候选图'),
      actions: [
        TextButton(
          onPressed: selected.length < (widget.reviewCollection == null ? 1 : 2)
              ? null
              : () => Navigator.pop(context, selected.toList()),
          child: Text(
            '${widget.reviewCollection == null ? '添加' : '比较'}（${selected.length}）',
          ),
        ),
      ],
    ),
    body: _CollectionList(
      key: ValueKey(paging.page),
      header: [
        if (widget.style && widget.reviewCollection == null)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('已归款的图片会调整到当前款式。'),
          ),
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          TextButton(
            onPressed: () => load(page: retryPage),
            child: Text('$error · 重试'),
          ),
        if (results.isEmpty && !busy && error == null)
          const ManagementEmpty('还没有生成结果', icon: Icons.image_outlined),
      ],
      itemCount: results.length,
      footer: paging.controls(busy, (n) => load(page: n)),
      itemBuilder: (c, i) {
        final m = results[i], key = m['id'] as String;
        return CheckboxListTile(
          key: ValueKey(key),
          value: selected.contains(key),
          secondary: _Thumb(widget.api, '/gallery/$key/preview', queue),
          title: Text(m['label']),
          subtitle: widget.reviewCollection == null
              ? Text(m['styleName'] ?? '待归款')
              : null,
          onChanged: (v) {
            if (v == true &&
                selected.length >=
                    (widget.reviewCollection == null ? 100 : 4)) {
              _error(
                context,
                widget.reviewCollection == null
                    ? '单次最多添加 100 张图片'
                    : '最多选择 4 张候选图',
              );
              return;
            }
            setState(() {
              if (v == true) {
                selected.add(key);
              } else {
                selected.remove(key);
              }
            });
          },
        );
      },
    ),
  );
}
