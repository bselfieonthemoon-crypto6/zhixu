import 'style_reviews.dart';
import 'dialog_buttons.dart';
import 'generation_billing.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_saver/file_saver.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'account_controls.dart' show collectFields, InputSpec, announce;
import 'studio_api.dart';
import 'workbench/draft.dart';

final _galleryImageStates =
    StreamController<({List<String> ids, String state})>.broadcast(sync: true);
Stream<({List<String> ids, String state})> get galleryImageStateChanges =>
    _galleryImageStates.stream;

ButtonStyle galleryDeleteStyle(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return FilledButton.styleFrom(
    backgroundColor: colors.error,
    foregroundColor: colors.onError,
    iconColor: colors.onError,
  );
}

Future<bool> removeGalleryImages(
  BuildContext context,
  StudioApi api,
  Iterable<String> itemIds, {
  bool permanent = false,
}) async {
  final ids = itemIds.toSet().toList();
  if (ids.isEmpty) return false;
  final title = permanent ? '永久删除' : '移至回收站';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text('$title ${ids.length} 张图片？'),
      content: Text(
        permanent
            ? '服务器上的图片和预览将被删除，关联的款式与素材也会移除对这些图片的引用。此操作无法撤销。'
            : '图片会从生成记录移入回收站，之后可以还原。',
      ),
      actions: [
        DialogButtons(
          children: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: galleryDeleteStyle(dialog),
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(title),
            ),
          ],
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  try {
    if (permanent) {
      await api.post('/gallery/purge', {'itemIds': ids});
    } else {
      await api.patch('/gallery/batch', {
        'itemIds': ids,
        'changes': {'trashed': true},
      });
    }
  } catch (e) {
    if (context.mounted) announce(context, '图片操作失败 · $e');
    return false;
  }
  _galleryImageStates.add((ids: ids, state: permanent ? 'purged' : 'trashed'));
  if (context.mounted)
    announce(context, permanent ? '已永久删除 ${ids.length} 张图片' : '已移至回收站');
  return true;
}

Future<bool> restoreGalleryImages(
  BuildContext context,
  StudioApi api,
  Iterable<String> itemIds,
) async {
  final ids = itemIds.toSet().toList();
  if (ids.isEmpty) return false;
  try {
    await api.patch('/gallery/batch', {
      'itemIds': ids,
      'changes': {'trashed': false},
    });
  } catch (e) {
    if (context.mounted) announce(context, '还原失败 · $e');
    return false;
  }
  _galleryImageStates.add((ids: ids, state: 'active'));
  if (context.mounted) announce(context, '已还原到生成记录');
  return true;
}

String imageExt(Json r) =>
    {'image/jpeg': 'jpg', 'image/webp': 'webp'}[r['mime']] ?? 'png';

Future<void> exportImages(
  StudioApi api,
  List<Json> rows, {
  String name = '织序生成图',
  bool photoEvidence = false,
}) async {
  if (rows.fold<int>(0, (s, x) => s + (x['bytes'] as int? ?? 0)) >
      192 * 1024 * 1024)
    throw StateError('单次 ZIP 导出上限 192 MiB，请分批选择');
  final archive = Archive();
  final evidence = <String>[];
  for (final (index, r) in rows.indexed) {
    final b = await api.bytes('/gallery/${r['id']}/content');
    final safe = r['label'].toString().replaceAll(
      RegExp(r'[^a-zA-Z0-9\u4e00-\u9fff_-]'),
      '_',
    );
    final fileName = photoEvidence
        ? '${(index + 1).toString().padLeft(2, '0')}-$safe'
        : '$safe-${r['id']}';
    archive.addFile(ArchiveFile.bytes('$fileName.${imageExt(r)}', b));
    if (photoEvidence)
      evidence.add('$fileName　${r['observed'] == true ? '实图参考' : 'AI 推测'}');
  }
  if (photoEvidence)
    archive.addFile(
      ArchiveFile.bytes('视角依据.txt', utf8.encode(evidence.join('\n'))),
    );
  final zip = ZipEncoder().encodeBytes(archive, level: 0);
  await FileSaver.instance.saveAs(
    name: name,
    fileExtension: 'zip',
    mimeType: MimeType.custom,
    customMimeType: 'application/zip',
    bytes: zip,
  );
}

Future<void> compareImages(
  BuildContext context,
  StudioApi api,
  List<Json> rows,
) async {
  await Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => StyleComparisonPage(api, rows)),
  );
}

// Keep only the quote and input descriptors between sessions. Image bytes are
// fetched from the authenticated cloud item whenever a submission is resumed.
Future<String?> previewJob(
  BuildContext context,
  StudioApi api,
  Json row,
  Uint8List bytes,
  String operation,
) async {
  final actor = (await api.get('/me'))['id'];
  final prefs = SharedPreferencesAsync();
  final key = 'zhixu.preview.${api.base}.$actor.${row['id']}.$operation';
  final raw = await prefs.getString(key);
  if (bytes.length > 12 * 1024 * 1024)
    throw const FormatException('此图片超过模型输入的 12 MiB 上限');
  // Only the descriptor and original bytes are used for preview submissions.
  final imageSpec = row['imageSpec'];
  final width = imageSpec is Map ? imageSpec['width'] : null;
  final height = imageSpec is Map ? imageSpec['height'] : null;
  final aspect = width is num && height is num && width > 0 && height > 0
      ? width / height
      : null;
  final source = WorkImage(
    PickedFileData(row['label'], bytes, row['mime'], galleryId: row['id']),
    aspect ?? 1,
    id: row['id'],
  );
  if (!context.mounted) return null;
  late Json spec;
  late final Json q;
  if (raw == null) {
    var instruction = '';
    if (operation == 'preview_edit') {
      final fields = await collectFields(context, '用文字修改图片', [
        const InputSpec('instruction', '修改要求', multiline: true),
      ]);
      if (fields == null) return null;
      instruction = fields['instruction']!;
      if (instruction.length > 4000)
        throw const FormatException('修改要求最多 4000 字');
    }
    spec = {
      'toolId': 'elements',
      'mode': 'default',
      'operation': operation,
      'workInstanceId': row['workInstanceId'] ?? const Uuid().v4(),
      'parameters': {
        if (operation == 'preview_edit') 'instruction': instruction,
      },
      'inputs': [source.describe('originalImage', 0)],
      'regions': [],
    };
    final order = await reviewGeneration(
      context,
      spec,
      description: operation == 'preview_edit' ? instruction : '高清重绘',
      submit: '确认生成',
      inputAspects: {if (aspect != null) source.id: aspect},
      price: (request) async =>
          Map<String, dynamic>.from(await api.post('/gallery/quotes', request)),
    );
    if (order == null) return null;
    spec = order.spec;
    q = order.quote;
    await prefs.setString(key, jsonEncode({'spec': spec, 'quote': q}));
  } else {
    final saved = jsonDecode(raw);
    spec = saved['spec'];
    q = saved['quote'];
    if (await collectFields(
          context,
          '继续上次已确认的请求',
          [],
          submit: '继续',
          note: '将使用原报价和请求编号恢复提交。',
        ) ==
        null)
      return null;
  }
  final intent = PendingSubmission(spec, q, {source.id: source});
  try {
    final job = await intent.start(api);
    await prefs.remove(key);
    return job;
  } on ApiFailure catch (e) {
    if (e.code == 'INVALID_JOB_IMAGE' ||
        intent.jobId == null && e.status >= 400 && e.status < 500)
      await prefs.remove(key);
    rethrow;
  }
}
