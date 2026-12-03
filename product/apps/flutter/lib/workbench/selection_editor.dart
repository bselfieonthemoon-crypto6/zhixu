import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import '../module_buttons.dart';
import '../studio_theme.dart' show StudioStyle, StudioMenuItem;
import 'creation_stage.dart' show previewWorkImage;
import 'draft.dart';
import 'image_editor_surface.dart';

class RegionOverlay extends StatelessWidget {
  final List<Selection> items;
  final int selected;
  const RegionOverlay(this.items, {this.selected = -1, super.key});
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: _Boxes([for (final item in items) item.box], selected),
    ),
  );
}

class _Boxes extends CustomPainter {
  final List<Rect> boxes;
  final int selected;
  _Boxes(this.boxes, this.selected);
  @override
  void paint(Canvas c, Size size) {
    for (final (i, b) in boxes.indexed) {
      final rect = Rect.fromLTRB(
        b.left * size.width,
        b.top * size.height,
        b.right * size.width,
        b.bottom * size.height,
      );
      c.drawRect(rect, Paint()..color = const Color(0x38d4fb48));
      final stroke = Paint()
        ..color = i == selected ? Colors.deepPurple : const Color(0xff334215)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      final path = Path()..addRect(rect);
      for (final m in path.computeMetrics()) {
        for (double d = 0; d < m.length; d += 7)
          c.drawPath(m.extractPath(d, d + 4), stroke);
      }
      for (final corner in [rect.topLeft, rect.bottomRight]) {
        final r = Rect.fromCenter(center: corner, width: 6, height: 6);
        c.drawRect(r, Paint()..color = const Color(0xffd9fc76));
        c.drawRect(r, stroke);
      }
      final label = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      const diameter = 20.0;
      if (size.width >= diameter && size.height >= diameter) {
        final origin = Offset(
          rect.left.clamp(0, size.width - diameter).toDouble(),
          rect.top.clamp(0, size.height - diameter).toDouble(),
        );
        final badge = RRect.fromRectAndRadius(
          origin & const Size.square(diameter),
          const Radius.circular(5),
        );
        c.drawRRect(
          badge,
          Paint()
            ..color = i == selected
                ? Colors.deepPurple
                : const Color(0xff334215),
        );
        label.paint(
          c,
          origin +
              Offset(
                (diameter - label.width) / 2,
                (diameter - label.height) / 2,
              ),
        );
      }
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_Boxes old) => true;
}

class SelectionEditor extends StatefulWidget {
  final WorkImage image;
  final List<Selection> regions;
  final String note;
  final Future<WorkImage?> Function() pick;
  final bool allowReference, focusInitialNote;
  final int maxRegions;
  final int? initialSelection;
  final String title;
  const SelectionEditor({
    required this.image,
    required this.regions,
    required this.note,
    required this.pick,
    required this.allowReference,
    this.maxRegions = 8,
    this.initialSelection,
    this.focusInitialNote = false,
    this.title = "框选修改部位",
    super.key,
  });
  @override
  State<SelectionEditor> createState() => _SelectionEditorState();
}

class _SelectionEditorState extends State<SelectionEditor> {
  late var items = widget.regions.map((v) => v.copy()).toList();
  final history = <List<Selection>>[];
  late int selected =
      widget.initialSelection != null &&
          widget.initialSelection! >= 0 &&
          widget.initialSelection! < items.length
      ? widget.initialSelection!
      : -1;
  bool pickingReference = false;
  String? referenceError;
  int? pointer;
  Offset? start;
  Rect? prior;
  String action = '';
  void checkpoint() {
    history.add(items.map((v) => v.copy()).toList());
    if (history.length > 30) history.removeAt(0);
  }

  Future<void> pickRegionReference(Selection item) async {
    if (pickingReference) return;
    setState(() {
      pickingReference = true;
      referenceError = null;
    });
    try {
      final image = await widget.pick();
      if (!mounted || image == null || !items.contains(item)) return;
      setState(() {
        checkpoint();
        item.reference = image;
      });
    } catch (error) {
      if (mounted) setState(() => referenceError = error.toString());
    } finally {
      if (mounted) setState(() => pickingReference = false);
    }
  }

  void removeReference(Selection item) {
    if (!mounted || !items.contains(item) || item.reference == null) return;
    setState(() {
      checkpoint();
      item.reference = null;
      referenceError = null;
    });
  }

