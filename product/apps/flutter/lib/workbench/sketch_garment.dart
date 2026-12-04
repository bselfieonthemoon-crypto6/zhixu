import 'package:material_ui/material_ui.dart';
import '../studio_api.dart';
import '../studio_theme.dart';
import 'draft.dart';
import 'option_section.dart';
import 'results_canvas.dart';
import 'sketch_library.dart';

const _presets = {
  '变真实服装': '依照线稿制作真实成衣，保持廓形比例、衣片和缝线结构，用柔和光线表现面料质感与立体剪裁。',
  '面料填充服装': WorkDraft.sketchFabricPrompt,
  '还原细节': '逐项还原领型、袖口、门襟、腰线、口袋和下摆，让线稿中的结构细节在成衣上清晰可辨。',
  '女模着装': '让成年女模特穿着线稿所示服装，以自然自信的姿态拍摄柔光全身时装照。',
  '男模着装': '让成年男模特穿着线稿所示服装，以挺拔自然的站姿拍摄柔光全身时装照。',
  '女童着装': '让女童模特穿着线稿所示童装，自然站立，拍摄明亮、活泼的全身童装目录照片。',
  '男童着装': '让男童模特穿着线稿所示童装，以轻松的站姿拍摄明亮、自然的全身童装目录照片。',
};
const _modelPresets = {'女模着装', '男模着装', '女童着装', '男童着装'};

void _setPreset(WorkDraft w, String? preset) {
  final previous = _presets[w.params['_garmentPreset']];
  var description = (w.params['creativePrompt'] ?? '').toString();
  if (previous != null)
    description = description.replaceFirst(previous, '').trim();
  w.params['_garmentPreset'] = preset;
  if (_modelPresets.contains(preset)) w.params['presentation'] = '模特上身 · 正面';
  w.params['creativePrompt'] = [
    if (preset != null) _presets[preset]!,
    if (description.isNotEmpty) description,
  ].join('\n');
}

void reconcileSketchReference(WorkDraft w, String role) {
  if (role == 'model') w.params['presentation'] = '模特上身 · 正面';
  if (role == 'model' && _modelPresets.contains(w.params['_garmentPreset'])) {
    _setPreset(w, null);
  }
}

void reconcileSketchPresentation(WorkDraft w) {
  if (w.params['presentation'] != '模特上身 · 正面' &&
      _modelPresets.contains(w.params['_garmentPreset'])) {
    _setPreset(w, null);
  }
}

void reconcileSketchReferenceRemoval(WorkDraft w, String role) {
  if (role == 'reference' &&
      w.files[role]?.isNotEmpty != true &&
      w.params['_garmentPreset'] == '面料填充服装') {
    _setPreset(w, null);
  }
}

class SketchGarmentControls extends StatefulWidget {
  const SketchGarmentControls({
    super.key,
    required this.work,
    required this.changed,
    required this.promptFocus,
    required this.busy,
    this.advancedController,
  });
  final WorkDraft work;
  final VoidCallback changed;
  final FocusNode promptFocus;
  final bool busy;
  final ExpansibleController? advancedController;
  @override
  State<SketchGarmentControls> createState() => _SketchGarmentControlsState();
}

