import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'sketch_paste_stub.dart'
    if (dart.library.js_interop) 'sketch_paste_web.dart';

/// Accept image pastes in the active sketch work page. Key by work page id
/// so that an outstanding clipboard read cannot modify another draft.
class SketchPasteArea extends StatefulWidget {
  const SketchPasteArea({
    super.key,
    required this.enabled,
    required this.onImage,
    required this.onError,
    required this.child,
  });
  final bool enabled;
  final void Function(String role, String name, Uint8List bytes) onImage;
  final ValueChanged<String> onError;
  final Widget child;
  @override
  State<SketchPasteArea> createState() => _SketchPasteAreaState();
}

class _SketchPasteAreaState extends State<SketchPasteArea> {
  String target = 'sketch';
  ModalRoute<dynamic>? route;
  late final VoidCallback detach;
  bool reading = false;
  bool get active => mounted && widget.enabled && (route?.isCurrent ?? true);
  @override
  void initState() {
    super.initState();
    detach = listenForSketchPaste((name, read) {
      if (!active || reading) return false;
      consume(target, name, read);
      return true;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    route = ModalRoute.of(context);
  }

  Future<void> consume(
    String role,
    String name,
    Future<Uint8List> Function() read,
  ) async {
    reading = true;
    try {
      final bytes = await read();
      if (active) widget.onImage(role, name, bytes);
    } on FormatException catch (e) {
      if (active) widget.onError(e.message);
    } catch (_) {
      if (active) widget.onError('读取剪贴板图片失败，请从设备选择图片');
    } finally {
      reading = false;
    }
  }

  @override
  void dispose() {
    detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Makes this slot the paste destination when hovered, touched or focused.
class SketchPasteSlot extends StatelessWidget {
  const SketchPasteSlot({super.key, required this.role, required this.child});
  final String role;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return child;
    void activate() =>
        context.findAncestorStateOfType<_SketchPasteAreaState>()?.target = role;
    return MouseRegion(
      onEnter: (_) => activate(),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => activate(),
        child: Focus(
          canRequestFocus: false,
          onFocusChange: (active) {
            if (active) activate();
          },
          child: child,
        ),
      ),
    );
  }
}
