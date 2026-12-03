import 'reference_part_field.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';
import '../studio_theme.dart';
import 'draft.dart';
import 'creation_stage.dart' show previewWorkImage;
import 'workbench_actions.dart';

class DetailReferenceInput extends StatefulWidget {
  const DetailReferenceInput({
    super.key,
    required this.work,
    required this.remaining,
    required this.enabled,
    required this.onPickDevice,
    required this.onPickCloud,
    required this.onDrop,
    required this.onRemove,
    required this.onPartChanged,
    this.role = 'detailReferences',
    this.label = '细节参考图',
    this.fieldLabel = '对应部位',
    this.fieldHint = '输入自定义部位',
    this.includeNotes = false,
    this.maxLength = 100,
    this.onReplace,
    this.onMove,
    this.deviceLabel = '从设备选择',
  });

  final WorkDraft work;
  final String role, label, fieldLabel, fieldHint, deviceLabel;
  final bool includeNotes;
  final int remaining, maxLength;
  final Future<void> Function(WorkImage)? onReplace;
  final void Function(WorkImage, int)? onMove;
  final bool enabled;
  final Future<void> Function()? onPickDevice, onPickCloud;
  final Future<void> Function(List<DropItem> files)? onDrop;
  final ValueChanged<WorkImage> onRemove;
  final void Function(WorkImage image, String part) onPartChanged;

  List<WorkImage> get images => work.files[role] ?? const [];
  String get countLabel {
    final pending = images
        .where((image) => image.description.trim().isEmpty)
        .length;
    final count = '${images.length} / ${images.length + remaining} 张';
    return pending == 0 ? count : '$count · $pending 张待标注';
  }

  @override
  DetailReferenceInputState createState() => DetailReferenceInputState();
}

class DetailReferenceInputState extends State<DetailReferenceInput> {
  final managerKey = GlobalKey<_ManagementState>();
  late final sheetConfig = ValueNotifier(widget);
  bool open = false;
  ModalRoute<dynamic>? sheetRoute;

