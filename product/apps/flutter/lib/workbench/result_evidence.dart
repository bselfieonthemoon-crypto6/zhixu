import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'option_section.dart';
import '../studio_theme.dart' show StudioListRow, StudioStyle;
import '../module_buttons.dart';
import 'draft.dart';

/// Zooms the same area in both images, using the inputs captured with this job.
class ResultEvidence extends StatefulWidget {
  final Json job;
  final Uint8List output;
  const ResultEvidence(this.job, this.output, {super.key});
  @override
  State<ResultEvidence> createState() => _EvidenceState();
}

class _EvidenceState extends State<ResultEvidence> {
  final zoom = TransformationController();
  int area = -1;
  String? basis;
  @override
  void dispose() {
    zoom.dispose();
    super.dispose();
  }

  void reset(VoidCallback change) {
    setState(change);
    zoom.value = Matrix4.identity();
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.job['spec'] as Map? ?? {};
    final refs = widget.job['files'] as Map? ?? {};
    final before = widget.job['before'] as WorkImage?;
    if (before == null) return const SizedBox.shrink();
    final candidates = <String, WorkImage>{'提交时原款': before};
    final params = spec['parameters'] as Map? ?? {};
    final detailParts = <String, String>{};
    if (params['detailReferences'] is String) {
      try {
        for (final r in records(jsonDecode(params['detailReferences'])))
          detailParts[r['imageId']] = r['part'];
      } catch (_) {}
    }
    for (final slot in records(spec['inputs'])) {
      final role = slot['role'];
      final label = role == 'detailReferences'
          ? '细节 · ${detailParts[slot['inputId']] ?? '参考'}'
          : const {
              'sketch': '手绘原稿',
              'reference': '当次材质参考',
              'materialImage': '当次材质参考',
              'styleImage': '当次版型参考',
              'swatch': '面料小样',
              'garmentBack': '服装背面',
              'back': '背面实拍',
              'detail': '局部实拍',
              'garmentDetail': '服装细节',
              'modelImage': '人物参考',
              'model': '模特参考',
              'sceneImage': '场景参考',
            }[role];
      final im = refs[slot['inputId']];
      if (label != null && im is WorkImage && im.id != before.id) {
        var name = label;
        for (int n = 2; candidates.containsKey(name); n++) name = '$label $n';
        candidates[name] = im;
      }
    }
    final regions = records(spec['regions']);
    final region = area < 0 ? null : regions.elementAtOrNull(area);
    final reference = refs[region?['referenceImageId']] as WorkImage?;
    Rect? crop;
    if (region != null) {
      final rect = Rect.fromLTWH(
        (region['x'] as num).toDouble(),
        (region['y'] as num).toDouble(),
        (region['width'] as num).toDouble(),
        (region['height'] as num).toDouble(),
      ).intersect(const Rect.fromLTWH(0, 0, 1, 1));
      if (!rect.isEmpty) crop = rect;
    }
    final name = candidates.containsKey(basis) ? basis! : candidates.keys.first;
    final image = candidates[name]!;
    Widget pane(String label, Uint8List bytes) => Expanded(
      child: Column(
        children: [
          Text(label, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          AspectRatio(
            aspectRatio: .85,
            child: ClipRect(
              child: InteractiveViewer(
                transformationController: zoom,
                minScale: 1,
                maxScale: 7,
                child: _ImageRegion(bytes, crop, key: ObjectKey(bytes)),
              ),
            ),
          ),
        ],
      ),
    );
    return OptionSection(
      childSpacing: StudioStyle.itemGap,
      title: regions.isEmpty ? '原款与参考图 · 同步放大' : '逐框核对修改前后',
      children: [
        if ((spec['keepDetails'] as String? ?? '').isNotEmpty)
          Text('核对主方案细节 · ${spec['keepDetails']}'),
        ModuleButtons(
          minWidth: 96,
          children: [
            for (final label in candidates.keys)
              ChoiceChip(
                label: Text(label),
                selected: name == label && area < 0,
                onSelected: (_) => reset(() {
                  basis = label;
                  area = -1;
                }),
              ),
            for (final (i, _) in regions.indexed)
              ChoiceChip(
                label: Text('区域 ${i + 1}'),
                selected: i == area,
                onSelected: (_) => reset(() {
                  basis = candidates.keys.first;
                  area = i;
                }),
              ),
          ],
        ),
        if (region != null)
          StudioListRow(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              leading: reference == null
                  ? null
                  : Image.memory(
                      reference.file.bytes,
                      width: 54 * StudioStyle.thumbnailAspect,
                      height: 54,
                      fit: StudioStyle.thumbnailFit,
                    ),
              title: Text(region['note']?.toString() ?? '无文字说明'),
              subtitle: Text(reference?.file.name ?? '纯文字修改'),
            ),
          ),
        Row(
          children: [
            pane(area < 0 ? name : '修改前', image.file.bytes),
            const SizedBox(width: 8),
            pane('修改后', widget.output),
          ],
        ),
        TextButton(onPressed: () => reset(() {}), child: const Text('复位缩放')),
      ],
    );
  }
}

class _ImageRegion extends StatefulWidget {
  final Uint8List bytes;
  final Rect? crop;
  const _ImageRegion(this.bytes, this.crop, {super.key});
  @override
  State<_ImageRegion> createState() => _ImageRegionState();
}

class _ImageRegionState extends State<_ImageRegion> {
  ui.Image? photo;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.bytes);
      try {
        final image = (await codec.getNextFrame()).image;
        if (!mounted) {
          image.dispose();
          return;
        }
        setState(() => photo = image);
      } finally {
        codec.dispose();
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    photo?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => photo != null
      ? CustomPaint(painter: _SourceRect(photo!, widget.crop))
      : Center(
          child: failed
              ? const Text('图像无法读取')
              : const CircularProgressIndicator.adaptive(),
        );
}

class _SourceRect extends CustomPainter {
  final ui.Image photo;
  final Rect? crop;
  const _SourceRect(this.photo, this.crop);
  @override
  void paint(Canvas canvas, Size size) {
    final normalized = crop ?? const Rect.fromLTWH(0, 0, 1, 1);
    final src = Rect.fromLTWH(
      normalized.left * photo.width,
      normalized.top * photo.height,
      normalized.width * photo.width,
      normalized.height * photo.height,
    );
    final dst = Alignment.center.inscribe(
      applyBoxFit(BoxFit.contain, src.size, size).destination,
      Offset.zero & size,
    );
    canvas.drawImageRect(
      photo,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  @override
  bool shouldRepaint(_SourceRect old) => old.photo != photo || old.crop != crop;
}
