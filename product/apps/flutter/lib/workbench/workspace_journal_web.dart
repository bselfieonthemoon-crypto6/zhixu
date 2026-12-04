import 'dart:typed_data';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../generated_image_store_web.dart';

class WorkspaceJournal {
  WorkspaceJournal._(String scope)
    : _key = 'zhixu.workspace-v1.$scope',
      _images = GeneratedImageStore('workspace-v1-$scope');

  final String _key;
  final GeneratedImageStore _images;
  JSFunction? _unloadGuard;

  static Future<WorkspaceJournal> open(String scope) async =>
      WorkspaceJournal._(scope);

  String? load() => web.window.localStorage.getItem(_key);

  void save(String value) => web.window.localStorage.setItem(_key, value);

  String? loadSubmission(String work) =>
      web.window.localStorage.getItem('$_key.pending.$work');

  void saveSubmission(String work, String value) =>
      web.window.localStorage.setItem('$_key.pending.$work', value);

  void removeSubmission(String work) =>
      web.window.localStorage.removeItem('$_key.pending.$work');

  bool clearIfCurrent(String record) {
    if (load() != record) return false;
    web.window.localStorage.removeItem(_key);
    return true;
  }

  Future<Uint8List?> readImage(String digest) => _images.read(digest);

  Future<void> writeImage(String digest, Uint8List bytes) async {
    if (!await _images.contains(digest)) await _images.write(digest, bytes);
  }

  Future<void> removeImage(String digest) => _images.remove(digest);

  void protectUnsavedImages(bool needed) {
    if (needed && _unloadGuard == null) {
      final guard = ((web.BeforeUnloadEvent event) {
        event.preventDefault();
        event.returnValue = ' '; // Legacy browsers use the return value.
      }).toJS;
      _unloadGuard = guard;
      web.window.addEventListener('beforeunload', guard);
    } else if (!needed) {
      final guard = _unloadGuard;
      if (guard != null) web.window.removeEventListener('beforeunload', guard);
      _unloadGuard = null;
    }
  }
}
