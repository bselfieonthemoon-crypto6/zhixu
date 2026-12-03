import '../dialog_buttons.dart';
import 'package:material_ui/material_ui.dart';
import '../module_buttons.dart';
import '../studio_theme.dart';
import 'draft.dart';
import 'image_editor_surface.dart';
import 'selection_editor.dart';

typedef StageImage = ({String role, String label, WorkImage image});

/// The stage uses only the inputs visible in this tool's current mode. Switching
/// the preview never replaces the primary input or changes the submitted spec.
List<StageImage> stageImages(WorkDraft work) {
  final images = <StageImage>[];
  for (final slot in work.slots) {
    final role = slot['id'] as String, label = slot['label'] as String;
    final files = work.files[role] ?? const <WorkImage>[];
    for (var i = 0; i < files.length; i++) {
      final source = role == work.primaryRole && i == 0 ? work.source : null;
      images.add((role: role, label: label, image: source ?? files[i]));
    }
  }
  if (work.refImage case final reference?) {
    if (!images.any((v) => v.image.id == reference.id)) {
      images.add((role: '', label: '参考细节', image: reference));
    }
  }
  return images;
}

Future<void> previewWorkImage(
  BuildContext context,
  WorkImage image, {
  VoidCallback? onRemove,
}) => showImageEditor<void>(
  context: context,
  builder: (c) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                image.file.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(c).textTheme.titleMedium,
              ),
            ),
            if (onRemove != null)
              IconButton(
                tooltip: '从工作页移除',
                color: Theme.of(c).colorScheme.error,
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: c,
                    builder: (dialog) => AlertDialog(
                      title: const Text('从工作页移除图片？'),
                      content: Text(
                        image.file.galleryId != null
                            ? '从工作页移除「${image.file.name}」。生成记录中的图片将保留。'
                            : '从工作页移除「${image.file.name}」。',
                      ),
                      actions: [
                        DialogButtons(
                          children: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialog),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(dialog, true),
                              child: const Text('移除'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                  if (ok == true && c.mounted) {
                    onRemove();
                    Navigator.pop(c);
                  }
                },
              ),
            CloseButton(onPressed: () => Navigator.pop(c)),
          ],
        ),
      ),
      Expanded(
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 6,
          child: Center(
            child: Image.memory(image.file.bytes, fit: BoxFit.contain),
          ),
        ),
      ),
    ],
  ),
);

class CreationStage extends StatefulWidget {
  final List<StageImage> images;
  final WorkDraft work;
  final bool mobile;
  final VoidCallback? upload, cloud;
  final bool showRegions;
  final VoidCallback? Function(StageImage entry)? remove;
  final Widget Function(String role, Widget child) dragSurface;
  const CreationStage({
    super.key,
    required this.images,
    required this.work,
    required this.mobile,
    required this.upload,
    required this.cloud,
    this.showRegions = false,
    this.remove,
    required this.dragSurface,
  });
  @override
  State<CreationStage> createState() => _CreationStageState();
}

class _CreationStageState extends State<CreationStage> {
  (String, String)? selected;

  Future<void> enlarge(StageImage entry) => previewWorkImage(
    context,
    entry.image,
    onRemove: widget.remove?.call(entry),
  );

  @override
  Widget build(BuildContext context) {
    final work = widget.work, images = widget.images;
    final entry =
        images.where((e) => (e.role, e.image.id) == selected).firstOrNull ??
        images.firstOrNull;
    final primary = work.slots.first;
    final h = MediaQuery.sizeOf(context).height;
    final height = entry == null
        ? (widget.mobile ? 160.0 : 240.0)
        : (h * (widget.mobile ? .35 : .48)).clamp(
            widget.mobile ? 235.0 : 316.0,
            widget.mobile ? 360.0 : 540.0,
          );
    return widget.dragSurface(
      entry?.role ?? primary['id'],
      StudioPanel(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              key: const ValueKey('creation-stage-image'),
              height: entry == null ? null : height,
              constraints: BoxConstraints(minHeight: height),
              color: StudioStyle.lilacSoft,
              child: entry == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.add_photo_alternate_outlined,
                              size: 28,
                              color: StudioStyle.muted,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              primary['label'],
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 12),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 300),
                              child: ModuleButtons(
                                maxColumns: 2,
                                minWidth: 98,
                                children: [
                                  FilledButton.icon(
                                    onPressed: widget.upload,
                                    icon: const Icon(Icons.add, size: 18),
                                    label: const Text('上传图片'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: widget.cloud,
                                    icon: const Icon(
                                      Icons.cloud_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('历史记录'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : Semantics(
                      button: true,
                      label: '放大${entry.label}',
                      child: InkWell(
                        onTap: () => enlarge(entry),
                        child: LayoutBuilder(
                          builder: (_, box) => FittedBox(
                            fit: StudioStyle.thumbnailFit,
                            clipBehavior: Clip.hardEdge,
                            child: SizedBox(
                              width: box.maxWidth,
                              height: box.maxWidth / entry.image.aspect,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.memory(
                                    entry.image.file.bytes,
                                    fit: StudioStyle.thumbnailFit,
                                    excludeFromSemantics: true,
                                  ),
                                  if (widget.showRegions &&
                                      entry.role == work.primaryRole)
                                    RegionOverlay(work.selections),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
            if (entry != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: entry.label,
                              style: const TextStyle(color: StudioStyle.muted),
                            ),
                            TextSpan(text: '  ·  ${entry.image.file.name}'),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    IconButton(
                      tooltip: '放大${entry.label}',
                      icon: const Icon(Icons.open_in_full, size: 19),
                      onPressed: () => enlarge(entry),
                    ),
                  ],
                ),
              ),
            if (images.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (index, v) in images.indexed)
                        Padding(
                          padding: EdgeInsets.only(left: index == 0 ? 0 : 8),
                          child: Tooltip(
                            message: '${v.label} · ${v.image.file.name}',
                            child: Semantics(
                              selected: v == entry,
                              button: true,
                              label: '预览${v.label} ${index + 1}',
                              child: InkWell(
                                onTap: () => setState(
                                  () => selected = (v.role, v.image.id),
                                ),
                                borderRadius: BorderRadius.circular(
                                  StudioStyle.controlRadius,
                                ),
                                child: SizedBox(
                                  width: 48,
                                  height: 48 / StudioStyle.thumbnailAspect,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(
                                      StudioStyle.controlRadius,
                                    ),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        ColoredBox(
                                          color: v == entry
                                              ? StudioStyle.lilacSoft
                                              : StudioStyle.canvas,
                                          child: Image.memory(
                                            v.image.file.bytes,
                                            fit: StudioStyle.thumbnailFit,
                                            excludeFromSemantics: true,
                                          ),
                                        ),
                                        if (v == entry)
                                          const Positioned(
                                            top: 2,
                                            right: 2,
                                            child: CircleAvatar(
                                              radius: 8,
                                              backgroundColor: StudioStyle.ink,
                                              child: Icon(
                                                Icons.check,
                                                size: 12,
                                                color: StudioStyle.onDark,
                                              ),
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
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
