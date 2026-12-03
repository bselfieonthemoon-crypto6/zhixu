import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

class GeneratedImageStore {
  GeneratedImageStore(this.scope);
  final String scope;
  static Future<web.IDBDatabase>? _opening;
  static Future<web.IDBDatabase> _db() =>
      _opening ??= _open().onError((Object e, StackTrace stack) {
        _opening = null;
        Error.throwWithStackTrace(e, stack);
      });

  static Future<web.IDBDatabase> _open() {
    final result = Completer<web.IDBDatabase>();
    final request = web.window.indexedDB.open('zhixu-generated-v1', 1);
    request.onupgradeneeded = ((web.Event _) {
      (request.result as web.IDBDatabase).createObjectStore('images');
    }).toJS;
    request.onsuccess = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (result.isCompleted) {
        db.close();
        return;
      }
      db.onversionchange = ((web.Event _) {
        db.close();
        _opening = null;
      }).toJS;
      result.complete(db);
    }).toJS;
    void unavailable(web.Event _) {
      if (!result.isCompleted) result.completeError(StateError('本机图片缓存不可用'));
    }

    request.onerror = unavailable.toJS;
    request.onblocked = unavailable.toJS;
    return result.future;
  }

  web.IDBKeyRange get range =>
      web.IDBKeyRange.bound('$scope/'.toJS, '$scope/~'.toJS);
  Future<JSAny?> _read(
    web.IDBRequest Function(web.IDBObjectStore) action,
  ) async {
    final tx = (await _db()).transaction('images'.toJS, 'readonly');
    final request = action(tx.objectStore('images'));
    final result = Completer<JSAny?>();
    request.onsuccess = ((web.Event _) => result.complete(request.result)).toJS;
    request.onerror = ((web.Event _) => result.completeError(
      StateError('读取本机图片缓存失败'),
    )).toJS;
    return result.future;
  }

  Future<void> _write(void Function(web.IDBObjectStore) action) async {
    final tx = (await _db()).transaction('images'.toJS, 'readwrite');
    final done = Completer<void>();
    tx.oncomplete = ((web.Event _) => done.complete()).toJS;
    tx.onabort = ((web.Event _) => done.completeError(
      StateError('写入本机图片缓存失败'),
    )).toJS;
    action(tx.objectStore('images'));
    await done.future;
  }

  Future<Uint8List?> read(String key) async =>
      (await _read((s) => s.get('$scope/$key'.toJS)) as JSUint8Array?)?.toDart;
  Future<bool> contains(String key) async =>
      (await _read((s) => s.count('$scope/$key'.toJS)) as JSNumber).toDartInt !=
      0;
  Future<Set<String>> keys() async {
    final keys = await _read((s) => s.getAllKeys(range)) as JSArray<JSString>;
    return keys.toDart.map((k) => k.toDart.substring(scope.length + 1)).toSet();
  }

  Future<void> write(String key, Uint8List bytes) =>
      _write((s) => s.put(bytes.toJS, '$scope/$key'.toJS));
  Future<void> remove(String key) =>
      _write((s) => s.delete('$scope/$key'.toJS));
  Future<void> clear() => _write((s) => s.delete(range));
}
