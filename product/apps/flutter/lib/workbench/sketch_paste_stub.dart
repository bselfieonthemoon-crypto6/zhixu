import 'dart:typed_data';

void Function() listenForSketchPaste(
  bool Function(String name, Future<Uint8List> Function() read) accept,
) => () {};
