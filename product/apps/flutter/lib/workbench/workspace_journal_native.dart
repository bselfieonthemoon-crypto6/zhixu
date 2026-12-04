import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class WorkspaceJournal {
  WorkspaceJournal._(this.directory);

  final Directory directory;

  static Future<WorkspaceJournal> open(String scope) async {
    final root = await getApplicationSupportDirectory();
    final directory = Directory('${root.path}/workspace-v1/$scope');
    await directory.create(recursive: true);
    return WorkspaceJournal._(directory);
  }

  File get _draft => File('${directory.path}/draft.json');

  String? load() => _draft.existsSync() ? _draft.readAsStringSync() : null;

  void _write(File destination, String value) {
    final pending = File('${directory.path}/.${const Uuid().v4()}.json');
    try {
      pending.writeAsStringSync(value, flush: true);
      pending.renameSync(destination.path);
    } finally {
      if (pending.existsSync()) pending.deleteSync();
    }
  }

  void save(String value) => _write(_draft, value);

  File _submission(String work) {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(work)) {
      throw const FormatException('工作页编号不正确');
    }
    return File('${directory.path}/submission-$work.json');
  }

  String? loadSubmission(String work) {
    final file = _submission(work);
    return file.existsSync() ? file.readAsStringSync() : null;
  }

  void saveSubmission(String work, String value) =>
      _write(_submission(work), value);

  void removeSubmission(String work) {
    final file = _submission(work);
    if (file.existsSync()) file.deleteSync();
  }

  bool clearIfCurrent(String record) {
    if (load() != record) return false;
    _draft.deleteSync();
    return true;
  }

  Future<Uint8List?> readImage(String digest) async {
    final file = File('${directory.path}/$digest');
    return await file.exists() ? file.readAsBytes() : null;
  }

  Future<void> writeImage(String digest, Uint8List bytes) async {
    final file = File('${directory.path}/$digest');
    if (await file.exists()) return;
    final pending = File('${directory.path}/.${const Uuid().v4()}.image');
    try {
      await pending.writeAsBytes(bytes, flush: true);
      await pending.rename(file.path);
    } finally {
      if (await pending.exists()) await pending.delete();
    }
  }

  Future<void> removeImage(String digest) async {
    final file = File('${directory.path}/$digest');
    if (await file.exists()) await file.delete();
  }

  void protectUnsavedImages(bool needed) {}
}
