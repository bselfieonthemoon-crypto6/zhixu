import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../studio_theme.dart';
import 'draft.dart';

/// Uses the same field values as the quote. Coordinates are relative to the
/// full source image, including on narrow layouts.
class StudioComposition extends StatefulWidget {
  const StudioComposition(this.work, this.changed, {super.key});
  final WorkDraft work;
  final VoidCallback changed;

  @override
  State<StudioComposition> createState() => _StudioCompositionState();
}

class _StudioCompositionState extends State<StudioComposition> {
  WorkDraft get work => widget.work;
  bool compareOriginal = false;

  @override
  void didUpdateWidget(StudioComposition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.work.id != work.id) compareOriginal = false;
  }

  void applySettings(Map<String, dynamic> settings) {
    work.params.addAll(settings);
    widget.changed();
  }

  ({double percentage, double extent, double start})? _marginDrag;

  double value(String key) => (work.params[key] as num?)?.toDouble() ?? 0;

  double fraction(String key) {
    final spec = work.fields.firstWhere((f) => f['id'] == key);
    return (value(key) - (spec['min'] as num)) /
        ((spec['max'] as num) - (spec['min'] as num));
  }

  void move(Offset point, Size size) {
    final x = (point.dx / size.width).clamp(0.0, 1.0);
    final y = (point.dy / size.height).clamp(0.0, 1.0);
    final fractions = work.toolId == 'print-placement'
        ? {'positionX': x, 'positionY': y}
        : {'azimuth': x, 'elevation': 1 - y};
    for (final entry in fractions.entries) {
      final field = work.fields.firstWhere((f) => f['id'] == entry.key);
      final min = field['min'] as num, max = field['max'] as num;
      work.params[entry.key] =
          (work.toolId == 'print-placement'
                  ? entry.value * 100
                  : min + (max - min) * entry.value)
              .round()
              .clamp(min, max);
    }
    widget.changed();
  }

  Widget marginHandle(
    String edge,
    Alignment alignment,
    Size imageSize,
    Map<String, double> margins,
  ) {
    final horizontal = edge == 'left' || edge == 'right';
    return Align(
      alignment: alignment,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (event) {
          _marginDrag = (
            percentage: margins[edge]! * 100,
            extent: horizontal ? imageSize.width : imageSize.height,
            start: horizontal
                ? event.globalPosition.dx
                : event.globalPosition.dy,
          );
        },
        onPanUpdate: (event) {
          final drag = _marginDrag;
          if (drag == null || drag.extent <= 0) return;
          final position = horizontal
              ? event.globalPosition.dx
              : event.globalPosition.dy;
          final direction = edge == 'left' || edge == 'top' ? -1 : 1;
          final next =
              (drag.percentage +
                      (position - drag.start) / drag.extent * 100 * direction)
                  .clamp(0, 150)
                  .round();
          if (next == (margins[edge]! * 100).round()) return;
          if (work.params['scale'] != '自定义') {
            for (final e in margins.entries) {
              work.params[e.key] = (e.value * 100).round();
            }
            work.params['scale'] = '自定义';
          }
          work.params[edge] = next;
          widget.changed();
        },
        onPanEnd: (_) => _marginDrag = null,
        onPanCancel: () => _marginDrag = null,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(
            child: Material(
              color: StudioStyle.surface,
              borderRadius: BorderRadius.circular(8),
              child: Icon(
                horizontal ? Icons.swap_horiz : Icons.swap_vert,
                size: 20,
                color: StudioStyle.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }

  ColorFilter colorFilter() {
    final preset =
        work.tool['colorPresets']?[work.params['filter']] as List? ?? const [];
    double setting(String key, int i, int limit) =>
        (value(key) + (i < preset.length ? preset[i] as num : 0))
            .clamp(-limit, limit)
            .toDouble();
    final brightness = 1 + setting('brightness', 0, 100) / 100;
    final gain = 1 + setting('contrast', 1, 100) / 100;
    final sat = 1 + setting('saturation', 2, 100) / 100;
    final angle = setting('hue', 3, 180) * math.pi / 180;
    final temp = setting('temperature', 4, 100) * .004;
    final warmth = [1 + temp, 1, 1 - temp];
    const luminance = [.213, .715, .072];
    const rotation = [
      [-.213, -.715, .928],
      [.143, .14, -.283],
      [-.787, .715, .072],
    ];
    return ColorFilter.matrix([
      for (var row = 0; row < 3; row++) ...[
        for (var col = 0; col < 3; col++)
          (luminance[col] +
                  ((row == col ? 1 : 0) - luminance[col]) *
                      math.cos(angle) *
                      sat +
                  rotation[row][col] * math.sin(angle) * sat) *
              gain *
              brightness *
              warmth[row],
        0,
        127.5 * (1 - gain),
      ],
      0,
      0,
      0,
      1,
      0,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final source = work.source!;
    final original = Image.memory(
      source.file.bytes,
      fit: BoxFit.contain,
      cacheWidth: 640,
    );
    final tool = work.toolId;
    final adjustable = tool == 'relight' || tool == 'print-placement';
    final scale =
        double.tryParse('${work.params['scale']}'.replaceAll('倍', '')) ?? 1;
    double margin(String key) => tool != 'outpaint'
        ? 0
        : work.params['scale'] == '自定义'
        ? value(key) / 100
        : (scale - 1) / 2;
    final left = margin('left'),
        right = margin('right'),
        top = margin('top'),
        bottom = margin('bottom');
    final aspect = source.aspect * (1 + left + right) / (1 + top + bottom);
    final artwork = work.files['artwork']?.firstOrNull;
    return StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(switch (tool) {
            'outpaint' => '扩图画布 · 拖动调整四边',
            'print-placement' => '图案位置 · 拖动调整',
            'relight' => '主光位置 · 拖动调整',
            _ => '调色预览',
          }, style: StudioStyle.sectionTitle(context)),
          const SizedBox(height: StudioStyle.itemGap),
          if (tool == 'outpaint' || tool == 'relight') ...[
            Wrap(
              spacing: StudioStyle.itemGap,
              runSpacing: StudioStyle.itemGap,
              children: [
                for (final entry
                    in (tool == 'outpaint'
                            ? const {
                                '左侧留文案位': {
                                  'scale': '自定义',
                                  'left': 60,
                                  'right': 0,
                                  'top': 0,
                                  'bottom': 0,
                                },
                                '右侧留文案位': {
                                  'scale': '自定义',
                                  'left': 0,
                                  'right': 60,
                                  'top': 0,
                                  'bottom': 0,
                                },
                                '补足头顶留白': {
                                  'scale': '自定义',
                                  'left': 0,
                                  'right': 0,
                                  'top': 30,
                                  'bottom': 0,
                                },
                              }
                            : const {
                                '商品均匀受光': {
                                  'lighting': '电商棚拍',
                                  'azimuth': 0,
                                  'elevation': 25,
                                  'intensity': 45,
                                },
                                '侧光突出纹理': {
                                  'lighting': '戏剧侧光',
                                  'azimuth': -65,
                                  'elevation': 25,
                                  'intensity': 65,
                                },
                              })
                        .entries)
                  ActionChip(
                    label: Text(entry.key),
                    onPressed: () => applySettings(entry.value),
                  ),
              ],
            ),
            const SizedBox(height: StudioStyle.itemGap),
          ],
          if (tool == 'color-adjust' && work.params['filter'] != '原图')
            Text(
              '手动微调会叠加在所选滤镜上。切换滤镜会保留微调。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (tool == 'color-adjust')
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => compareOriginal = !compareOriginal),
                icon: const Icon(Icons.compare_outlined),
                label: Text(compareOriginal ? '查看调色效果' : '对照原图'),
              ),
            ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: AspectRatio(
                aspectRatio: aspect,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: LayoutBuilder(
                    builder: (_, box) {
                      final size = box.biggest;
                      return GestureDetector(
                        onTapDown: adjustable
                            ? (e) => move(e.localPosition, size)
                            : null,
                        onPanUpdate: adjustable
                            ? (e) => move(e.localPosition, size)
                            : null,
                        child: ColoredBox(
                          color: StudioStyle.lilacSoft,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Positioned(
                                left: size.width * left / (1 + left + right),
                                right: size.width * right / (1 + left + right),
                                top: size.height * top / (1 + top + bottom),
                                bottom:
                                    size.height * bottom / (1 + top + bottom),
                                child:
                                    tool == 'color-adjust' && !compareOriginal
                                    ? ColorFiltered(
                                        colorFilter: colorFilter(),
                                        child: original,
                                      )
                                    : original,
                              ),
                              if (tool == 'outpaint')
                                for (final e in const {
                                  'left': Alignment.centerLeft,
                                  'right': Alignment.centerRight,
                                  'top': Alignment.topCenter,
                                  'bottom': Alignment.bottomCenter,
                                }.entries)
                                  marginHandle(
                                    e.key,
                                    e.value,
                                    Size(
                                      size.width / (1 + left + right),
                                      size.height / (1 + top + bottom),
                                    ),
                                    {
                                      'left': left,
                                      'right': right,
                                      'top': top,
                                      'bottom': bottom,
                                    },
                                  ),
                              if (tool == 'print-placement' && artwork != null)
                                Positioned(
                                  left: size.width * value('positionX') / 100,
                                  top: size.height * value('positionY') / 100,
                                  child: FractionalTranslation(
                                    translation: const Offset(-.5, -.5),
                                    child: Transform.rotate(
                                      angle: value('rotation') * math.pi / 180,
                                      child: Image.memory(
                                        artwork.file.bytes,
                                        width: size.width * value('size') / 100,
                                        cacheWidth: 240,
                                      ),
                                    ),
                                  ),
                                ),
                              if (tool == 'relight')
                                Positioned(
                                  left: fraction('azimuth') * size.width - 14,
                                  top:
                                      (1 - fraction('elevation')) *
                                          size.height -
                                      14,
                                  child: const CircleAvatar(
                                    radius: 14,
                                    backgroundColor: StudioStyle.lime,
                                    child: Icon(
                                      Icons.light_mode,
                                      size: 18,
                                      color: StudioStyle.ink,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
