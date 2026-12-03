import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'studio_api.dart';

/// The v1 exporter wrote uncompressed ZIP entries with sizes in local headers.
/// Read slices in memory, never extract to disk and never accept arbitrary paths.
Map<String, Uint8List> backupEntries(Uint8List bytes) {
  if (bytes.length > 270 * 1024 * 1024)
    throw const FormatException('备份超过 270 MB');
  final header = ByteData.sublistView(bytes);
  final entries = <String, Uint8List>{};
  var at = 0, total = 0;
  while (at + 4 <= bytes.length &&
      header.getUint32(at, Endian.little) == 0x04034b50) {
    if (at + 30 > bytes.length) throw const FormatException('文件头不完整');
    int u16(int i) => header.getUint16(at + i, Endian.little);
    int u32(int i) => header.getUint32(at + i, Endian.little);
    final length = u32(18),
        nameEnd = at + 30 + u16(26),
        start = nameEnd + u16(28);
    total += length;
    if ((u16(6) & 9) != 0 ||
        u16(8) != 0 ||
        length != u32(22) ||
        length > 20 * 1024 * 1024 ||
        total > 256 * 1024 * 1024 ||
        start + length > bytes.length ||
        entries.length > 100000) {
      throw const FormatException('请选择织序旧版导出的完整 ZIP 备份');
    }
    final name = utf8.decode(bytes.sublist(at + 30, nameEnd));
    if (entries.containsKey(name) ||
        name != 'manifest.json' &&
            !RegExp(r'^assets/[a-zA-Z0-9_-]{1,100}$').hasMatch(name)) {
      throw const FormatException('备份文件目录无效');
    }
    entries[name] = Uint8List.sublistView(bytes, start, start + length);
    at = start + length;
  }
  final directoryStart = at;
  if (at + 4 > bytes.length ||
      header.getUint32(at, Endian.little) != 0x02014b50 ||
      !entries.containsKey('manifest.json'))
    throw const FormatException('缺少完整备份清单');
  final end = bytes.length - 22;
  if (end < directoryStart ||
      header.getUint32(end, Endian.little) != 0x06054b50 ||
      header.getUint32(end + 16, Endian.little) != directoryStart ||
      header.getUint32(end + 12, Endian.little) != end - directoryStart ||
      header.getUint16(end + 8, Endian.little) != entries.length ||
      header.getUint16(end + 10, Endian.little) != entries.length ||
      header.getUint16(end + 20, Endian.little) != 0) {
    throw const FormatException('备份中央目录不完整');
  }
  return entries;
}

Future<String?> restoreBackup(
  StudioApi api,
  void Function(String) update,
) async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: '织序完整备份',
        extensions: ['zip'],
        uniformTypeIdentifiers: ['public.zip-archive'],
      ),
    ],
  );
  if (file == null) return null;
  if (await file.length() > 270 * 1024 * 1024)
    throw const FormatException('备份超过 270 MB');
  return restoreBackupData(await file.readAsBytes(), api, update);
}

String _text(dynamic value, int max) {
  if (value is! String) return '';
  final s = value.trim();
  if (s.length <= max) return s;
  final end = s.codeUnitAt(max - 1);
  return s
      .substring(0, end >= 0xd800 && end <= 0xdbff ? max - 1 : max)
      .trimRight();
}

Iterable<Map> _records(dynamic list) =>
    list is List ? list.whereType<Map>() : const <Map>[];

class _Relations {
  final styles = <Map<String, dynamic>>[], materials = <Map<String, dynamic>>[];
  int get count => styles.length + materials.length;
  List<Map<String, dynamic>> get uniqueMaterials {
    final groups = <String>{};
    return materials.where((m) => groups.add(m['folder'])).take(64).toList();
  }
}