  @override
  void didUpdateWidget(DetailReferenceInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!open) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !open) return;
      if (oldWidget.work.id != widget.work.id) {
        closeSheet();
      } else {
        sheetConfig.value = widget;
      }
    });
  }

  void closeSheet() {
    final route = sheetRoute;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  @override
  void dispose() {
    if (open) WidgetsBinding.instance.addPostFrameCallback((_) => closeSheet());
    sheetConfig.dispose();
    super.dispose();
  }

  Future<void> openMissingPart() => manage(focusMissing: true);

  Future<void> manage({bool focusMissing = false}) async {
    if (open) {
      managerKey.currentState?.firstPending(focus: focusMissing);
      return;
    }
    sheetConfig.value = widget;
    setState(() => open = true);
    try {
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        constraints: const BoxConstraints(maxWidth: 680),
        builder: (c) {
          sheetRoute = ModalRoute.of(c);
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: FractionallySizedBox(
              heightFactor: .85,
              child: ValueListenableBuilder<DetailReferenceInput>(
                valueListenable: sheetConfig,
                builder: (_, input, __) => _ManagementSheet(
                  key: managerKey,
                  config: input,
                  focusMissing: focusMissing,
                ),
              ),
            ),
          );
        },
      );
    } finally {
      sheetRoute = null;
      if (mounted) setState(() => open = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final thumbs = widget.images.take(3).toList();
    return StudioListRow(
      child: _ReferenceDropZone(
        targetKey: ValueKey('input-drop:${widget.role}'),
        label: widget.label,
        enabled:
            !open &&
            widget.enabled &&
            widget.remaining > 0 &&
            widget.onDrop != null,
        remaining: widget.remaining,
        onDrop: (files) async {
          final work = widget.work;
          final before = widget.images.map((im) => im.id).toSet();
          await widget.onDrop?.call(files);
          if (mounted &&
              widget.work == work &&
              widget.images.any(
                (im) =>
                    !before.contains(im.id) && im.description.trim().isEmpty,
              )) {
            await manage();
          }
        },
        child: ListTile(
          onTap: (widget.enabled || thumbs.isNotEmpty) ? manage : null,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 4,
          ),
          leading: thumbs.isEmpty
              ? const Icon(Icons.add_photo_alternate_outlined)
              : SizedBox(
                  width:
                      34 * StudioStyle.thumbnailAspect +
                      2 +
                      (thumbs.length - 1) * 13,
                  height: 38,
                  child: Stack(
                    children: [
                      for (final (index, image) in thumbs.indexed)
                        Positioned(
                          left: index * 13.0,
                          top: 1,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: StudioStyle.surface,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(1),
                              child: _Thumb(image, 34),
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

class _ManagementSheet extends StatefulWidget {
  const _ManagementSheet({
    super.key,
    required this.config,
    required this.focusMissing,
  });
  final DetailReferenceInput config;
  final bool focusMissing;
  @override
  State<_ManagementSheet> createState() => _ManagementState();
}

class _ManagementState extends State<_ManagementSheet> {
  DetailReferenceInput get input => widget.config;
  List<WorkImage> get images => input.images;
  bool picking = false;
  late bool returnAfterAnnotation = widget.focusMissing;
  bool get editable => input.enabled && !picking;
  bool get canAdd => editable && input.remaining > 0;
  String? activeId, issue;
  late Set<String> knownIds;
  final fieldFocus = FocusNode();
  final scroller = ScrollController();
  WorkImage? get pending =>
      images.where((im) => im.description.trim().isEmpty).firstOrNull;
  WorkImage? get current => images.where((im) => im.id == activeId).firstOrNull;

  @override
  void initState() {
    super.initState();
    // Capture the initial list before the parent mutates the same draft.
    knownIds = images.map((im) => im.id).toSet();
    activeId = pending?.id;
    if (widget.focusMissing) requestPartFocus();
  }

  void requestPartFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && editable && current != null) fieldFocus.requestFocus();
    });
  }

  @override
  void didUpdateWidget(_ManagementSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    final hasNew = images.any(
      (im) => !knownIds.contains(im.id) && im.description.trim().isEmpty,
    );
    knownIds = images.map((im) => im.id).toSet();
    if (hasNew || (activeId != null && current == null)) {
      activeId = pending?.id;
      issue = null;
      toTop();
    }
  }

  void toTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroller.hasClients && scroller.offset > 0)
        scroller.jumpTo(0);
    });
  }

  void select(WorkImage? image, {bool focus = false}) {
    FocusScope.of(context).unfocus();
    setState(() {
      activeId = image?.id;
      issue = null;
    });
    toTop();
    if (focus) requestPartFocus();
  }

  void firstPending({bool focus = false}) {
    if (focus) returnAfterAnnotation = true;
    select(pending, focus: focus);
  }

  void advance(WorkImage image) {
    if (!editable || image.description.trim().isEmpty) return;
    final index = images.indexWhere((im) => im.id == image.id);
    if (index < 0) return;
    final ordered = [...images.skip(index + 1), ...images.take(index)];
    final next = ordered
        .where((im) => im.description.trim().isEmpty)
        .firstOrNull;
    if (next == null && returnAfterAnnotation) {
      FocusScope.of(context).unfocus();
      Navigator.pop(context);
    } else {
      select(next);
    }
  }

  Future<void> runPicker(Future<void> Function() action) async {
    if (!editable) return;
    FocusScope.of(context).unfocus();
    setState(() {
      picking = true;
      issue = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted)
        setState(
          () => issue = error is FormatException
              ? error.message.toString()
              : error.toString(),
        );
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  void remove(WorkImage image) {
    if (!mounted || !editable || !images.contains(image)) return;
    input.onRemove(image);
    if (current == null && activeId != null) select(pending);
  }

  Future<void> preview(WorkImage image) => previewWorkImage(
    context,
    image,
    onRemove: editable ? () => remove(image) : null,
  );

  Widget imageMenu(WorkImage im, int index) => PopupMenuButton<String>(
    tooltip: '参考图 ${index + 1} 的操作',
    enabled: editable,
    itemBuilder: (_) => [
      if (input.onReplace != null)
        const StudioMenuItem(value: 'replace', child: Text('替换参考')),
      if (input.onMove != null) ...[
        StudioMenuItem(
          value: 'up',
          enabled: index > 0,
          child: const Text('向前移动'),
        ),
        StudioMenuItem(
          value: 'down',
          enabled: index + 1 < images.length,
          child: const Text('向后移动'),
        ),
      ],
      const StudioMenuItem(value: 'remove', child: Text('移除参考')),
    ],
    onSelected: (action) {
      if (!editable || !images.contains(im)) return;
      switch (action) {
        case 'replace':
          runPicker(() => input.onReplace!(im));
        case 'up':
          input.onMove!(im, -1);
        case 'down':
          input.onMove!(im, 1);
        case 'remove':
          remove(im);
      }
    },
  );

  Widget overview() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        input.countLabel,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: StudioStyle.muted),
      ),
      const SizedBox(height: 12),
      WorkbenchActions(
        minWidth: 105,
        maxColumns: 2,
        children: [
          if (input.onPickDevice != null)
            OutlinedButton.icon(
              onPressed: canAdd ? () => runPicker(input.onPickDevice!) : null,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(input.deviceLabel),
            ),
          if (input.onPickCloud != null)
            OutlinedButton.icon(
              onPressed: canAdd ? () => runPicker(input.onPickCloud!) : null,
              icon: const Icon(Icons.cloud_outlined),
              label: const Text('历史记录'),
            ),
        ],
      ),
      if (images.isNotEmpty) const SizedBox(height: 12),
      for (final (i, im) in images.indexed)
        StudioListRow(
          child: ListTile(
            key: ValueKey('reference-list:${im.id}'),
            leading: Tooltip(
              message: '放大参考图 ${i + 1}',
              child: InkWell(onTap: () => preview(im), child: _Thumb(im, 44)),
            ),
            title: Text(
              im.file.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              im.description.trim().isEmpty ? '待标注' : im.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => select(im),
            trailing: imageMenu(im, i),
          ),
        ),
    ],
  );

  Widget annotate(WorkImage image) {
    final index = images.indexOf(image);
    final complete = images
        .where((im) => im.description.trim().isNotEmpty)
        .length;
    final label = input.fieldLabel.replaceAll('{n}', '${index + 1}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: StudioStyle.itemGap,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  '第 ${index + 1} / ${images.length} 张 · 已标注 $complete 张',
                ),
              ),
            ),
            TextButton(
              onPressed: () => select(null),
              child: const Text('全部图片'),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                image.file.name,
                style: Theme.of(context).textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            imageMenu(image, index),
          ],
        ),
        Tooltip(
          message: '放大参考图 ${index + 1}',
          child: InkWell(
            onTap: () => preview(image),
            child: SizedBox(
              height: MediaQuery.viewInsetsOf(context).bottom > 0 ? 86 : 144,
              child: Image.memory(
                image.file.bytes,
                fit: StudioStyle.thumbnailFit,
                cacheWidth: (400 * MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
                errorBuilder: (_, __, ___) =>
                    const Center(child: Icon(Icons.broken_image_outlined)),
              ),
            ),
          ),
        ),
        ReferencePartField(
          key: ValueKey('annotation-field:${image.id}'),
          value: image.description,
          focusNode: fieldFocus,
          includeNotes: input.includeNotes,
          enabled: editable,
          maxLength: input.maxLength,
          label: label,
          hint: input.fieldHint,
          onChanged: (value) {
            input.onPartChanged(image, value);
            setState(() {});
          },
          onPreset: () => advance(image),
          onSubmitted: () => advance(image),
        ),
      ],
    );
  }

  @override
  void dispose() {
    fieldFocus.dispose();
    scroller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = current;
    final morePending = images.any(
      (im) => im.id != image?.id && im.description.trim().isEmpty,
    );
    return SafeArea(
      top: false,
      child: _ReferenceDropZone(
        targetKey: ValueKey('managed-sheet-drop:${input.role}'),
        label: input.label,
        enabled: canAdd && input.onDrop != null,
        remaining: input.remaining,
        onDrop: (files) => runPicker(() => input.onDrop!(files)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      image == null ? '管理${input.label}' : '标注${input.label}',
                      style: StudioStyle.sectionTitle(context),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      image != null && pending != null ? '稍后继续' : '完成',
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: scroller,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (issue != null)
                      Semantics(
                        liveRegion: true,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            issue!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ),
                    image == null ? overview() : annotate(image),
                  ],
                ),
              ),
            ),
            if (image != null && editable)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: FilledButton(
                  onPressed: image.description.trim().isEmpty
                      ? null
                      : () => advance(image),
                  child: Text(morePending ? '下一张' : '完成标注'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.image, this.height);
  final WorkImage image;
  final double height;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: SizedBox(
      width: height * StudioStyle.thumbnailAspect,
      height: height,
      child: Image.memory(
        image.file.bytes,
        cacheWidth:
            (height *
                    StudioStyle.thumbnailAspect *
                    MediaQuery.devicePixelRatioOf(context))
                .ceil(),
        fit: StudioStyle.thumbnailFit,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined),
      ),
    ),
  );
}

