import 'dart:typed_data';
import 'record_pager.dart';
import 'management_widgets.dart';
import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'studio_api.dart';
import 'image_input.dart' show studioInputByteLimit;
import 'studio_theme.dart';
import 'studio_thumbnail.dart';
import 'workbench/image_editor_surface.dart' show showImageEditor;

const _fileLimit = studioInputByteLimit;
const _kinds = ['生成记录', '款式', '素材库'];
typedef _Row = Map<String, dynamic>;

/// Returns full-size images in the order selected, or an empty list on cancellation.
Future<List<PickedFileData>> pickCloudImages(
  BuildContext context,
  StudioApi api, {
  required int limit,
  bool openMaterials = false,
}) async {
  if (limit < 1) return [];
  if (!api.signedIn) {
    final login = api.onLoginRequired;
    if (login == null) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('请先登录后选择账户图片')));
      return [];
    }
    if (!await login() || !api.signedIn || !context.mounted) return [];
  }
  return await Navigator.of(context).push<List<PickedFileData>>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) =>
              _Picker(api: api, limit: limit, openMaterials: openMaterials),
        ),
      ) ??
      [];
}

class _Asset {
  final String name, mime, path, selectionId;
  final String? galleryId, digest;
  final int? length;
  _Asset(
    this.name,
    this.mime,
    this.path,
    this.selectionId,
    this.galleryId,
    this.digest,
    this.length,
  );
  factory _Asset.fromRow(_Row source, String? collection) {
    final id = source['id'] as String,
        generated = collection == null ? id : source['itemId'] as String?;
    final path = collection == null
        ? '/gallery/$id'
        : '/collections/$collection/members/$id';
    return _Asset(
      (source['name'] ?? source['displayName'] ?? source['label'] ?? '图片')
          .toString(),
      source['mime'] as String,
      path,
      generated ?? path,
      generated,
      source['sha256'] as String?,
      source['bytes'] as int?,
    );
  }
  bool get fits =>
      ['image/png', 'image/jpeg', 'image/webp'].contains(mime) &&
      (length == null || length! > 0 && length! <= _fileLimit);

  Future<Uint8List> original(StudioApi api) async {
    if (!api.signedIn) throw const ApiFailure(401, 'SIGN_IN', '请重新登录后选图');
    if (!fits) throw const FormatException('仅支持 12 MiB 以内的 PNG、JPG 或 WebP 图片');
    final bytes = await api.bytes('$path/content', maxBytes: _fileLimit);
    if (bytes.isEmpty ||
        bytes.length > _fileLimit ||
        (length != null && length != bytes.length) ||
        (digest != null && sha256.convert(bytes).toString() != digest)) {
      throw const FormatException('读取的图片与服务器记录不一致，请重试');
    }
    return bytes;
  }
}

class _Picker extends StatefulWidget {
  final StudioApi api;
  final int limit;
  final bool openMaterials;
  const _Picker({
    required this.api,
    required this.limit,
    required this.openMaterials,
  });
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late int source = widget.openMaterials ? 2 : 0;
  int request = 0, downloaded = 0;
  _Row? board;
  final rows = <_Row>[], selection = <String, _Asset>{};
  final paging = RecordCursor();
  int retryPage = 0;
  String? loadError, pickError;
  bool fetching = false, saving = false;
  bool get folders => source != 0 && board == null;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({int? page}) async {
    final index = page ?? 0;
    retryPage = index;
    final sequence = ++request;
    setState(() {
      fetching = true;
      loadError = null;
      if (page == null) {
        paging.reset();
        rows.clear();
      }
    });
    final query = {
      'limit': '$recordPageSize',
      if (folders) 'kind': source == 1 ? 'style' : 'material',
      if (paging.start(index) case final String start) 'cursor': start,
    };
    final path = folders
        ? '/collections'
        : source == 0
        ? '/gallery'
        : '/collections/${board!['id']}/members';
    try {
      final response = await widget.api.get(
        '$path?${Uri(queryParameters: query).query}',
      );
      if (!mounted || sequence != request) return;
      setState(() {
        rows
          ..clear()
          ..addAll((response['items'] as List).cast<_Row>());
        paging.accept(index, response['nextCursor']);
      });
    } catch (e) {
      if (mounted && sequence == request)
        setState(() => loadError = e.toString());
    } finally {
      if (mounted && sequence == request) setState(() => fetching = false);
    }
  }

  void switchTo(int value) {
    source = value;
    board = null;
    load();
  }

  void toggle(_Asset asset) {
    setState(() {
      pickError = null;
      if (selection.containsKey(asset.selectionId)) {
        selection.remove(asset.selectionId);
        return;
      }
      if (widget.limit == 1) selection.clear();
      if (selection.length >= widget.limit) {
        pickError = '此处最多可选 ${widget.limit} 张图片';
        return;
      }
      selection[asset.selectionId] = asset;
    });
  }