class _SketchGarmentControlsState extends State<SketchGarmentControls> {
  String get prompt => (widget.work.params['creativePrompt'] ?? '').toString();
  late final controller = TextEditingController(text: prompt);
  @override
  void didUpdateWidget(SketchGarmentControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (controller.text != prompt) {
      controller.value = TextEditingValue(
        text: prompt,
        selection: TextSelection.collapsed(offset: prompt.length),
      );
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.work;
    final model = w.showInput('model') && w.files['model']?.isNotEmpty == true;
    final summary = [
      if (w.params['_garmentPreset'] case final String preset) preset,
      if ((w.params['garmentColor'] ?? '').toString().isNotEmpty &&
          ((w.files['reference'] ?? []).isEmpty ||
              w.params['colorSource'] == '自定义'))
        w.params['garmentColor'].toString(),
      if (prompt.isNotEmpty && w.params['_garmentPreset'] == null) '已填写创作描述',
    ];
    return OptionSection(
      title: '配色与创作要求（选填）',
      controller: widget.advancedController,
      summary: summary.isEmpty ? '' : summary.join(' · '),
      children: [
        Text('预设提示词', style: StudioStyle.sectionTitle(context)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final preset in _presets.keys)
              ChoiceChip(
                label: Text(preset),
                selected: w.params['_garmentPreset'] == preset,
                onSelected:
                    widget.busy ||
                        model && _modelPresets.contains(preset) ||
                        preset == '面料填充服装' && w.files['reference']?.isNotEmpty != true
                    ? null
                    : (on) {
                        _setPreset(w, on ? preset : null);
                        widget.changed();
                      },
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text('配色方案', style: StudioStyle.sectionTitle(context)),
        const SizedBox(height: 8),
        IgnorePointer(
          ignoring: widget.busy,
          child: SketchGarmentPalette(
            value:
                (w.files['reference'] ?? []).isNotEmpty &&
                    w.params['colorSource'] != '自定义'
                ? ''
                : w.params['garmentColor']?.toString() ?? '',

            onChanged: (value) {
              w.params['garmentColor'] = value;
              w.params['colorSource'] = value.isEmpty ? '参考图' : '自定义';
              w.params['colorDetail'] = value;
              widget.changed();
            },
          ),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: controller,
          focusNode: widget.promptFocus,
          readOnly: widget.busy,
          maxLength: 4000,
          minLines: 3,
          maxLines: 7,
          decoration: const InputDecoration(
            labelText: '创作描述',
            hintText: '描述成衣的面料、剪裁或穿着效果',
          ),
          onChanged: (value) {
            w.params['creativePrompt'] = value;
            if (value.isEmpty) w.params.remove('_garmentPreset');
            widget.changed();
          },
        ),
      ],
    );
  }
}

Json? sketchGarmentPreviewJob(WorkDraft work, List<Json> jobs) {
  final source = work.source;
  if (source == null) return null;
  return jobs
      .where(
        (job) =>
            job['spec']?['operation'] == 'generate' &&
            records(job['spec']?['inputs']).any(
              (input) =>
                  input['role'] == 'sketch' && input['inputId'] == source.id,
            ),
      )
      .firstOrNull;
}

class SketchGarmentPreview extends StatefulWidget {
  const SketchGarmentPreview({
    super.key,
    required this.work,
    required this.jobs,
    required this.api,
    required this.openSketch,
    required this.openResult,
  });
  final WorkDraft work;
  final List<Json> jobs;
  final StudioApi api;
  final VoidCallback openSketch;
  final void Function(Json job, Json item) openResult;
  @override
  State<SketchGarmentPreview> createState() => _SketchGarmentPreviewState();
}

class _SketchGarmentPreviewState extends State<SketchGarmentPreview> {
  String? selected;
  @override
  Widget build(BuildContext context) {
    final source = widget.work.source;
    final job = sketchGarmentPreviewJob(widget.work, widget.jobs);
    final results = records(job?['items']).where(hasResultImage).toList();
    final current = selected == 'source'
        ? null
        : results.where((item) => item['id'] == selected).firstOrNull ??
              results.firstOrNull;
    final label = current == null ? '结构线稿' : '成衣效果';
    final open = current == null
        ? widget.openSketch
        : () => widget.openResult(job!, current);
    return StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('图像预览', style: StudioStyle.sectionTitle(context)),
              ),
              if (source != null)
                IconButton(
                  tooltip: '放大$label',
                  onPressed: open,
                  icon: const Icon(Icons.open_in_full, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Material(
              color: StudioStyle.canvas,
              child: InkWell(
                onTap: source == null ? null : open,
                child: SizedBox(
                  height: source == null ? 112 : 260,
                  child: current != null
                      ? CloudResultThumbnail(
                          key: ValueKey(current['id']),
                          api: widget.api,
                          id: current['id'],
                        )
                      : source == null
                      ? const Center(child: Text('上传线稿后即可预览'))
                      : Image.memory(
                          source.file.bytes,
                          fit: StudioStyle.thumbnailFit,
                          cacheWidth: 800,
                          semanticLabel: label,
                        ),
                ),
              ),
            ),
          ),
          if (results.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('结构线稿'),
                  selected: current == null,
                  onSelected: (_) => setState(() => selected = 'source'),
                ),
                for (final (index, item) in results.indexed)
                  ChoiceChip(
                    label: Text('成衣效果 ${index + 1}'),
                    selected: current == item,
                    onSelected: (_) => setState(() => selected = item['id']),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