class _ReferenceDropZone extends StatefulWidget {
  const _ReferenceDropZone({
    this.targetKey,
    required this.label,
    required this.enabled,
    required this.remaining,
    required this.onDrop,
    required this.child,
  });
  final Key? targetKey;
  final String label;
  final bool enabled;
  final int remaining;
  final Future<void> Function(List<DropItem>) onDrop;
  final Widget child;
  @override
  State<_ReferenceDropZone> createState() => _DropState();
}

class _DropState extends State<_ReferenceDropZone> {
  bool hovered = false, dropping = false;
  @override
  Widget build(BuildContext context) {
    final active =
        widget.enabled && !dropping && ModalRoute.isCurrentOf(context) != false;
    return DropTarget(
      key: widget.targetKey,
      enable: active,
      onDragEntered: (_) => setState(() => hovered = true),
      onDragExited: (_) {
        if (mounted && hovered) setState(() => hovered = false);
      },
      onDragDone: (event) async {
        if (!active || dropping || event.files.isEmpty) return;
        setState(() {
          hovered = false;
          dropping = true;
        });
        try {
          if (event.files.length > widget.remaining)
            throw FormatException('${widget.label}还可添加 ${widget.remaining} 张');
          await widget.onDrop(event.files);
        } catch (error) {
          if (mounted) _showError(context, error);
        } finally {
          if (mounted) setState(() => dropping = false);
        }
      },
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

void _showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        error is FormatException ? error.message : error.toString(),
      ),
    ),
  );
}
