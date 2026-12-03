import 'dart:async';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as im;
import 'account_controls.dart' show InputSpec, collectFields, announce;
import 'gallery_image_edits.dart';
import 'module_buttons.dart';
import 'studio_api.dart';
import 'studio_theme.dart';
import 'workbench/recolor_picker.dart';

class GalleryAdjust extends StatefulWidget {
  const GalleryAdjust({
    super.key,
    required this.api,
    required this.label,
    required this.bytes,
  });
  final StudioApi api;
  final String label;
  final Uint8List bytes;
  @override
  State<GalleryAdjust> createState() => _AdjustState();
}

class _AdjustState extends State<GalleryAdjust> {
  Future<void> save(bool cloud) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      String? id;
      final name = widget.label.characters;
      final base = StringBuffer();
      for (final char in name) {
        if (base.length + char.length > 95) break;
        base.write(char);
      }
      final label = '$base · 编辑';
      if (cloud) {
        final boards = <String, String>{};
        String? cursor;
        do {
          final page = await widget.api.get(
            '/collections?kind=material&limit=100${cursor == null ? '' : '&cursor=$cursor'}',
          );
          for (final row in page['items']) {
            boards[row['id']] = row['name'];
          }
          cursor = page['nextCursor'];
        } while (cursor != null);
        if (!mounted) return;
        final f = await collectFields(context, '另存到云端素材', [
          if (boards.isNotEmpty)
            InputSpec('board', '素材集', choices: boards)
          else
            const InputSpec('name', '新素材集名称', initial: '编辑图片'),
        ]);
        if (f == null) return;
        id =
            f['board'] ??
            (await widget.api.post('/collections', {
              'name': f['name'],
              'kind': 'material',
            }))['id'];
      }
      final bytes = await compute(exportEditorImage, (widget.bytes, edits));
      if (cloud) {
        await widget.api.putBytes(
          '/collections/$id/files/${sha256.convert(bytes)}?${Uri(queryParameters: {'name': label}).query}',
          bytes,
          mime: 'image/png',
        );
        if (mounted) announce(context, '已保存到云端素材');
      } else {
        await FileSaver.instance.saveAs(
          name: label,
          fileExtension: 'png',
          bytes: bytes,
          mimeType: MimeType.png,
        );
      }
    } catch (e) {
      if (mounted) announce(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  GalleryImageEdits edits = const GalleryImageEdits();
  final undo = <GalleryImageEdits>[], redo = <GalleryImageEdits>[];
  im.Image? source, framed;
  Uint8List? original, framePreview, preview;
  String? error;
  Timer? debounce;
  bool busy = false, comparing = false, picking = false, cropping = false;
  int tab = 0, selected = 0;
  Offset? cropStart;
  Rect? cropBox;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final small = await compute(editorPreview, widget.bytes);
      if (!mounted) return;
      source = framed = small;
      original = framePreview = preview = im.encodePng(small, level: 1);
      setState(() {});
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  void remember() {
    undo.add(edits);
    if (undo.length > 60) undo.removeAt(0);
    redo.clear();
  }

  void refreshPreview() {
    preview = im.encodePng(applyEditorColors(framed!, edits), level: 1);
    setState(() {});
  }

  void apply(GalleryImageEdits next, {bool record = true, bool slide = false}) {
    debounce?.cancel();
    if (record) remember();
    if (next.frame != edits.frame) {
      framed = applyEditorFrame(source!, next.frame);
      framePreview = im.encodePng(framed!, level: 1);
    }
    edits = next;
    selected = edits.colors.isEmpty
        ? 0
        : selected.clamp(0, edits.colors.length - 1);
    comparing = false;
    if (slide) {
      setState(() {});
      debounce = Timer(const Duration(milliseconds: 65), refreshPreview);
    } else {
      refreshPreview();
    }
  }

  void history(bool back) {
    final from = back ? undo : redo;
    if (from.isEmpty) return;
    (back ? redo : undo).add(edits);
    picking = cropping = false;
    cropBox = null;
    apply(from.removeLast(), record: false);
  }

  static String hex(int color) =>
      '#${color.toRadixString(16).padLeft(6, '0').toUpperCase()}';

  void sampleAt(Offset position, Size size) {
    final image = framed!;
    final p = image.getPixel(
      (position.dx / size.width * image.width).floor().clamp(
        0,
        image.width - 1,
      ),
      (position.dy / size.height * image.height).floor().clamp(
        0,
        image.height - 1,
      ),
    );
    if (p.a == 0) {
      announce(context, '这里是透明区域，请点选有颜色的位置');
      return;
    }
    final color = (p.r.toInt() << 16) | (p.g.toInt() << 8) | p.b.toInt();
    final existing = edits.colors.indexWhere((rule) => rule.from == color);
    if (existing >= 0) {
      setState(() => selected = existing);
      return;
    }
    selected = edits.colors.length;
    apply(
      edits.copyWith(
        colors: [
          ...edits.colors,
          (from: color, to: color, tolerance: 20.0, strength: 1.0),
        ],
      ),
    );
  }

  void changeColor({
    int? target,
    double? tolerance,
    double? strength,
    bool slide = false,
  }) {
    final colors = [...edits.colors];
    final r = colors[selected];
    colors[selected] = (
      from: r.from,
      to: target ?? r.to,
      tolerance: tolerance ?? r.tolerance,
      strength: strength ?? r.strength,
    );
    picking = false;
    apply(
      edits.copyWith(colors: colors),
      record: !slide,
      slide: slide,
    );
  }

  Future<void> chooseTarget() async {
    setState(() => picking = false);
    final rule = edits.colors[selected];
    final value = await showDialog<String>(
      context: context,
      builder: (_) => RecolorPicker(
        label: '目标色',
        initial: hex(rule.to),
        presets: const [
          {'name': '黑色', 'hex': '#18181B'},
          {'name': '白色', 'hex': '#FFFFFF'},
          {'name': '红色', 'hex': '#C84045'},
          {'name': '黄色', 'hex': '#E8B84B'},
          {'name': '蓝色', 'hex': '#446B9E'},
        ],
      ),
    );
    if (mounted && value != null && value != hex(rule.to))
      changeColor(target: int.parse(value.substring(1), radix: 16));
  }

  void frame(FrameAction action, [Rect? bounds]) {
    cropping = false;
    cropBox = null;
    apply(
      edits.copyWith(
        frame: [
          ...edits.frame,
          (
            action: action,
            bounds: bounds == null
                ? null
                : (
                    left: bounds.left,
                    top: bounds.top,
                    right: bounds.right,
                    bottom: bounds.bottom,
                  ),
          ),
        ],
      ),
    );
  }

  Widget canvas() {
    final display = comparing ? source! : framed!;
    return Center(
      child: AspectRatio(
        aspectRatio: display.width / display.height,
        child: LayoutBuilder(
          builder: (_, box) {
            Offset unit(Offset p) => Offset(
              (p.dx / box.maxWidth).clamp(0, 1),
              (p.dy / box.maxHeight).clamp(0, 1),
            );
            return MouseRegion(
              cursor: picking || cropping
                  ? SystemMouseCursors.precise
                  : MouseCursor.defer,
              child: GestureDetector(
                key: const ValueKey('gallery-edit-canvas'),
                excludeFromSemantics: true,
                behavior: HitTestBehavior.opaque,
                onTapUp: picking
                    ? (e) => sampleAt(e.localPosition, box.biggest)
                    : null,
                onPanStart: cropping
                    ? (e) => setState(() {
                        cropStart = unit(e.localPosition);
                        cropBox = null;
                      })
                    : null,
                onPanUpdate: cropping
                    ? (e) => setState(
                        () => cropBox = Rect.fromPoints(
                          cropStart!,
                          unit(e.localPosition),
                        ),
                      )
                    : null,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.memory(
                      comparing
                          ? original!
                          : picking
                          ? framePreview!
                          : preview!,
                      fit: BoxFit.fill,
                      gaplessPlayback: true,
                      excludeFromSemantics: picking || cropping,
                    ),
                    if (comparing)
                      const Positioned(
                        left: 8,
                        top: 8,
                        child: Chip(label: Text('原图')),
                      ),
                    if (cropping && cropBox != null)
                      CustomPaint(painter: _CropOverlay(cropBox!)),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> change, {
    double unit = 1,
    String suffix = '',
  }) {
    final shown = '${(value * unit).round()}$suffix';
    return Row(
      children: [
        SizedBox(
          width: 57,
          child: Text(label, style: Theme.of(context).textTheme.labelLarge),
        ),
        Expanded(
          child: Semantics(
            label: label,
            child: Slider.adaptive(
              value: value,
              min: min,
              max: max,
              divisions: ((max - min) * unit).round(),
              semanticFormatterCallback: (v) => '${(v * unit).round()}$suffix',
              onChangeStart: (_) => remember(),
              onChanged: change,
            ),
          ),
        ),
        SizedBox(
          width: 48,
          child: Text(
            shown,
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  Widget tonePanel() => Column(
    children: [
      for (final (i, label) in ['亮度', '对比度', '饱和度', '色温'].indexed)
        slider(label, edits.tone[i], i == 3 ? -100 : 0, i == 3 ? 100 : 2, (v) {
          final tone = [...edits.tone];
          tone[i] = v;
          apply(edits.copyWith(tone: tone), record: false, slide: true);
        }, unit: i == 3 ? 1 : 100),
    ],
  );

  Widget dot(int color) => Container(
    width: 20,
    height: 20,
    decoration: BoxDecoration(
      color: Color(0xff000000 | color),
      shape: BoxShape.circle,
      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2)],
    ),
  );

  Widget colorsPanel() {
    final rule = edits.colors.elementAtOrNull(selected);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: () => setState(() {
            comparing = false;
            picking = !picking;
          }),
          icon: Icon(picking ? Icons.check : Icons.colorize),
          label: Text(picking ? '完成吸色' : '从图片吸色'),
        ),
        if (picking) const Text('依次点选图中的颜色，再点「完成吸色」。'),
        if (edits.colors.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (i, r) in edits.colors.indexed)
                ChoiceChip(
                  label: Text('颜色 ${i + 1}'),
                  avatar: dot(r.from),
                  selected: i == selected,
                  onSelected: (_) => setState(() {
                    selected = i;
                    picking = false;
                    comparing = false;
                  }),
                ),
            ],
          ),
        if (rule != null && !picking) ...[
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: chooseTarget,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      dot(rule.from),
                      const Icon(Icons.arrow_right_alt, size: 20),
                      dot(rule.to),
                      const SizedBox(width: 8),
                      const Text('修改目标色'),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: '移除这个颜色',
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  final colors = [...edits.colors]..removeAt(selected);
                  apply(edits.copyWith(colors: colors));
                },
              ),
            ],
          ),
          slider(
            '容差',
            rule.tolerance,
            0,
            100,
            (v) => changeColor(tolerance: v, slide: true),
          ),
          slider(
            '强度',
            rule.strength,
            0,
            1,
            (v) => changeColor(strength: v, slide: true),
            unit: 100,
            suffix: '%',
          ),
        ],
      ],
    );
  }

  Widget framingPanel() {
    if (cropping)
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          const Text('在图片上拖出需要保留的区域。'),
          ModuleButtons(
            children: [
              OutlinedButton(
                onPressed: () => setState(() {
                  cropping = false;
                  cropBox = null;
                }),
                child: const Text('取消裁剪'),
              ),
              FilledButton(
                onPressed:
                    cropBox == null ||
                        cropBox!.width == 0 ||
                        cropBox!.height == 0
                    ? null
                    : () => frame(FrameAction.crop, cropBox),
                child: const Text('应用裁剪'),
              ),
            ],
          ),
        ],
      );
    return ModuleButtons(
      minWidth: 90,
      children: [
        OutlinedButton.icon(
          onPressed: () => setState(() {
            cropping = true;
            comparing = false;
          }),
          icon: const Icon(Icons.crop),
          label: const Text('自由裁剪'),
        ),
        for (final (action, icon, label) in [
          (FrameAction.rotateLeft, Icons.rotate_left, '向左旋转'),
          (FrameAction.rotateRight, Icons.rotate_right, '向右旋转'),
          (FrameAction.flipHorizontal, Icons.flip, '水平翻转'),
          (FrameAction.flipVertical, Icons.swap_vert, '垂直翻转'),
        ])
          OutlinedButton.icon(
            onPressed: () => frame(action),
            icon: Icon(icon),
            label: Text(label),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('编辑图片'),
      actions: [
        IconButton(
          tooltip: '撤销',
          onPressed: busy || undo.isEmpty ? null : () => history(true),
          icon: const Icon(Icons.undo),
        ),
        IconButton(
          tooltip: '重做',
          onPressed: busy || redo.isEmpty ? null : () => history(false),
          icon: const Icon(Icons.redo),
        ),
        IconButton(
          tooltip: comparing ? '查看编辑效果' : '对比原图',
          isSelected: comparing,
          onPressed: busy || preview == null || cropping
              ? null
              : () => setState(() {
                  comparing = !comparing;
                  picking = false;
                }),
          icon: const Icon(Icons.compare),
        ),
      ],
    ),
    body: SafeArea(
      child: preview == null
          ? Center(
              child: error == null
                  ? const CircularProgressIndicator.adaptive()
                  : Text(error!),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: LayoutBuilder(
                  builder: (_, box) {
                    final compact = box.maxHeight < 420;
                    final panels = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        ModuleButtons(
                          minWidth: 74,
                          maxColumns: 3,
                          children: [
                            for (final (i, name) in [
                              '基础调整',
                              '多色换色',
                              '裁剪旋转',
                            ].indexed)
                              ChoiceChip(
                                label: Text(name),
                                selected: tab == i,
                                onSelected: (_) => setState(() {
                                  tab = i;
                                  comparing = false;
                                  cropping = false;
                                  cropBox = null;
                                  picking = i == 1 && edits.colors.isEmpty;
                                }),
                              ),
                          ],
                        ),
                        StudioPanel(
                          child: switch (tab) {
                            0 => tonePanel(),
                            1 => colorsPanel(),
                            _ => framingPanel(),
                          },
                        ),
                      ],
                    );
                    final picture = Container(
                      height: math.min(
                        420.0,
                        compact ? 160.0 : box.maxHeight * .39,
                      ),
                      color: StudioStyle.rowFill,
                      child: AbsorbPointer(absorbing: busy, child: canvas()),
                    );
                    final footer = Padding(
                      padding: const EdgeInsets.all(10),
                      child: ModuleButtons(
                        minWidth: 90,
                        maxColumns: 2,
                        children: [
                          OutlinedButton(
                            onPressed: busy || cropping
                                ? null
                                : () => save(false),
                            child: const Text('导出 PNG'),
                          ),
                          FilledButton(
                            onPressed: busy || cropping
                                ? null
                                : () => save(true),
                            child: const Text('另存到云端素材'),
                          ),
                        ],
                      ),
                    );
                    return Column(
                      children: [
                        if (!compact) picture,
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.all(12),
                            children: [
                              if (compact) picture,
                              AbsorbPointer(absorbing: busy, child: panels),
                            ],
                          ),
                        ),
                        if (busy) const LinearProgressIndicator(),
                        footer,
                      ],
                    );
                  },
                ),
              ),
            ),
    ),
  );
}

class _CropOverlay extends CustomPainter {
  final Rect box;
  const _CropOverlay(this.box);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(
      box.left * size.width,
      box.top * size.height,
      box.right * size.width,
      box.bottom * size.height,
    );
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(rect);
    canvas.drawPath(mask, Paint()..color = Colors.black54);
    canvas.drawRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = StudioStyle.lime,
    );
  }

  @override
  bool shouldRepaint(_CropOverlay old) => box != old.box;
}
