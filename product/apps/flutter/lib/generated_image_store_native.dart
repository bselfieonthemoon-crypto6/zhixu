import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class GeneratedImageStore {
  GeneratedImageStore(this.scope);
  final String scope;
  Future<Directory> directory() async => Directory(
    '${(await getApplicationCacheDirectory()).path}/zhixu-generated-v1/$scope',
  );

  Future<Uint8List?> read(String key) async {
    final file = File('${(await directory()).path}/$key');
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  Future<bool> contains(String key) async =>
      File('${(await directory()).path}/$key').exists();

  Future<Set<String>> keys() async {
    final dir = await directory();
    if (!await dir.exists()) return {};
    return dir
        .list(followLinks: false)
        .where((f) => f is File)
        .map((f) => f.uri.pathSegments.last)
        .where((name) => !name.startsWith('.'))
        .toSet();
  }

  Future<void> write(String key, Uint8List bytes) async {
    final dir = await directory();
    await dir.create(recursive: true);
    final temp = File('${dir.path}/.${const Uuid().v4()}');
    try {
      await temp.writeAsBytes(bytes);
      await temp.rename('${dir.path}/$key');
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<void> remove(String key) async {
    final file = File('${(await directory()).path}/$key');
    if (await file.exists()) await file.delete();
  }

  Future<void> clear() async {
    final dir = await directory();
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
