import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../studio_api.dart';
import '../studio_select.dart';
import 'draft.dart';
import 'result_exports.dart';
import 'single_sketch_model.dart';
import 'sketch_paste.dart';

Future<bool> editSingleSketch(
  BuildContext context,
  WorkDraft work,
  Future<WorkImage?> Function() pickImage, {
  Future<List<WorkImage>> Function()? pickImages,
}) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _SketchPage(work, pickImage, pickImages),
        fullscreenDialog: true,
      ),
    ) ??
    false;

class _SketchPage extends StatefulWidget {
  const _SketchPage(this.work, this.pick, this.pickMany);
  final WorkDraft work;
  final Future<WorkImage?> Function() pick;
  final Future<List<WorkImage>> Function()? pickMany;
  @override
  State<_SketchPage> createState() => _SketchState();
}

class _SketchState extends State<_SketchPage> {
  var doc = SketchDocument();
  final images = <String, ui.Image>{}, files = <String, WorkImage>{};
  final undo = <SketchMap>[], redo = <SketchMap>[];
  SketchMark? selected, drawing;
  int? node, pointer;
  Offset? resizeAnchor;
  Offset last = Offset.zero, start = Offset.zero, pan = Offset.zero;
  String tool = '铅笔', brush = '时装勾线', panel = '', partGroup = '领型', issue = '';
  bool pressure = true,
      closed = true,
      smooth = true,
      movingAxis = false,
      ready = false,
      saving = false,
      fullscreen = false,
      space = false,
      stylus = false;
  double width = 5, strength = 1, zoom = 1, scale = 1;
  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> decode(WorkImage file) async {
    if (images.containsKey(file.id)) return;
    if (!await file.load()) throw const FormatException('图片暂时无法读取');
    final codec = await ui.instantiateImageCodec(file.file.bytes);
    try {
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      images[file.id] = frame.image;
      files[file.id] = file;
    } finally {
      codec.dispose();
    }
  }

  SketchMark imageMark(WorkImage file) {
    final mark = SketchMark('图片', asset: file.id);
    final w = math.min(620.0, 800 * file.aspect), h = w / file.aspect;
    mark.add(Offset((768 - w) / 2, (1024 - h) / 2));
    mark.add(Offset((768 + w) / 2, (1024 + h) / 2));
    return mark;
  }

  Future<void> restore() async {
    try {
      final saved = widget.work.params['_singleSketchDocument'];
      if (saved is Map) {
        doc = SketchDocument.read(saved);
        for (final image
            in widget.work.files['_singleSketchAssets'] ?? <WorkImage>[])
          await decode(image);
      } else if (widget.work.files['sketch']?.firstOrNull case final input?) {
        await decode(input);
        doc.layer.marks.add(imageMark(input));
      }
      if (mounted) setState(() => ready = true);
    } catch (e) {
      if (mounted) setState(() => issue = '草图读取失败：$e');
    }
  }