  Future<void> finish() async {
    if (saving || selection.isEmpty) return;
    setState(() {
      saving = true;
      downloaded = 0;
      pickError = null;
    });
    try {
      final files = <PickedFileData>[];
      for (final asset in selection.values) {
        final bytes = await asset.original(widget.api);
        if (!mounted) return;
        files.add(
          PickedFileData(
            asset.name,
            bytes,
            asset.mime,
            galleryId: asset.galleryId,
          ),
        );
        setState(() => downloaded = files.length);
      }
      if (mounted) Navigator.pop(context, files);
    } catch (e) {
      if (mounted) setState(() => pickError = e.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('选择账户图片')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: StudioStyle.pageGutter(context),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: SegmentedButton<int>(
                    expandedInsets: EdgeInsets.zero,
                    segments: [
                      for (var i = 0; i < _kinds.length; i++)
                        ButtonSegment(value: i, label: Text(_kinds[i])),
                    ],
                    selected: {source},
                    onSelectionChanged: saving
                        ? null
                        : (v) => switchTo(v.single),
                  ),
                ),
                if (board != null)
                  StudioListRow(
                    child: ListTile(
                      leading: const Icon(Icons.arrow_back),
                      title: Text(board!['name']),
                      onTap: saving
                          ? null
                          : () {
                              board = null;
                              load();
                            },
                    ),
                  ),
                if (fetching) const LinearProgressIndicator(),
                if (loadError != null)
                  TextButton(
                    onPressed: () => load(page: retryPage),
                    child: Text('$loadError · 重试'),
                  ),
                Expanded(
                  child: rows.isEmpty && !fetching && loadError == null
                      ? Center(
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              Center(
                                child: StudioPanel(
                                  child: Text(
                                    folders
                                        ? '暂无${_kinds[source]}'
                                        : '还没有可选择的图片',
                                  ),
                                ),
                              ),
                              paging.controls(saving, (n) => load(page: n)),
                            ],
                          ),
                        )
                      : ListView.builder(
                          key: ValueKey((source, board?['id'], paging.page)),
                          itemCount: rows.length + 1,
                          itemBuilder: (c, i) {
                            if (i == rows.length)
                              return paging.controls(
                                fetching || saving,
                                (n) => load(page: n),
                              );
                            final row = rows[i];
                            if (folders)
                              return StudioListRow(
                                child: ListTile(
                                  leading: source == 1
                                      ? const Icon(Icons.checkroom)
                                      : MaterialCategoryIcon(row['name']),
                                  title: Text(row['name']),
                                  subtitle: Text('${row['count']} 张图片'),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: saving
                                      ? null
                                      : () {
                                          board = row;
                                          load();
                                        },
                                ),
                              );
                            final asset = _Asset.fromRow(row, board?['id']);
                            final canSelect = asset.fits && !saving;
                            return StudioListRow(
                              key: ValueKey(asset.path),
                              child: ListTile(
                                leading: Semantics(
                                  button: true,
                                  child: Tooltip(
                                    message: '预览「${asset.name}」',
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: saving
                                          ? null
                                          : () => showImageEditor<void>(
                                              context: context,
                                              builder: (_) => _AssetPreview(
                                                api: widget.api,
                                                asset: asset,
                                              ),
                                            ),
                                      child: SizedBox.square(
                                        dimension: 44,
                                        child: Center(
                                          child: _AssetThumbnail(
                                            widget.api,
                                            asset.path,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                title: Text(asset.name),
                                subtitle: asset.fits
                                    ? (row['styleName'] == null
                                          ? null
                                          : Text(row['styleName']))
                                    : const Text('图片大小或格式不符合要求'),
                                onTap: canSelect ? () => toggle(asset) : null,
                                trailing: Checkbox(
                                  semanticLabel: '选择「${asset.name}」',
                                  value: selection.containsKey(
                                    asset.selectionId,
                                  ),
                                  onChanged: canSelect
                                      ? (_) => toggle(asset)
                                      : null,
                                ),
                              ),
                            );
                          },
                        ),
                ),
                if (pickError != null)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      pickError!,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '已选 ${selection.length} / ${widget.limit} 张',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      FilledButton(
                        onPressed: saving || selection.isEmpty ? null : finish,
                        child: Text(
                          saving
                              ? '加载原图 $downloaded / ${selection.length}'
                              : '使用选图',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _AssetThumbnail extends StatefulWidget {
  final StudioApi api;
  final String path;
  const _AssetThumbnail(this.api, this.path);
  @override
  State<_AssetThumbnail> createState() => _AssetThumbnailState();
}

class _AssetThumbnailState extends State<_AssetThumbnail> {
  late final future = widget.api.bytes(
    '${widget.path}/preview',
    maxBytes: _fileLimit,
  );
  @override
  Widget build(BuildContext c) => StudioThumbnail(bytes: future, compact: true);
}

class _AssetPreview extends StatefulWidget {
  const _AssetPreview({required this.api, required this.asset});

  final StudioApi api;
  final _Asset asset;

  @override
  State<_AssetPreview> createState() => _AssetPreviewState();
}

class _AssetPreviewState extends State<_AssetPreview> {
  late Future<Uint8List> bytes = load();

  Future<Uint8List> load() => widget.asset.fits
      ? widget.asset.original(widget.api)
      : widget.api.bytes('${widget.asset.path}/preview', maxBytes: _fileLimit);

  Widget retry() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('图片暂时无法预览'),
        TextButton(
          onPressed: () => setState(() => bytes = load()),
          child: const Text('重新加载'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.asset.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: '关闭图片预览',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
      Expanded(
        child: FutureBuilder<Uint8List>(
          key: ObjectKey(bytes),
          future: bytes,
          builder: (context, snapshot) {
            if (snapshot.hasError) return retry();
            final data = snapshot.data;
            if (data == null) {
              return const Center(
                child: CircularProgressIndicator.adaptive(
                  semanticsLabel: '正在加载大图',
                ),
              );
            }
            return InteractiveViewer(
              maxScale: 6,
              child: Center(
                child: Image.memory(
                  data,
                  fit: BoxFit.contain,
                  semanticLabel: widget.asset.name,
                  errorBuilder: (_, _, _) => retry(),
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
}