  Widget referenceRow(Selection item) {
    final image = item.reference;
    if (image == null) {
      return TextButton.icon(
        onPressed: pickingReference ? null : () => pickRegionReference(item),
        icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
        label: const Text('添加选区参考图'),
      );
    }
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        image.file.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: const Text('选区参考图'),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.memory(
          image.file.bytes,
          width: 40 * StudioStyle.thumbnailAspect,
          height: 40,
          fit: StudioStyle.thumbnailFit,
        ),
      ),
      onTap: pickingReference
          ? null
          : () => previewWorkImage(
              context,
              image,
              onRemove: () => removeReference(item),
            ),
      trailing: PopupMenuButton<String>(
        tooltip: '选区参考图操作',
        enabled: !pickingReference,
        itemBuilder: (_) => const [
          StudioMenuItem(value: 'replace', child: Text('替换参考图')),
          StudioMenuItem(value: 'remove', child: Text('移除参考')),
        ],
        onSelected: (action) {
          if (action == 'replace') {
            pickRegionReference(item);
          } else {
            removeReference(item);
          }
        },
      ),
    );
  }

  Widget selectionDetails(Selection item) => Material(
    key: ValueKey('selection-details:${item.id}'),
    color: StudioStyle.rowFill,
    borderRadius: BorderRadius.circular(StudioStyle.panelRadius),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '选区 ${selected + 1} · 修改要求',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          TextFormField(
            initialValue: item.note,
            autofocus:
                widget.focusInitialNote && selected == widget.initialSelection,
            minLines: 2,
            maxLines: 5,
            maxLength: 600,
            decoration: const InputDecoration(
              hintText: '例如：移除门襟最上方的纽扣，保留底布纹理',
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: 8),
            ),
            onChanged: (value) => item.note = value,
          ),
          referenceRow(item),
          if (referenceError != null)
            Text(
              referenceError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
  );

  Offset position(Offset local, Size size) => Offset(
    (local.dx / size.width).clamp(0, 1),
    (local.dy / size.height).clamp(0, 1),
  );
  int hit(Offset p) => items.lastIndexWhere((v) => v.box.contains(p));
  void begin(Offset p, Size size) {
    checkpoint();
    start = p;
    final corner = items.lastIndexWhere(
      (item) =>
          (p.dx - item.box.right).abs() * size.width < 12 &&
          (p.dy - item.box.bottom).abs() * size.height < 12,
    );
    selected = corner >= 0 ? corner : hit(p);
    if (selected >= 0) {
      prior = items[selected].box;
      action =
          (p.dx - prior!.right).abs() * size.width < 24 &&
              (p.dy - prior!.bottom).abs() * size.height < 24
          ? 'resize'
          : 'move';
    } else if (items.length < widget.maxRegions) {
      items.add(Selection(Rect.fromPoints(p, p), widget.note));
      selected = items.length - 1;
      action = 'draw';
    } else {
      action = '';
    }
    setState(() {});
  }

  void update(Offset p) {
    if (action.isEmpty || selected < 0) return;
    final delta = p - start!;
    final box = switch (action) {
      'draw' => Rect.fromPoints(start!, p),
      'move' => Rect.fromLTWH(
        (prior!.left + delta.dx).clamp(0, 1 - prior!.width),
        (prior!.top + delta.dy).clamp(0, 1 - prior!.height),
        prior!.width,
        prior!.height,
      ),
      _ => Rect.fromLTRB(
        prior!.left,
        prior!.top,
        p.dx.clamp(prior!.left + .01, 1),
        p.dy.clamp(prior!.top + .01, 1),
      ),
    };
    setState(() => items[selected].box = box);
  }

  void finish() {
    if (selected >= 0 &&
        (items[selected].box.width < .01 || items[selected].box.height < .01)) {
      items.removeAt(selected);
      selected = -1;
    }
    action = '';
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => ImageEditorPanel(
    title: widget.title,
    child: SizedBox(
      width: 500,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: StudioStyle.groupGap,
        children: [
          const Text('拖出选区，拖动框内移动，拖动右下角调整大小。'),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .43,
            ),
            child: Center(
              child: AspectRatio(
                aspectRatio: widget.image.aspect,
                child: LayoutBuilder(
                  builder: (context, c) {
                    final size = c.biggest;
                    return RawGestureDetector(
                      gestures: {
                        EagerGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              EagerGestureRecognizer
                            >(EagerGestureRecognizer.new, (_) {}),
                      },
                      child: Listener(
                        key: const ValueKey('selection-drawing-surface'),
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (e) {
                          if (pointer != null || e.buttons != kPrimaryButton)
                            return;
                          pointer = e.pointer;
                          begin(position(e.localPosition, size), size);
                        },
                        onPointerMove: (e) {
                          if (pointer == e.pointer)
                            update(position(e.localPosition, size));
                        },
                        onPointerUp: (e) {
                          if (pointer != e.pointer) return;
                          update(position(e.localPosition, size));
                          pointer = null;
                          finish();
                        },
                        onPointerCancel: (e) {
                          if (pointer != e.pointer) return;
                          pointer = null;
                          action = '';
                          if (history.isNotEmpty)
                            setState(() {
                              items = history.removeLast();
                              selected = -1;
                            });
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(
                              color: const Color(0xffe1d5f9),
                              child: Image.memory(
                                widget.image.file.bytes,
                                fit: BoxFit.fill,
                              ),
                            ),
                            RegionOverlay(items, selected: selected),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          ModuleButtons(
            minWidth: 84,
            children: [
              TextButton.icon(
                label: const Text('撤销'),
                onPressed: history.isEmpty
                    ? null
                    : () => setState(() {
                        items = history.removeLast();
                        selected = -1;
                      }),
                icon: const Icon(Icons.undo),
              ),
              TextButton.icon(
                label: const Text('删除选区'),
                onPressed: selected < 0
                    ? null
                    : () => setState(() {
                        checkpoint();
                        items.removeAt(selected);
                        selected = -1;
                      }),
                icon: const Icon(Icons.delete_outline),
              ),
              TextButton(
                onPressed: items.isEmpty
                    ? null
                    : () => setState(() {
                        checkpoint();
                        items.clear();
                        selected = -1;
                      }),
                child: const Text('清空'),
              ),
            ],
          ),
          Text('${items.length} / ${widget.maxRegions} 处'),
          if (selected >= 0 && widget.allowReference)
            selectionDetails(items[selected]),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, items),
        child: const Text('使用当前选区'),
      ),
    ],
  );
}
