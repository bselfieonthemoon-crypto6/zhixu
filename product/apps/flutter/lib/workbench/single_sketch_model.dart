import 'dart:math' as math;
import 'dart:ui';
import 'dart:typed_data';

typedef SketchMap = Map<String, dynamic>;
const sketchSize = Size(768, 1024);

class SketchMark {
  SketchMark(
    this.kind, {
    this.width = 5,
    this.brush = '时装勾线',
    this.closed = false,
    this.smooth = false,
    this.asset = '',
    this.flipped = false,
  });
  String kind, brush, asset;
  double width;
  bool closed, smooth, flipped;
  List<Offset> points = [];
  List<double> pressures = [];
  Rect get bounds {
    if (points.isEmpty) return Rect.zero;
    var b = Rect.fromPoints(points.first, points.first);
    for (final p in points) b = b.expandToInclude(Rect.fromPoints(p, p));
    return b;
  }

  void add(Offset p, [double pressure = 1]) {
    points.add(p);
    pressures.add(pressure);
  }

  void transform(Offset Function(Offset) fn) {
    points = points.map(fn).toList();
  }

  void scale(double factor) {
    final c = bounds.center;
    transform((p) => c + (p - c) * factor);
  }

  void mirror(double x) {
    transform((p) => Offset(2 * x - p.dx, p.dy));
    flipped = !flipped;
  }

  SketchMap encode() {
    // Human-readable coordinate runs keep large drawings inside the workspace text-field limit.
    final runs = <String>[];
    for (var i = 0; i < points.length; i += 300) {
      runs.add(
        List.generate(math.min(300, points.length - i), (j) {
          final p = points[i + j];
          return '${(p.dx * 10).round()},${(p.dy * 10).round()},${(pressures[i + j] * 100).round()}';
        }).join(' '),
      );
    }
    return {
      'kind': kind,
      'width': width,
      'brush': brush,
      'closed': closed,
      'smooth': smooth,
      'asset': asset,
      'flipped': flipped,
      'runs': runs,
    };
  }

  static SketchMark read(Map v) {
    final mark = SketchMark(
      v['kind'],
      width: (v['width'] as num).toDouble(),
      brush: v['brush'],
      closed: v['closed'],
      smooth: v['smooth'],
      asset: v['asset'],
      flipped: v['flipped'],
    );
    for (final run in v['runs'])
      for (final pt in (run as String).split(' ')) {
        final n = pt.split(',').map(double.parse).toList();
        mark.add(Offset(n[0] / 10, n[1] / 10), n[2] / 100);
      }
    return mark;
  }

  SketchMark copy() => read(encode());
}

class SketchLayer {
  SketchLayer(this.name);
  String name;
  bool visible = true, locked = false;
  final marks = <SketchMark>[];
  SketchMap encode() => {
    'name': name,
    'visible': visible,
    'locked': locked,
    'marks': marks.map((m) => m.encode()).toList(),
  };
  static SketchLayer read(Map v) => SketchLayer(v['name'])
    ..visible = v['visible']
    ..locked = v['locked']
    ..marks.addAll((v['marks'] as List).map((m) => SketchMark.read(m)));
}

class SketchDocument {
  List<SketchLayer> layers = [SketchLayer('设计线稿')];
  int active = 0;
  SketchLayer get layer => layers[active];
  String template = '无';
  bool symmetry = false;
  double axis = 384, opacity = .28;
  SketchMark? trace;
  SketchMap encode() => {
    'layers': layers.map((l) => l.encode()).toList(),
    'active': active,
    'template': template,
    'symmetry': symmetry,
    'axis': axis,
    'opacity': opacity,
    'trace': trace?.encode(),
  };
  static SketchDocument read(Map v) => SketchDocument()
    ..layers = (v['layers'] as List).map((l) => SketchLayer.read(l)).toList()
    ..active = v['active']
    ..template = v['template']
    ..symmetry = v['symmetry']
    ..axis = (v['axis'] as num).toDouble()
    ..opacity = (v['opacity'] as num).toDouble()
    ..trace = v['trace'] == null ? null : SketchMark.read(v['trace']);
  Iterable<String> get assets sync* {
    if (trace != null) yield trace!.asset;
    for (final l in layers)
      for (final m in l.marks) if (m.asset.isNotEmpty) yield m.asset;
  }
}

const sketchPartGroups = {
  '领型': ['圆领', 'V领', '方领', '衬衫领', '立领'],
  '袖型': ['短袖', '长袖', '泡泡袖', '喇叭袖'],
  '口袋': ['贴袋', '圆角袋', '嵌线袋', '工装袋'],
};

SketchMark sketchPart(String name, double width) {
  final mark = SketchMark(
    '节点',
    width: width,
    smooth: ['圆领', '立领', '泡泡袖', '长袖', '圆角袋', '短袖'].contains(name),
  );
  for (final pt in sketchParts[name]!) mark.add(pt);
  return mark;
}

