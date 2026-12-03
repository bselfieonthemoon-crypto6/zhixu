import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'option_section.dart';
import '../studio_theme.dart' show StudioListRow, StudioStyle;
import 'draft.dart';
import '../module_buttons.dart';
import '../dialog_buttons.dart';

Rect? selectedArea(dynamic value) {
  if (value == null || value == '') return null;
  try {
    final r = value is String ? jsonDecode(value) : value;
    final box = Rect.fromLTWH(
      (r['x'] as num).toDouble(),
      (r['y'] as num).toDouble(),
      ((r['width'] ?? r['w']) as num).toDouble(),
      ((r['height'] ?? r['h']) as num).toDouble(),
    ).intersect(const Rect.fromLTWH(0, 0, 1, 1));
    return box.isEmpty ? null : box;
  } catch (_) {
    return null;
  }
}

Json? fabricMeasurement(dynamic value) {
  if (value is String) {
    try {
      value = jsonDecode(value);
    } catch (_) {
      return null;
    }
  }
  return value is Map ? Map<String, dynamic>.from(value) : null;
}

class SwatchCalibration extends StatelessWidget {
  final WorkDraft work;
  final VoidCallback changed, markBounds;
  final FocusNode? widthFocus, heightFocus;
  const SwatchCalibration(
    this.work,
    this.changed,
    this.markBounds, {
    this.widthFocus,
    this.heightFocus,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final im = work.files['swatch']?.firstOrNull;
    if (im == null) return const SizedBox.shrink();
    final m = fabricMeasurement(work.params['swatchMeasurement']);
    final active = m != null && m['imageId'] == im.id;
    final crop = selectedArea(work.params['_crop:swatch:${im.id}']);
    final measuredWidth = double.tryParse('${m?['widthCm']}');
    final area = fabricDimensions(work.params, crop);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: StudioStyle.groupGap,
      children: [
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('使用实测布块长宽'),
          value: active,
          onChanged: (v) {
            if (v) {
              work.params['swatchMeasurement'] = {
                'imageId': im.id,
                'widthCm': '',
                'heightCm': '',
              };
            } else {
              work.params.remove('swatchMeasurement');
            }
            changed();
          },
        ),
        if (active) ...[
          Row(
            children: [
              for (final entry in const [
                ('widthCm', '横宽 / cm'),
                ('heightCm', '纵高 / cm'),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: TextFormField(
                      key: ValueKey('${im.id}-${entry.$1}'),
                      focusNode: entry.$1 == 'widthCm'
                          ? widthFocus
                          : heightFocus,
                      initialValue: '${m[entry.$1] ?? ''}',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(labelText: entry.$2),
                      onChanged: (v) {
                        (work.params['swatchMeasurement'] as Map)[entry.$1] = v;
                        changed();
                      },
                    ),
                  ),
                ),
            ],
          ),
          Text(
            m['bounds'] == null
                ? '实测宽高默认对应整图。若照片带桌面或布片展示留白，请标出织物的实际边界。'
                : '实测长宽已对应标定的布块边界。',
          ),
          ModuleButtons(
            children: [
              OutlinedButton(
                onPressed: markBounds,
                child: const Text('标定实物边界'),
              ),
              if (measuredWidth != null &&
                  measuredWidth.isFinite &&
                  measuredWidth > 0 &&
                  measuredWidth <= 1000)
                OutlinedButton(
                  onPressed: () async {
                    String raw = cm(area.targetWidth);
                    final ratio = await showDialog<int>(
                      context: context,
                      builder: (c) => StatefulBuilder(
                        builder: (c, refresh) {
                          final scale = fabricTargetScale(area.width, raw);
                          return AlertDialog(
                            title: const Text('按目标宽度换算'),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '取样区原宽 ${cm(area.width)} cm，可按 50%–200% 应用。',
                                ),
                                TextFormField(
                                  initialValue: raw,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: '取样区目标覆盖宽度（cm）',
                                  ),
                                  onChanged: (value) =>
                                      refresh(() => raw = value),
                                ),
                                if (scale != null)
                                  Text(
                                    '采用 $scale% · 覆盖宽 ${cm(area.width * scale / 100)} cm',
                                  ),
                              ],
                            ),
                            actions: [
                              DialogButtons(
                                children: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c),
                                    child: const Text('取消'),
                                  ),
                                  FilledButton(
                                    onPressed: scale == null
                                        ? null
                                        : () => Navigator.pop(c, scale),
                                    child: const Text('应用比例'),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    );
                    if (ratio != null &&
                        context.mounted &&
                        work.files['swatch']?.firstOrNull?.id == im.id) {
                      work.params['scale'] = ratio;
                      changed();
                    }
                  },
                  child: const Text('按目标宽度换算'),
                ),
              if (m['bounds'] != null)
                TextButton(
                  onPressed: () {
                    (work.params['swatchMeasurement'] as Map).remove('bounds');
                    changed();
                  },
                  child: const Text('以整图为边界'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

int? fabricTargetScale(double sampledWidth, String requestedWidth) {
  final width = double.tryParse(requestedWidth);
  if (width == null ||
      !width.isFinite ||
      !sampledWidth.isFinite ||
      sampledWidth <= 0)
    return null;
  final percent = 100 * width / sampledWidth;
  return percent >= 50 && percent <= 200 ? percent.round() : null;
}

String cm(num value) => double.parse(
  value.toStringAsFixed(3),
).toString().replaceFirst(RegExp(r'\.0$'), '');
({double width, double height, double targetWidth, double targetHeight})
fabricDimensions(Json p, Rect? crop) {
  final size =
      double.tryParse(
        RegExp(r'^\d+(?:\.\d+)?').firstMatch('${p['swatchSize']}')?.group(0) ??
            '',
      ) ??
      20;
  final ratio = (double.tryParse('${p['scale']}') ?? 100) / 100;
  final m = fabricMeasurement(p['swatchMeasurement']);
  final b = selectedArea(m?['bounds']);
  final visible = crop ?? b;
  final w =
      (double.tryParse('${m?['widthCm']}') ?? size) *
      (visible?.width ?? 1) /
      (b?.width ?? 1);
  final h =
      (double.tryParse('${m?['heightCm']}') ?? size) *
      (visible?.height ?? 1) /
      (b?.height ?? 1);
  return (width: w, height: h, targetWidth: w * ratio, targetHeight: h * ratio);
}

class InputCropPreview extends StatelessWidget {
  final WorkImage image;
  final Rect? crop;
  const InputCropPreview(this.image, this.crop, {super.key});
  @override
  Widget build(BuildContext context) {
    final box = crop ?? const Rect.fromLTWH(0, 0, 1, 1);
    return SizedBox(
      height: 144,
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: 160 * image.aspect * box.width / box.height,
          height: 160,
          child: ClipRect(
            child: LayoutBuilder(
              builder: (context, b) {
                final width = b.maxWidth / box.width,
                    height = b.maxHeight / box.height;
                return Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned(
                      left: -box.left * width,
                      top: -box.top * height,
                      width: width,
                      height: height,
                      child: Image.memory(image.file.bytes, fit: BoxFit.fill),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class FabricBrief extends StatelessWidget {
  final Json parameters;
  final WorkImage? swatch, garment;
  final Rect? crop;
  final bool precropped;
  const FabricBrief(
    this.parameters,
    this.swatch,
    this.garment,
    this.crop, {
    super.key,
    this.precropped = false,
  });
  @override
  Widget build(BuildContext context) {
    final bound = selectedArea(
      fabricMeasurement(parameters['swatchMeasurement'])?['bounds'],
    );
    final scale = fabricDimensions(parameters, crop);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (swatch != null) ...[
          InputCropPreview(swatch!, precropped ? null : crop ?? bound),
          const SizedBox(height: StudioStyle.itemGap),
        ],
        for (final line in [
          '小样有效范围　${cm(scale.width)} × ${cm(scale.height)} cm',
          '按 ${cm(double.tryParse('${parameters['scale']}') ?? 100)}% 应用　${cm(scale.targetWidth)} × ${cm(scale.targetHeight)} cm',
          '纹理方向　${parameters['direction']}',
        ])
          StudioListRow(child: ListTile(dense: true, title: Text(line))),
        if (garment != null && swatch?.digest == garment!.digest)
          const Text('两种用途使用了同一张图片，请核对面料取样范围。'),
      ],
    );
  }
}

List<(String, String)> professionalChecks(String tool, Json p, Json item) {
  final s = p['scope'] == '指定部位' ? p['customScope'] : p['scope'];
  return switch (tool) {
    'tryon' => [
      ('structure', '款式图上的领口、门襟、纽扣与廓形'),
      ('scope', s == '整件服装' ? '整件成衣的布面及保留的辅料' : '仅更换 $s，核对其他衣片'),
      ('fabric', '花型大小、组织及 ${p['direction']}'),
      ('color', '${p['color']}，${p['drape']}'),
    ],
    'look' => [
      ('garment', '服装的正背结构、颜色及细节'),
      ('identity', p['modelMode'] == '参考人物' ? '与参考人物的身份与体型一致' : '所选模特类型与姿态'),
      ('scene', p['sceneMode'] == '参考场景' ? '场景构图与环境光依据' : '拍摄布光与场景设定'),
    ],
    'white' => [
      ('shape', '空心人台廓形、衣片和开口'),
      ('detail', '扣件数量、纹理与局部细节'),
      ('bg', '${p['background']}，衣缘干净完整'),
    ],
    'photo' => [('view', '对应视角与局部构图'), ('details', '按实图核对可见结构、纹理及辅料')],
    'sketch' => [
      ('silhouette', '手绘款的袋位、门襟和廓形'),
      ('material', '材质、花纹来源及色彩'),
      if (p['garmentLength'] != null && p['garmentChest'] != null)
        ('scale', '按衣长和胸围参照核对图案比例'),
    ],
    _ => [],
  };
}

class ProfessionalReview extends StatelessWidget {
  final WorkDraft work;
  final Json job, item;
  final VoidCallback changed;
  const ProfessionalReview(
    this.work,
    this.job,
    this.item,
    this.changed, {
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final spec = job['spec'] as Map?;
    if (spec == null ||
        !['tryon', 'photo', 'white', 'look', 'sketch'].contains(spec['toolId']))
      return const SizedBox.shrink();
    final p = Map<String, dynamic>.of(spec['parameters']),
        tool = spec['toolId'] as String;
    final checks = professionalChecks(tool, p, item);
    final score = work.params.putIfAbsent(
      '_checks:${item['id']}',
      () => <String, dynamic>{},
    );
    final refs = records(spec['inputs']);
    WorkImage? image(String role) =>
        job['files']?[refs
                .where((r) => r['role'] == role)
                .firstOrNull?['inputId']]
            as WorkImage?;
    return OptionSection(
      title: tool == 'tryon' ? '面料打样核对' : '拍摄与设计依据',
      children: [
        if (tool == 'tryon')
          FabricBrief(
            p,
            image('swatch'),
            image('garment'),
            selectedArea(p['swatchCrop']),
            precropped: p['uncroppedSwatchId'] != null,
          ),
        if (tool == 'tryon' &&
            p['garmentRegion'] != null &&
            image('garment') != null) ...[
          const Text('指定衣片的原款局部'),
          InputCropPreview(image('garment')!, selectedArea(p['garmentRegion'])),
        ],
        if (tool == 'photo')
          Text(
            item['metadata']?['observed'] == true ? '此视角有实图依据' : '此视角待以实物核对',
          ),
        if (tool == 'sketch' && p['sketchWorkflow'] == 'garment-v1') ...[
          if ((p['creativePrompt'] as String? ?? '').isNotEmpty)
            Text('创作描述　${p['creativePrompt']}'),
          if (p['garmentColor'] != null) Text('指定配色　${p['garmentColor']}'),
          if (refs.any((r) => r['role'] == 'model'))
            const Text('人物与姿态以提交的模特图为准'),
        ],
        if (tool == 'sketch' && p['sketchView'] != null)
          Text(
            '手绘结构　${p['sketchView']}　·　参考主体　${p['referenceSubject'] ?? '未指定'}',
          ),
        if (tool == 'look') Text('人物　${p['modelMode']}　·　场景　${p['sceneMode']}'),
        for (final (id, label) in checks)
          StudioListRow(
            child: CheckboxListTile.adaptive(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              title: Text(label),
              value: score[id] == 'pass',
              onChanged: (v) {
                score[id] = v == true ? 'pass' : 'pending';
                changed();
              },
            ),
          ),
      ],
    );
  }
}

class InputScopeSummary extends StatelessWidget {
  final WorkDraft work;
  final WorkImage source;
  final String role;
  const InputScopeSummary(this.work, this.source, this.role, {super.key});
  static const views = {
    'neck': '领口',
    'cuff': '袖口',
    'hem': '下摆',
    'back': '背面',
    'front': '正面',
    'side': '侧面',
    'fabric': '面料',
  };
  @override
  Widget build(BuildContext context) {
    if (work.toolId == 'sketch') {
      final r = selectedArea(work.params['_crop:$role:${source.id}']);
      if (r == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(role == 'sketch' ? '提交时使用的手绘范围' : '提交时使用的参考范围'),
          InputCropPreview(source, r),
        ],
      );
    }
    if (work.toolId == 'photo' && work.params['viewRegions'] is String) {
      final markers = jsonDecode(work.params['viewRegions']) as Map;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final marker in markers.entries)
            if (marker.value['imageId'] == source.id &&
                marker.value['role'] == role &&
                selectedArea(marker.value) != null)
              SizedBox(
                width: 112,
                child: Column(
                  children: [
                    Text('${views[marker.key] ?? marker.key}取景'),
                    AspectRatio(
                      aspectRatio: StudioStyle.thumbnailAspect,
                      child: InputCropPreview(
                        source,
                        selectedArea(marker.value),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      );
    }
    return const SizedBox.shrink();
  }
}
