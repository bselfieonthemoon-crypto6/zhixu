import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';
import '../studio_theme.dart';
import 'draft.dart';

/// Keeps a multi-image role compact while presenting its existing editor in a sheet.
class ManagedImageInput extends StatefulWidget {
  const ManagedImageInput({
    super.key,
    required this.label,
    required this.role,
    required this.images,
    required this.editor,
    this.locked = false,
    this.limit = 6,
    this.onDrop,
  });

  final String label, role;
  final List<WorkImage> images;
  final Widget editor;
  final bool locked;
  final int limit;
  final Future<void> Function(List<DropItem> files)? onDrop;

  String get countLabel =>
      '${images.length} / $limit 张${locked ? ' · 已锁定' : ''}';

  @override
  ManagedImageInputState createState() => ManagedImageInputState();
}

class ManagedImageInputState extends State<ManagedImageInput> {
  late final config = ValueNotifier(widget);
  ModalBottomSheetRoute<void>? sheet;

  @override
  void didUpdateWidget(ManagedImageInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (sheet == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && sheet != null) config.value = widget;
    });
  }

  @override
  void dispose() {
    final route = sheet;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    config.dispose();
    super.dispose();
  }

  Future<void> manage() async {
    if (sheet != null) return;
    final navigator = Navigator.of(context);
    config.value = widget;
    final route = ModalBottomSheetRoute<void>(
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 680),
      modalBarrierColor:
          Theme.of(context).bottomSheetTheme.modalBarrierColor ??
          Colors.black54,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: FractionallySizedBox(
          heightFactor: .85,
          child: SafeArea(
            top: false,
            child: ValueListenableBuilder<ManagedImageInput>(
              valueListenable: config,
              builder: (_, input, __) => ScaffoldMessenger(
                child: Scaffold(
                  resizeToAvoidBottomInset: false,
                  backgroundColor: Colors.transparent,
                  body: _ImageDropArea(
                    targetKey: ValueKey('managed-sheet-drop:${input.role}'),
                    input: input,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '管理${input.label}',
                                      style: StudioStyle.sectionTitle(c),
                                    ),
                                    Text(
                                      input.countLabel,
                                      style: Theme.of(c).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(c),
                                child: const Text('完成'),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            child: input.editor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    setState(() => sheet = route);
    try {
      await navigator.push(route);
    } finally {
      if (mounted) setState(() => sheet = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    final thumbs = images.take(3).toList();
    const height = 40.0, width = height * StudioStyle.thumbnailAspect;
    return StudioListRow(
      child: _ImageDropArea(
        targetKey: ValueKey('input-drop:${widget.role}'),
        enabled: sheet == null,
        input: widget,
        child: ListTile(
          onTap: manage,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 4,
          ),
          leading: thumbs.isEmpty
              ? const Icon(Icons.add_photo_alternate_outlined)
              : SizedBox(
                  width: width + (thumbs.length - 1) * 13,
                  height: height,
                  child: Stack(
                    children: [
                      for (final (index, im) in thumbs.indexed)
                        Positioned(
                          left: index * 13,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.memory(
                              im.file.bytes,
                              width: width,
                              height: height,
                              fit: StudioStyle.thumbnailFit,
                              cacheWidth:
                                  (width *
                                          MediaQuery.devicePixelRatioOf(
                                            context,
                                          ))
                                      .ceil(),
                              excludeFromSemantics: true,
                              errorBuilder: (_, __, ___) => const SizedBox(
                                width: width,
                                height: height,
                                child: Icon(Icons.broken_image_outlined),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
          title: Text(widget.label),
          subtitle: Text(widget.countLabel),
          trailing: const Icon(Icons.chevron_right),
        ),
      ),
    );
  }
}

class _ImageDropArea extends StatefulWidget {
  const _ImageDropArea({
    required this.targetKey,
    required this.input,
    required this.child,
    this.enabled = true,
  });

  final Key targetKey;
  final ManagedImageInput input;
  final Widget child;
  final bool enabled;

  @override
  State<_ImageDropArea> createState() => _ImageDropAreaState();
}

class _ImageDropAreaState extends State<_ImageDropArea> {
  bool hovered = false, dropping = false;

  bool get enabled =>
      widget.enabled &&
      !dropping &&
      !widget.input.locked &&
      widget.input.onDrop != null &&
      widget.input.images.length < widget.input.limit;

  Future<void> accept(DropDoneDetails event) async {
    if (!enabled ||
        event.files.isEmpty ||
        ModalRoute.isCurrentOf(context) == false)
      return;
    setState(() {
      hovered = false;
      dropping = true;
    });
    final input = widget.input;
    try {
      final room = input.limit - input.images.length;
      if (event.files.length > room) {
        throw FormatException('${input.label}还可添加 $room 张');
      }
      await input.onDrop!(event.files);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException ? error.message : error.toString(),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => dropping = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = enabled && ModalRoute.isCurrentOf(context) != false;
    if (!active) hovered = false;
    return DropTarget(
      key: widget.targetKey,
      enable: active,
      onDragEntered: (_) => setState(() => hovered = true),
      onDragExited: (_) {
        if (mounted && hovered) setState(() => hovered = false);
      },
      onDragDone: accept,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(StudioStyle.panelRadius),
          color: active && hovered
              ? StudioStyle.lilac.withValues(alpha: .28)
              : null,
        ),
        child: widget.child,
      ),
    );
  }
}