  void message(String text) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    for (final i in images.values) i.dispose();
    super.dispose();
  }

  void checkpoint() {
    undo.add(doc.encode());
    if (undo.length > 30) undo.removeAt(0);
    redo.clear();
  }

  void history(bool forward) {
    if (drawing != null) {
      setState(() => drawing = null);
      return;
    }
    final from = forward ? redo : undo, to = forward ? undo : redo;
    if (from.isEmpty) return;
    setState(() {
      to.add(doc.encode());
      doc = SketchDocument.read(from.removeLast());
      selected = null;
    });
  }

  bool get editable => doc.layer.visible && !doc.layer.locked;
  void write(VoidCallback fn) {
    checkpoint();
    setState(fn);
  }

  void setTool(String next) {
    if (tool != next) {
      finish();
      setState(() {
        tool = next;
        node = null;
        if (next != '节点' && next != '选择' && next != '图片' && next != '调整底图')
          selected = null;
      });
    }
  }

  void finish() {
    final m = drawing;
    if (m == null) return;
    if (m.kind == '节点' && m.points.length < 2) {
      setState(() => drawing = null);
      return;
    }
    write(() {
      doc.layer.marks.add(m);
      if (doc.symmetry && m.kind != '橡皮') {
        doc.layer.marks.add(m.copy()..mirror(doc.axis));
      }
      drawing = null;
      selected = m.kind == '节点' ? m : null;
    });
  }

  void import(bool trace, [WorkImage? received]) async {
    try {
      final incoming = <WorkImage>[];
      if (received != null) {
        incoming.add(received);
      } else if (!trace && widget.pickMany != null) {
        incoming.addAll(await widget.pickMany!());
      } else {
        final file = await widget.pick();
        if (file != null) incoming.add(file);
      }
      if (!mounted || incoming.isEmpty) return;
      if (!trace && !editable) {
        message('请先选择可编辑图层');
        return;
      }
      for (final file in incoming) {
        await decode(file);
        if (!mounted) return;
      }
      if (saving) return;
      finish();
      write(() {
        for (final (i, file) in incoming.indexed) {
          final mark = imageMark(file);
          if (trace) {
            doc.trace = mark;
            tool = '调整底图';
          } else {
            final delta = Offset(14, 14) * (i % 5).toDouble();
            mark.transform((p) => p + delta);
            doc.layer.marks.add(mark);
            tool = '图片';
          }
          selected = mark;
        }
      });
    } catch (e) {
      message('导入失败：$e');
    }
  }

  double distance(Offset p, Offset a, Offset b) {
    final diff = b - a;
    if (diff.distanceSquared == 0) return (p - a).distance;
    final t =
        (((p.dx - a.dx) * diff.dx + (p.dy - a.dy) * diff.dy) /
                diff.distanceSquared)
            .clamp(0, 1);
    return (p - a - diff * t.toDouble()).distance;
  }

  SketchMark? hit(Offset p, bool imageOnly) {
    final radius = math.min(28.0, 12 / scale);
    for (final m in doc.layer.marks.reversed) {
      if (m.kind == '橡皮' || (imageOnly && m.kind != '图片')) continue;
      if (!m.bounds.inflate(radius).contains(p)) continue;
      if (m.kind == '图片' || m.points.length == 1) return m;
      for (var i = 1; i < m.points.length; i++) {
        if (distance(p, m.points[i - 1], m.points[i]) < radius + m.width / 2)
          return m;
      }
      if (m.closed && distance(p, m.points.first, m.points.last) < radius)
        return m;
    }
    return null;
  }

  bool isPen(PointerEvent e) =>
      e.kind == PointerDeviceKind.stylus ||
      e.kind == PointerDeviceKind.invertedStylus;
  double weight(PointerEvent e) =>
      pressure && isPen(e) && e.pressureMax > e.pressureMin
      ? (.18 +
                1.5 *
                    math.pow(
                      ((e.pressure - e.pressureMin) /
                              (e.pressureMax - e.pressureMin))
                          .clamp(0, 1),
                      1 / strength,
                    ))
            .toDouble()
      : 1;
  void startResize(Offset p) {
    resizeAnchor = null;
    final mark = selected;
    if (mark == null || mark.kind != '图片') return;
    final b = mark.bounds;
    for (final (corner, opposite) in [
      (b.topLeft, b.bottomRight),
      (b.bottomRight, b.topLeft),
      (b.topRight, b.bottomLeft),
      (b.bottomLeft, b.topRight),
    ]) {
      if ((p - corner).distance < 14 / scale) {
        resizeAnchor = opposite;
        break;
      }
    }
  }

  void down(PointerDownEvent e, Offset p) {
    if (!ready || saving || pointer != null) return;
    pointer = e.pointer;
    start = last = p;
    node = null;
    stylus = isPen(e);
    if (tool == '移动画布' || space) return;
    if (doc.symmetry &&
        (p.dx - doc.axis).abs() < 8 / scale &&
        drawing == null) {
      checkpoint();
      movingAxis = true;
      return;
    }
    if (tool == '调整底图') {
      selected = doc.trace;
      startResize(p);
      checkpoint();
      return;
    }
    if (!editable) {
      message('当前图层已隐藏或锁定');
      return;
    }
    if (tool == '选择' || tool == '图片') {
      checkpoint();
      startResize(p);
      if (resizeAnchor == null) {
        setState(() => selected = hit(p, tool == '图片'));
        startResize(p);
      }
      return;
    }
    if (tool == '节点' && e.kind != PointerDeviceKind.invertedStylus) {
      final m = drawing ?? selected;
      if (m != null && m.kind == '节点') {
        final idx = m.points.indexWhere((pt) => (pt - p).distance < 12 / scale);
        if (idx >= 0) {
          if (drawing == null) checkpoint();
          node = idx;
          return;
        }
      }
      setState(() {
        selected = null;
        drawing ??= SketchMark(
          '节点',
          width: width,
          smooth: smooth,
          closed: closed,
        );
        drawing!.add(p);
        node = drawing!.points.length - 1;
      });
      return;
    }
    setState(() {
      selected = null;
      final currentTool = e.kind == PointerDeviceKind.invertedStylus
          ? '橡皮'
          : tool;
      drawing = SketchMark(
        currentTool,
        width: currentTool == '橡皮' ? width * 3 : width,
        brush: brush,
      )..add(p, weight(e));
    });
  }

  void move(PointerMoveEvent e, Offset p) {
    if (e.pointer != pointer) return;
    if (tool == '移动画布' || space) {
      setState(() => pan += e.localDelta / scale);
      return;
    }
    if (movingAxis) {
      setState(() => doc.axis = p.dx.clamp(0, 768));
      return;
    }
    if (tool == '调整底图' || (editable && (tool == '选择' || tool == '图片'))) {
      if (selected != null) {
        final anchor = resizeAnchor;
        if (anchor == null) {
          setState(() => selected!.transform((v) => v + p - last));
        } else if ((last - anchor).distance > 1 && (p - anchor).distance > 16) {
          final factor = (p - anchor).distance / (last - anchor).distance;
          setState(
            () => selected!.transform((v) => anchor + (v - anchor) * factor),
          );
        }
      }
      last = p;
      return;
    }
    if (!editable) return;
    if (tool == '节点' && drawing?.kind != '橡皮') {
      final m = drawing ?? selected;
      if (node != null && m != null) setState(() => m.points[node!] = p);
      return;
    }
    final m = drawing;
    if (m == null) return;
    if (m.kind == '直线' || m.kind == '曲线') {
      setState(() {
        m.points.clear();
        m.pressures.clear();
        m.add(start);
        if (m.kind == '曲线') {
          final d = p - start;
          final middle = (p + start) / 2 + Offset(-d.dy, d.dx) * .22;
          m.smooth = true;
          m.add(middle);
        }
        m.add(p);
      });
    } else if ((m.points.last - p).distance > 1.8) {
      setState(() => m.add(p, weight(e)));
    }
    last = p;
  }

  void end(int id) {
    if (pointer != id) return;
    pointer = null;
    resizeAnchor = null;
    movingAxis = false;
    node = null;
    if (drawing?.kind != '节点') finish();
  }

  void wheel(PointerSignalEvent event, Offset at) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0 || saving)
      return;
    final factor = event.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1;
    if (tool == '调整底图' && doc.trace != null) {
      final mark = doc.trace!;
      if (mark.bounds.width * factor >= 32 &&
          mark.bounds.width * factor <= 3840) {
        write(() => mark.scale(factor));
      }
      return;
    }
    final next = (zoom * factor).clamp(.5, 5.0);
    final center = const Offset(384, 512) - pan;
    setState(() {
      pan = const Offset(384, 512) - at + (at - center) * (zoom / next);
      zoom = next;
    });
  }

  void setNodeStyle(bool toggleCurve) {
    final item = drawing ?? selected;
    final existing = item != null && item.kind == '节点';
    if (existing && item != drawing) checkpoint();
    setState(() {
      if (toggleCurve) {
        smooth = !(existing ? item.smooth : smooth);
        if (existing) item.smooth = smooth;
      } else {
        closed = !(existing ? item.closed : closed);
        if (existing) item.closed = closed;
      }
    });
  }

  void choosePart(String name) {
    if (!editable) {
      message('请先选择可编辑图层');
      return;
    }
    finish();
    write(() {
      final m = sketchPart(name, width)
        ..transform((p) => p + const Offset(384, 440));
      doc.layer.marks.add(m);
      selected = m;
      tool = '节点';
      panel = '';
    });
  }

  void clean() {
    if (!editable) return;
    finish();
    write(() {
      for (final m in doc.layer.marks) {
        if (m.kind == '图片' || m.kind == '橡皮') continue;
        m.width = m.width.clamp(2, 5);
        if (!['铅笔', '毛笔'].contains(m.kind) || m.points.length < 5) continue;
        final old = m.points, weights = m.pressures;
        m.points = [old.first];
        m.pressures = [weights.first];
        for (var i = 1; i < old.length - 1; i++) {
          final smoothed = (old[i - 1] + old[i] * 3 + old[i + 1]) / 5;
          if ((smoothed - m.points.last).distance >= 3) {
            m.add(smoothed, weights[i]);
          }
        }
        m.add(old.last, weights.last);
      }
    });
  }

  Future<void> output(bool use) async {
    if (!ready || saving) return;
    finish();
    if (doc.trace == null &&
        doc.template == '无' &&
        !doc.layers.any(
          (l) => l.visible && l.marks.any((m) => m.kind != '橡皮'),
        )) {
      message('请先绘制线条或导入图片');
      return;
    }
    setState(() => saving = true);
    try {
      final bytes = await exportSketch(doc, images);
      if (!mounted) return;
      if (!use) {
        await saveResultBytes('单品设计草图', bytes, 'image/png');
        return;
      }
      final img = WorkImage(
        PickedFileData('单品设计草图.png', bytes, 'image/png'),
        .75,
      );
      final w = widget.work, assets = doc.assets.toSet();
      final dependencies = [for (final id in assets) files[id]!];
      w.selectSingleDesignSource('sketch');
      w.params['_singleSketchDocument'] = doc.encode();
      w.files['_singleSketchAssets'] = dependencies;
      w.files['sketch'] = [img];
      Navigator.pop(context, true);
    } catch (e) {
      message('草图导出失败：$e');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget cmd(String title, VoidCallback? fn, {bool active = false}) =>
      TextButton(
        onPressed: fn,
        style: active
            ? TextButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              )
            : null,
        child: Text(title),
      );
  Widget menu(
    String title,
    List<String> options,
    String current,
    ValueChanged<String> set,
  ) => SizedBox(
    width: 152,
    child: StudioSelect<String>.field(
      wrapLongMenu: true,
      decoration: InputDecoration(labelText: title),
      initialValue: current,
      items: [
        for (final v in options) DropdownMenuItem(value: v, child: Text(v)),
      ],
      onChanged: (v) {
        if (v != null) set(v);
      },
    ),
  );
  void togglePanel(String value) =>
      setState(() => panel = panel == value ? '' : value);
  Widget ribbon(List<Widget> children) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(spacing: 5, children: children),
  );
  Widget controls() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ribbon([
        for (final v in ['铅笔', '毛笔', '橡皮', '节点', '直线', '曲线', '选择', '图片'])
          cmd(v, () => setTool(v), active: tool == v),
      ]),
      ribbon([
        cmd('绘制设置', () => togglePanel('笔触'), active: panel == '笔触'),
        cmd('部件库', () => togglePanel('部件'), active: panel == '部件'),
        cmd('模板与底图', () => togglePanel('底图'), active: panel == '底图'),
        cmd('图层', () => togglePanel('图层'), active: panel == '图层'),
        cmd('导入图片', () => import(false)),
        cmd(
          '撤销',
          undo.isEmpty && drawing == null ? null : () => history(false),
        ),
        cmd('重做', redo.isEmpty ? null : () => history(true)),
        cmd('自动净线', editable ? clean : null),
        cmd(
          '清空线稿',
          editable
              ? () {
                  finish();
                  write(() {
                    for (final l in doc.layers.where((l) => !l.locked)) {
                      l.marks.removeWhere((m) => m.kind != '图片');
                    }
                    selected = null;
                  });
                }
              : null,
        ),
      ]),
      if (panel == '笔触')
        ribbon([
          if (tool == '毛笔')
            menu(
              '毛笔笔触',
              ['时装勾线', '锥锋线条', '平头铺色', '干刷飞白', '水墨晕染', '排线阴影'],
              brush,
              (v) => setState(() => brush = v),
            ),
          Text('笔触 ${width.round()}'),
          SizedBox(
            width: 115,
            child: Slider(
              min: 1,
              max: 28,
              value: width,
              onChanged: (v) => setState(() => width = v),
            ),
          ),
          cmd(
            '压感',
            () => setState(() => pressure = !pressure),
            active: pressure,
          ),
          Text('灵敏度 ${(strength * 100).round()}%'),
          SizedBox(
            width: 115,
            child: Slider(
              min: .5,
              max: 1.8,
              value: strength,
              onChanged: (v) => setState(() => strength = v),
            ),
          ),
          Text(stylus ? '已检测到笔输入' : '等待笔输入'),
        ]),
      if (panel == '部件') ...[
        ribbon([
          for (final group in sketchPartGroups.keys)
            cmd(
              group,
              () => setState(() => partGroup = group),
              active: partGroup == group,
            ),
        ]),
        ribbon([
          for (final name in sketchPartGroups[partGroup]!)
            TextButton(
              onPressed: () => choosePart(name),
              style: TextButton.styleFrom(
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerLow,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CustomPaint(
                    size: const Size(68, 40),
                    painter: _PartPreview(name),
                  ),
                  Text(name),
                ],
              ),
            ),
        ]),
      ],
      if (panel == '底图')
        ribbon([
          menu(
            '人体模板',
            ['无', '人体正面', '双人体'],
            doc.template,
            (v) => write(() => doc.template = v),
          ),
          cmd('导入临摹底图', () => import(true)),
          if (doc.trace != null) ...[
            cmd('调整底图', () {
              setTool('调整底图');
              setState(() => selected = doc.trace);
            }, active: tool == '调整底图'),
            Text('透明度 ${(doc.opacity * 100).round()}%'),
            SizedBox(
              width: 112,
              child: Slider(
                value: doc.opacity,
                min: .08,
                max: .8,
                onChangeStart: (_) => checkpoint(),
                onChanged: (v) => setState(() => doc.opacity = v),
              ),
            ),
            cmd(
              '复位底图',
              () => write(() {
                doc.trace = imageMark(files[doc.trace!.asset]!);
                selected = doc.trace;
              }),
            ),
            cmd(
              '移除底图',
              () => write(() {
                doc.trace = null;
                selected = null;
                tool = '铅笔';
              }),
            ),
          ],
        ]),
      if (panel == '图层')
        ribbon([
          for (final (i, l) in doc.layers.indexed)
            cmd(l.name, () {
              finish();
              setState(() {
                doc.active = i;
                selected = null;
              });
            }, active: i == doc.active),
          cmd('新图层', () {
            finish();
            write(() {
              doc.layers.add(SketchLayer('图层 ${doc.layers.length + 1}'));
              doc.active = doc.layers.length - 1;
              selected = null;
            });
          }),
          cmd(doc.layer.visible ? '隐藏当前层' : '显示当前层', () {
            finish();
            write(() {
              doc.layer.visible = !doc.layer.visible;
              selected = null;
            });
          }),
          cmd(doc.layer.locked ? '解锁' : '锁定', () {
            finish();
            write(() {
              doc.layer.locked = !doc.layer.locked;
              selected = null;
            });
          }),
          cmd(
            '删除当前层',
            doc.layers.length < 2 || doc.layer.locked
                ? null
                : () {
                    finish();
                    write(() {
                      doc.layers.removeAt(doc.active);
                      doc.active = math.min(doc.active, doc.layers.length - 1);
                      selected = null;
                    });
                  },
          ),
        ]),
      if (tool == '节点')
        ribbon([
          cmd(
            ((drawing ?? selected)?.smooth ?? smooth) ? '平滑曲线' : '直线连接',
            () => setNodeStyle(true),
          ),
          cmd(
            '闭合轮廓',
            () => setNodeStyle(false),
            active: (drawing ?? selected)?.closed ?? closed,
          ),
          cmd('完成当前线条', drawing == null ? null : finish),
        ]),
      if (selected != null && (editable || selected == doc.trace))
        ribbon([
          cmd('缩小选中', () => write(() => selected!.scale(.9))),
          cmd('放大选中', () => write(() => selected!.scale(1.1))),
          if (selected != doc.trace) ...[
            cmd(
              '镜像复制',
              () => write(() {
                final m = selected!.copy()..mirror(doc.axis);
                doc.layer.marks.add(m);
                selected = m;
              }),
            ),
            cmd(
              '删除选中',
              () => write(() {
                doc.layer.marks.remove(selected);
                selected = null;
              }),
            ),
          ],
        ]),
    ],
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: fullscreen ? null : AppBar(title: const Text('手绘草图')),
    body: SafeArea(
      child: !ready
          ? Center(child: Text(issue.isEmpty ? '正在打开草图…' : issue))
          : SketchPasteArea(
              enabled: !saving,
              onImage: (_, name, bytes) async {
                try {
                  final info = bytes.length > 2 && bytes[0] == 255
                      ? 'image/jpeg'
                      : bytes.length > 4 && bytes[0] == 82
                      ? 'image/webp'
                      : 'image/png';
                  final im = await WorkImage.read(
                    PickedFileData(name, bytes, info),
                  );
                  if (mounted) import(false, im);
                } catch (e) {
                  message('粘贴失败：$e');
                }
              },
              onError: message,
              child: Focus(
                autofocus: true,
                onKeyEvent: (_, event) {
                  final key = event.logicalKey;
                  if (key == LogicalKeyboardKey.space) {
                    space = event is! KeyUpEvent;
                    return KeyEventResult.handled;
                  }
                  if (event is KeyDownEvent &&
                      (HardwareKeyboard.instance.isControlPressed ||
                          HardwareKeyboard.instance.isMetaPressed) &&
                      key == LogicalKeyboardKey.keyZ) {
                    history(HardwareKeyboard.instance.isShiftPressed);
                    return KeyEventResult.handled;
                  }
                  if (event is KeyDownEvent &&
                      (key == LogicalKeyboardKey.delete ||
                          key == LogicalKeyboardKey.backspace) &&
                      selected != null &&
                      editable &&
                      selected != doc.trace) {
                    write(() {
                      doc.layer.marks.remove(selected);
                      selected = null;
                    });
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: Column(
                  children: [
                    if (!fullscreen)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(context).height * .42,
                        ),
                        child: SingleChildScrollView(child: controls()),
                      ),
                    Expanded(
                      child: ColoredBox(
                        color: const Color(0xffe9ece9),
                        child: LayoutBuilder(
                          builder: (context, box) {
                            scale =
                                math.min(
                                  box.maxWidth / 768,
                                  box.maxHeight / 1024,
                                ) *
                                zoom;
                            final offset =
                                Offset(
                                  (box.maxWidth - 768 * scale) / 2,
                                  (box.maxHeight - 1024 * scale) / 2,
                                ) +
                                pan * scale;
                            Offset pos(Offset p) => (p - offset) / scale;
                            return ClipRect(
                              child: Listener(
                                behavior: HitTestBehavior.opaque,
                                onPointerSignal: (e) =>
                                    wheel(e, pos(e.localPosition)),
                                onPointerDown: (e) {
                                  if ((Offset.zero & sketchSize).contains(
                                        pos(e.localPosition),
                                      ) ||
                                      tool == '移动画布' ||
                                      space)
                                    down(e, pos(e.localPosition));
                                },
                                onPointerMove: (e) =>
                                    move(e, pos(e.localPosition)),
                                onPointerUp: (e) => end(e.pointer),
                                onPointerCancel: (e) => end(e.pointer),
                                child: CustomPaint(
                                  size: box.biggest,
                                  painter: _Preview(
                                    doc,
                                    images,
                                    scale,
                                    offset,
                                    selected,
                                    drawing,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    ribbon([
                      cmd(
                        '对称绘制',
                        () => write(() => doc.symmetry = !doc.symmetry),
                        active: doc.symmetry,
                      ),
                      if (doc.symmetry)
                        cmd('轴线居中', () => write(() => doc.axis = 384)),
                      cmd(
                        '−',
                        () => setState(() => zoom = (zoom / 1.2).clamp(.5, 5)),
                      ),
                      Text('${(zoom * 100).round()}%'),
                      cmd(
                        '＋',
                        () => setState(() => zoom = (zoom * 1.2).clamp(.5, 5)),
                      ),
                      cmd(
                        '移动画布',
                        () => setTool('移动画布'),
                        active: tool == '移动画布',
                      ),
                      cmd(
                        '适应',
                        () => setState(() {
                          zoom = 1;
                          pan = Offset.zero;
                        }),
                      ),
                      cmd(
                        fullscreen ? '退出全屏' : '全屏',
                        () => setState(() => fullscreen = !fullscreen),
                      ),
                    ]),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        cmd('下载 PNG', saving ? null : () => output(false)),
                        FilledButton(
                          onPressed: saving ? null : () => output(true),
                          child: const Text('用作设计参考'),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    ),
  );
}

class _PartPreview extends CustomPainter {
  const _PartPreview(this.name);
  final String name;
  @override
  void paint(Canvas canvas, Size size) {
    final mark = sketchPart(name, 2);
    final bounds = mark.bounds;
    final fit = math.min(
      (size.width - 10) / bounds.width,
      (size.height - 8) / bounds.height,
    );
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(fit);
    canvas.translate(-bounds.center.dx, -bounds.center.dy);
    mark.width = 1.8 / fit;
    drawMark(canvas, mark, {});
  }

  @override
  bool shouldRepaint(_PartPreview old) => old.name != name;
}

class _Preview extends CustomPainter {
  const _Preview(
    this.doc,
    this.images,
    this.scale,
    this.offset,
    this.selected,
    this.draft,
  );
  final SketchDocument doc;
  final Map<String, ui.Image> images;
  final double scale;
  final Offset offset;
  final SketchMark? selected, draft;
  @override
  void paint(Canvas c, Size s) {
    c.save();
    c.translate(offset.dx, offset.dy);
    c.scale(scale);
    paintSketch(c, doc, images, guides: true, selected: selected, draft: draft);
    c.restore();
  }

  @override
  bool shouldRepaint(_Preview old) => true;
}