Future<String> restoreBackupData(
  Uint8List bytes,
  StudioApi api,
  void Function(String) update,
) async {
  final entries = backupEntries(bytes);
  final manifest = jsonDecode(utf8.decode(entries['manifest.json']!));
  if (manifest is! Map ||
      manifest['format'] != 'zhixu-library' ||
      manifest['version'] != 1 ||
      manifest['state'] is! Map ||
      manifest['state']['images'] is! List ||
      manifest['index'] is! Map) {
    throw const FormatException('不是织序 v1 完整备份');
  }
  final state = manifest['state'] as Map, relations = <String, _Relations>{};
  _Relations forImage(String id) => relations.putIfAbsent(id, _Relations.new);
  final usedNames = <String>{};
  for (final st in _records(state['styles'])) {
    final base = _text(st['name'], 100);
    var name = base;
    for (var i = 2; !usedNames.add(name); i++) {
      name = '${_text(base, 88)}（$i）';
    }
    final oldState = {
      'draft': '草稿',
      'review': '评审中',
      'final': '已定款',
      'archived': '已归档',
    }[st['status']];
    final details = <String, dynamic>{
      for (final f in {
        'code': 50,
        'category': 50,
        'season': 50,
        'customer': 100,
        'notes': 2000,
      }.entries)
        if (_text(st[f.key], f.value).isNotEmpty)
          f.key: _text(st[f.key], f.value),
      if (oldState != null) 'status': oldState,
    };
    final ids = st['imageIds'], roles = st['imageRoles'];
    if (ids is List) {
      for (final id in ids.whereType<String>().toSet()) {
        forImage(id).styles.add({
          'name': name,
          'role': roles is Map ? _text(roles[id], 64) : '',
          'details': details,
        });
      }
    }
  }
  for (final m in _records(state['materials'])) {
    final id = m['imageId'];
    if (id is! String) continue;
    final folder = _text(m['category'], 100), name = _text(m['name'], 100);
    forImage(id).materials.add({
      'folder': folder.isEmpty ? '未分类' : folder,
      'name': name.isEmpty ? '历史素材' : name,
    });
  }
  final images = _records(state['images']).toList();
  var source = 0,
      trashed = 0,
      invalid = 0,
      rejected = 0,
      files = 0,
      metadata = 0,
      existing = 0,
      appliedRefs = 0,
      cloudRefs = 0;
  final visited = <String>{};
  final candidates = images.where((im) {
    if (im['kind'] != 'result') {
      source++;
      return false;
    }
    if (im['status'] != 'active') {
      trashed++;
      return false;
    }
    return true;
  }).toList();
  final uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  for (final (i, im) in candidates.indexed) {
    update('正在核对 ${i + 1} / ${candidates.length}');
    final id = im['id'],
        raw = entries['assets/$id'],
        info = manifest['index'][id];
    if (id is! String ||
        !uuid.hasMatch(id) ||
        !visited.add(id) ||
        raw == null ||
        raw.isEmpty ||
        raw.length > 12 * 1024 * 1024 ||
        info is! Map ||
        info['bytes'] != raw.length ||
        info['sha256'] != sha256.convert(raw).toString() ||
        !['image/png', 'image/jpeg', 'image/webp'].contains(info['mime'])) {
      invalid++;
      continue;
    }
    final rel = relations[id] ?? _Relations();
    Map restored;
    try {
      restored = await api.putBytes(
        '/gallery/$id/restore?metadata=1',
        raw,
        mime: info['mime'],
      );
    } on ApiFailure catch (e) {
      if ([400, 404, 409, 410, 413, 415, 422].contains(e.status)) {
        rejected++;
        continue;
      }
      throw StateError('已核对 $files 张，导入中断。可重新选择同一备份继续。$e');
    }
    files++;
    if (restored['metadataPending'] != true) {
      existing++;
      cloudRefs += rel.count;
      continue;
    }
    final tags = im['tags'], name = _text(im['name'], 100);
    final label = name.isEmpty ? _text(restored['label'], 100) : name;
    final style = rel.styles
        .where((s) => (s['name'] as String).isNotEmpty)
        .firstOrNull;
    final materials = rel.uniqueMaterials;
    final data = {
      'label': label.isEmpty ? '历史生成图' : label,
      'favorite': im['favorite'] == true,
      'tags': tags is List
          ? tags
                .whereType<String>()
                .map((t) => _text(t, 50))
                .where((t) => t.isNotEmpty)
                .toSet()
                .take(30)
                .toList()
          : <String>[],
      'pickStatus': ['selected', 'revise', 'pending'].contains(im['pickStatus'])
          ? im['pickStatus']
          : 'pending',
      if (style != null) 'style': style,
      'materials': materials,
    };
    try {
      final result = await api.post('/gallery/$id/restore-metadata', data);
      if (result['applied'] == true) {
        metadata++;
        appliedRefs += (style == null ? 0 : 1) + materials.length;
      } else {
        existing++;
        cloudRefs += rel.count;
      }
    } on ApiFailure catch (e) {
      throw StateError('图片已核对 $files 张，资料未完成。可重新导入同一备份。$e');
    }
  }
  final missed =
      relations.values.fold<int>(0, (n, r) => n + r.count) -
      appliedRefs -
      cloudRefs;
  return [
    '已核对 $files 张生成图，恢复 $metadata 张的资料和 $appliedRefs 条款式、素材关联。',
    if (existing > 0) '$existing 张保留已有云端资料。',
    if (invalid > 0) '跳过 $invalid 张缺少原任务编号、文件或有效摘要的图片（包括本机编辑副本）。',
    if (rejected > 0) '跳过 $rejected 张服务器无法核对为本账号已结算原图的图片。',
    if (source > 0 || trashed > 0) '未上传 $source 张原图或自有素材、$trashed 张回收站或停用图片。',
    if (missed > 0) '未迁移 $missed 条关联，涉及跳过的图片、额外款式或重复素材分类。',
  ].join('');
}
