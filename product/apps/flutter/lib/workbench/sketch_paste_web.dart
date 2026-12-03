import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

void Function() listenForSketchPaste(
  bool Function(String name, Future<Uint8List> Function() read) accept,
) {
  final listener = ((web.ClipboardEvent event) {
    final files = event.clipboardData?.files;
    if (files == null || event.defaultPrevented) return;
    for (var i = 0; i < files.length; i++) {
      final file = files.item(i);
      if (file == null || !file.type.startsWith('image/')) continue;
      final handled = accept(file.name, () async {
        if (file.size > 12 * 1024 * 1024)
          throw const FormatException('单张图片不能超过 12 MB');
        if (!{'image/png', 'image/jpeg', 'image/webp'}.contains(file.type)) {
          throw const FormatException('请粘贴 PNG、JPG 或 WebP 图片');
        }
        return (await file.arrayBuffer().toDart).toDart.asUint8List();
      });
      if (handled) event.preventDefault();
      return;
    }
  }).toJS;
  web.window.addEventListener('paste', listener, true.toJS);
  return () => web.window.removeEventListener('paste', listener, true.toJS);
}