const sketchParts = <String, List<Offset>>{
  '圆领': [
    Offset(-80, -36),
    Offset(-67, 0),
    Offset(-36, 28),
    Offset(0, 36),
    Offset(36, 28),
    Offset(67, 0),
    Offset(80, -36),
  ],
  'V领': [Offset(-80, -45), Offset(0, 55), Offset(80, -45)],
  '方领': [Offset(-66, -45), Offset(-66, 40), Offset(66, 40), Offset(66, -45)],
  '衬衫领': [
    Offset(0, -10),
    Offset(-65, -33),
    Offset(-100, 5),
    Offset(-61, 45),
    Offset(0, -10),
    Offset(61, 45),
    Offset(100, 5),
    Offset(65, -33),
    Offset(0, -10),
  ],
  '立领': [
    Offset(-88, -24),
    Offset(0, -12),
    Offset(88, -24),
    Offset(84, 14),
    Offset(0, 28),
    Offset(-84, 14),
    Offset(-88, -24),
  ],
  '短袖': [
    Offset(-54, -32),
    Offset(0, -65),
    Offset(65, -35),
    Offset(75, 44),
    Offset(-65, 46),
    Offset(-54, -32),
  ],
  '长袖': [
    Offset(-48, -104),
    Offset(0, -134),
    Offset(54, -99),
    Offset(31, 121),
    Offset(-33, 121),
    Offset(-48, -104),
  ],
  '泡泡袖': [
    Offset(-28, -54),
    Offset(0, -69),
    Offset(36, -55),
    Offset(69, -9),
    Offset(68, 21),
    Offset(35, 51),
    Offset(28, 67),
    Offset(-32, 65),
    Offset(-39, 46),
    Offset(-70, 18),
    Offset(-61, -24),
    Offset(-28, -54),
  ],
  '喇叭袖': [
    Offset(-32, -100),
    Offset(0, -122),
    Offset(37, -103),
    Offset(33, -11),
    Offset(72, 103),
    Offset(-71, 103),
    Offset(-34, -10),
    Offset(-32, -100),
  ],
  '贴袋': [
    Offset(-57, -54),
    Offset(57, -54),
    Offset(56, 38),
    Offset(0, 59),
    Offset(-56, 38),
    Offset(-57, -54),
  ],
  '圆角袋': [
    Offset(-57, -54),
    Offset(57, -54),
    Offset(57, 23),
    Offset(47, 49),
    Offset(23, 59),
    Offset(-22, 59),
    Offset(-47, 49),
    Offset(-57, 23),
    Offset(-57, -54),
  ],
  '嵌线袋': [
    Offset(-85, -7),
    Offset(83, -20),
    Offset(84, -3),
    Offset(-84, 10),
    Offset(-85, -7),
  ],
  '工装袋': [
    Offset(-62, -55),
    Offset(62, -55),
    Offset(58, 44),
    Offset(44, 58),
    Offset(-45, 58),
    Offset(-61, 42),
    Offset(-62, -55),
    Offset(-62, -30),
    Offset(0, -16),
    Offset(62, -30),
  ],
};
Path outline(SketchMark m) {
  final p = m.points, path = Path();
  if (p.isEmpty) return path;
  path.moveTo(p.first.dx, p.first.dy);
  for (var i = 1; i < p.length; i++) {
    if (m.smooth && i < p.length - 1) {
      final mid = (p[i] + p[i + 1]) / 2;
      path.quadraticBezierTo(p[i].dx, p[i].dy, mid.dx, mid.dy);
    } else
      path.lineTo(p[i].dx, p[i].dy);
  }
  if (m.closed) path.close();
  return path;
}

void drawMark(
  Canvas c,
  SketchMark m,
  Map<String, Image> images, {
  double opacity = 1,
}) {
  final p = m.points;
  if (p.isEmpty) return;
  if (m.kind == '图片') {
    final image = images[m.asset];
    if (image == null) return;
    c.save();
    if (m.flipped) {
      c.translate(m.bounds.center.dx * 2, 0);
      c.scale(-1, 1);
    }
    c.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      m.bounds,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(255, 255, 255, opacity),
    );
    c.restore();
    return;
  }
  final paint = Paint()
    ..color = const Color(0xff242529)
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = m.width;
  if (m.kind == '橡皮') {
    paint.blendMode = BlendMode.clear;
  }
  if (!['毛笔', '铅笔'].contains(m.kind)) {
    if (p.length == 1) {
      c.drawCircle(p.first, m.width * .5, paint..style = PaintingStyle.fill);
    } else {
      c.drawPath(outline(m), paint);
    }
    return;
  }
  for (var i = 0; i < p.length; i++) {
    final a = i == 0 ? p[0] : p[i - 1],
        b = p[i],
        k = i / math.max(1, p.length - 1);
    paint.strokeWidth = m.width * m.pressures[i].clamp(.12, 2.2);
    if (m.kind == '毛笔') {
      switch (m.brush) {
        case '锥锋线条':
          paint.strokeWidth *= .15 + math.sin(math.pi * k) * 1.2;
          break;
        case '平头铺色':
          paint.strokeCap = StrokeCap.square;
          paint.strokeWidth *= 2.1;
          break;
        case '水墨晕染':
          paint.color = const Color(0x66333435);
          paint.maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
          paint.strokeWidth *= 1.9;
          break;
        case '干刷飞白':
        case '排线阴影':
          final dry = m.brush == '干刷飞白';
          final spread = paint.strokeWidth;
          paint.strokeWidth = math.max(.6, spread * (dry ? .14 : .1));
          for (var n = -2; n <= 2; n++) {
            if (dry && (i + 2 * n) % 7 == 0) continue;
            final d = Offset(n * spread * .24, n * spread * .19);
            c.drawLine(a + d, b + d, paint);
          }
          continue;
        default:
          paint.strokeWidth *= .6 + math.sin(math.pi * k) * .6;
      }
    }
    c.drawLine(a, b, paint);
  }
}

void drawFigure(Canvas c, double cx, double k) {
  c.save();
  c.translate(cx, 56);
  c.scale(k);
  final p = Paint()
    ..style = PaintingStyle.stroke
    ..color = const Color(0xffcbd0d4)
    ..strokeWidth = 3;
  c.drawOval(const Rect.fromLTWH(-38, 0, 76, 104), p);
  for (final sign in [-1, 1]) {
    Path side(List<Offset> pts) {
      final path = Path()..moveTo(pts.first.dx * sign, pts.first.dy);
      for (final q in pts.skip(1)) {
        path.lineTo(q.dx * sign, q.dy);
      }
      return path;
    }

    c.drawPath(
      side(const [
        Offset(18, 100),
        Offset(19, 122),
        Offset(74, 140),
        Offset(91, 166),
        Offset(120, 311),
        Offset(126, 414),
        Offset(116, 453),
        Offset(109, 419),
        Offset(106, 320),
        Offset(72, 213),
        Offset(58, 267),
        Offset(42, 321),
        Offset(61, 366),
        Offset(67, 414),
        Offset(53, 542),
        Offset(37, 650),
        Offset(38, 752),
        Offset(22, 881),
        Offset(38, 905),
        Offset(2, 907),
        Offset(9, 872),
        Offset(13, 739),
        Offset(11, 640),
        Offset(2, 439),
      ]),
      p,
    );
  }
  c.restore();
}

void paintSketch(
  Canvas c,
  SketchDocument d,
  Map<String, Image> images, {
  bool guides = false,
  SketchMark? selected,
  SketchMark? draft,
}) {
  const area = Rect.fromLTWH(0, 0, 768, 1024);
  c.save();
  c.clipRect(area);
  c.drawRect(area, Paint()..color = const Color(0xffffffff));
  {
    if (d.template == '人体正面') drawFigure(c, 384, 1);
    if (d.template == '双人体') {
      drawFigure(c, 208, .9);
      drawFigure(c, 554, .9);
    }
    if (d.trace != null) drawMark(c, d.trace!, images, opacity: d.opacity);
  }
  for (final l in d.layers) {
    if (!l.visible) continue;
    for (final m in l.marks.where((m) => m.kind == '图片'))
      drawMark(c, m, images);
    c.saveLayer(area, Paint());
    for (final m in l.marks.where((m) => m.kind != '图片'))
      drawMark(c, m, images);
    if (draft != null && l == d.layer) {
      drawMark(c, draft, images);
      if (d.symmetry && draft.kind != '橡皮') {
        c.save();
        c.translate(d.axis * 2, 0);
        c.scale(-1, 1);
        drawMark(c, draft, images);
        c.restore();
      }
    }
    c.restore();
  }
  if (guides) {
    final pen = Paint()
      ..color = const Color(0xff627e83)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    if (d.symmetry) c.drawLine(Offset(d.axis, 0), Offset(d.axis, 1024), pen);
    if (selected != null) {
      c.drawRect(selected.bounds.inflate(5), pen);
      if (selected.kind == '图片') {
        final b = selected.bounds;
        for (final pt in [b.topLeft, b.topRight, b.bottomLeft, b.bottomRight])
          c.drawCircle(pt, 6, pen);
      }
      if (selected.kind == '节点') {
        for (final p in selected.points) c.drawCircle(p, 5, pen);
      }
    }
    if (draft?.kind == '节点') {
      for (final p in draft!.points) c.drawCircle(p, 5, pen);
    }
  }
  c.restore();
}

Future<Uint8List> exportSketch(
  SketchDocument d,
  Map<String, Image> images,
) async {
  final rec = PictureRecorder();
  paintSketch(Canvas(rec), d, images);
  final pic = rec.endRecording();
  try {
    final image = await pic.toImage(768, 1024);
    try {
      final data = await image.toByteData(format: ImageByteFormat.png);
      return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    pic.dispose();
  }
}
