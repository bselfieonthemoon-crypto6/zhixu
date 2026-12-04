import '../record_pager.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';
import 'workbench_actions.dart';
import 'option_section.dart';
import '../studio_theme.dart' show StudioStyle;
import 'draft.dart';
import 'element_reference_input.dart';
import 'detail_reference_input.dart';
import 'image_editor_surface.dart';

final _elements = {
  '装饰工艺': ['刺绣', '印花', '贴布', '珠饰', '蕾丝'],
  '辅料配饰': ['纽扣', '拉链', '五金', '织带', '流苏'],
  '局部细节': ['口袋', '滚边', '褶皱', '拼接', '其他'],
};
const _placements = ['领口', '胸前', '袖口', '肩部', '腰部', '下摆', '背部'];

class ElementsVersion {
  final int number;
  final String id, instruction;
  final Json? item, job;
  Json? analysis;
  final aliases = <String>{};
  final seenSuggestions = <String>{};
  ElementsVersion(
    this.number,
    this.id,
    this.instruction, {
    this.item,
    this.job,
  });
}

/// The source identity is part of each saved task's spec. Sorting by task time
/// reconstructs a page after login; HD copies remain aliases of their design.
List<ElementsVersion> elementsTimeline(WorkDraft work, List<Json> jobs) {
  final original = work.original ?? work.source;
  if (original == null) return [];
  final root = ElementsVersion(0, original.file.galleryId ?? original.id, '');
  final versions = [root], byId = {original.id: root, root.id: root};
  final sorted = jobs.reversed.toList();
  if (sorted.every((job) => job['createdAt'] is String)) {
    sorted.sort((a, b) => (a['createdAt'] as String).compareTo(b['createdAt']));
  }
  for (final job in sorted) {
    final spec = job['spec'] as Map?, p = spec?['parameters'] as Map?;
    final base =
        (spec?['inputs'] as List?)
            ?.whereType<Map>()
            .where((v) => v['role'] == 'originalImage')
            .firstOrNull?['inputId'] ??
        (job['before'] as WorkImage?)?.id;
    final rootId = p?['originalBaseId'];
    if (spec?['toolId'] != null && spec?['toolId'] != 'elements') continue;
    if (spec?['workInstanceId'] != null && spec?['workInstanceId'] != work.id)
      continue;
    if (rootId != null && rootId != original.id && rootId != root.id) continue;
    if (rootId == null && !byId.containsKey(base)) continue;
    final operation = spec?['operation'] ?? job['operation'] ?? 'generate';
    for (final item in records(job['items'])) {
      if (item['status'] != 'settled') continue;
      final id = item['id'] as String;
      final meta = item['metadata'] as Map?;
      ElementsVersion? node;
      if (item['kind'] == 'analysis' &&
          ['refresh', 'analyze'].contains(operation)) {
        node = byId[base];
      } else if (item['kind'] == 'image' &&
          ['hd', 'preview_hd'].contains(operation)) {
        final parent = byId[base];
        if (parent != null) {
          parent.aliases.add(id);
          byId[id] = parent;
        }
      } else if (item['kind'] == 'image' &&
          operation == 'generate' &&
          !byId.containsKey(id)) {
        node = ElementsVersion(
          versions.length,
          id,
          (p?['inputText'] ?? p?['elementDetail'] ?? '').toString(),
          job: job,
          item: item,
        );
        versions.add(node);
        byId[id] = node;
      }
      final analysis = meta?['analysis'];
      if (node != null && analysis is Map && analysis['suggestions'] is List) {
        if (item['kind'] == 'image') {
          final enrichment = meta?['enrichment'];
          if (enrichment is! Map ||
              !['completed', 'fallback'].contains(enrichment['status']) ||
              item['output']?['sha256'] == null ||
              enrichment['sha256'] != item['output']?['sha256'] ||
              !['fallback', 'recognized'].contains(analysis['source']))
            continue;
        }
        node.analysis = Map<String, dynamic>.from(analysis);
        node.seenSuggestions.addAll(_ideas(node.analysis));
      }
    }
  }
  return versions
      .where((v) => v.item == null || !galleryImageRemoved(v.item!))
      .toList();
}

List<String> _ideas(Json? a) => (a?['suggestions'] as List? ?? [])
    .whereType<String>()
    .where((s) => s.trim().isNotEmpty)
    .toSet()
    .toList();

class ElementsStudioControls extends StatefulWidget {
  final WorkDraft work;
  final FocusNode? instructionFocus;
  final List<Json> jobs;
  final bool busy;
  final VoidCallback changed;
  final Future<void> Function(String) submit, useVersion;
  final Widget Function(VoidCallback submit)? primaryControls;
  final Widget Function(Widget editor, Widget submission, Widget assistant)?
  arrange;
  final Future<WorkImage?> Function()? pickReference;
  final GlobalKey<DetailReferenceInputState>? referenceAnnotationKey;
  final Future<void> Function()? addReferencesFromDevice,
      addReferencesFromCloud;
  final Future<void> Function(List<DropItem> files)? dropReferences;
  final Future<void> Function(Json, Json)? previewVersion;
  const ElementsStudioControls({
    super.key,
    required this.work,
    this.instructionFocus,
    required this.jobs,
    required this.busy,
    required this.changed,
    required this.submit,
    required this.useVersion,
    this.primaryControls,
    this.arrange,
    this.pickReference,
    this.referenceAnnotationKey,
    this.addReferencesFromDevice,
    this.addReferencesFromCloud,
    this.dropReferences,
    this.previewVersion,
  });
  @override
  State<ElementsStudioControls> createState() => _ElementsStudioControlsState();
}

class _ElementsStudioControlsState extends State<ElementsStudioControls> {
  int historyPage = 0;
  WorkDraft get w => widget.work;
  Json get p => w.params;
  String? issue;
  bool pending = false;
  bool get busy => widget.busy || pending;
  late final Map<String, TextEditingController> text;
  @override
  void initState() {
    super.initState();
    text = {
      for (final k in ['elementDetail', 'elementPlacement', 'inputText'])
        k: TextEditingController(text: p[k]?.toString() ?? ''),
    };
  }

  @override
  void didUpdateWidget(ElementsStudioControls old) {
    super.didUpdateWidget(old);
    if (old.work.id != widget.work.id) historyPage = 0;
    sync();
  }

  void sync() {
    for (final entry in text.entries) {
      final value = p[entry.key]?.toString() ?? '';
      if (entry.value.text != value)
        entry.value.value = TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length),
        );
    }
  }

  @override
  void dispose() {
    for (final c in text.values) c.dispose();
    super.dispose();
  }

  void change([VoidCallback? update]) {
    setState(() {
      update?.call();
      sync();
      issue = null;
    });
    widget.changed();
  }

  Future<void> action(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      pending = true;
      issue = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => issue = e.toString());
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Widget heading(String s) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 24, 0, 12),
    child: Semantics(
      header: true,
      child: Text(s, style: StudioStyle.sectionTitle(context)),
    ),
  );
  Widget field(String id, String label, {String? hint, bool multi = false}) =>
      TextFormField(
        controller: text[id],
        focusNode: id == 'inputText' ? widget.instructionFocus : null,
        enabled: !busy,
        maxLength: switch (id) {
          'elementDetail' => 200,
          'elementPlacement' => 300,
          _ => null,
        },
        minLines: multi ? 2 : 1,
        maxLines: multi ? 5 : 1,
        decoration: InputDecoration(labelText: label, hintText: hint),
        onChanged: (s) {
          p[id] = s;
          widget.changed();
          setState(() {});
        },
      );
  ElementsVersion? active(List<ElementsVersion> vs) {
    final image = w.source;
    if (image == null) return null;
    final id = image.file.galleryId ?? image.id;
    return vs
        .where(
          (v) =>
              v.id == id ||
              v.aliases.contains(id) ||
              v.number == 0 && w.original?.id == image.id,
        )
        .firstOrNull;
  }

  Future<void> select(ElementsVersion version) async {
    if (version.number == 0) {
      change(() {
        p['anchorMode'] = '回到原稿';
        p['_version'] = 0;
        w.selections.clear();
      });
    } else {
      await widget.useVersion(version.id);
      if (mounted)
        change(() {
          p['_version'] = version.number;
          p['anchorMode'] = '当前版本';
          w.selections.clear();
        });
    }
  }

  Future<void> useIdea(ElementsVersion version, String idea) async {
    if (active(elementsTimeline(w, widget.jobs))?.id != version.id)
      await select(version);
    if (!mounted) return;
    change(() {
      p['inputText'] = idea;
      p['elementCategory'] = '';
      p['elementDetail'] = '';
      p['elementPlacement'] = '';
      w.selections.clear();
    });
  }

  void rememberIdeas(List<ElementsVersion> timeline) {
    final root = timeline.firstOrNull?.id;
    final seen = <String>{
      if (root != null && p['_suggestionsOriginal'] == root)
        ...(p['_usedSuggestions'] as List? ?? []).whereType<String>(),
      for (final v in timeline) ...v.seenSuggestions,
    }.toList();
    p['_suggestionsOriginal'] = root;
    p['_usedSuggestions'] = seen
        .skip(seen.length > 120 ? seen.length - 120 : 0)
        .toList();
  }

  Future<void> submit(String op, List<ElementsVersion> vs) async {
    rememberIdeas(vs);
    widget.changed();
    await widget.submit(op);
  }

  Future<void> markPoint() async {
    final image = w.source;
    if (image == null) return;
    Offset? point = w.selections.firstOrNull?.box.center;
    final chosen = await showImageEditor<Offset>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, refresh) => ImageEditorPanel(
          title: '标记元素位置',
          child: LayoutBuilder(
            builder: (c, b) {
              final width = b.maxWidth.isFinite ? b.maxWidth : 450.0;
              final h = MediaQuery.sizeOf(c).height * .5;
              final imageWidth = width < h * image.aspect
                      ? width
                      : h * image.aspect,
                  imageHeight = imageWidth / image.aspect;
              return Center(
                child: SizedBox(
                  width: imageWidth,
                  height: imageHeight,
                  child: GestureDetector(
                    key: const ValueKey('elements-placement-surface'),
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (e) => refresh(
                      () => point = Offset(
                        (e.localPosition.dx / imageWidth).clamp(0, 1),
                        (e.localPosition.dy / imageHeight).clamp(0, 1),
                      ),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.memory(image.file.bytes, fit: BoxFit.fill),
                        if (point != null)
                          Positioned(
                            left: imageWidth * point!.dx - 10,
                            top: imageHeight * point!.dy - 10,
                            child: const Icon(
                              Icons.gps_fixed,
                              color: Colors.deepOrange,
                              size: 20,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: point == null ? null : () => Navigator.pop(c, point),
              child: const Text('使用此位置'),
            ),
          ],
        ),
      ),
    );
    if (chosen != null && mounted && w.source == image)
      change(
        () => w.selections = [
          Selection(Rect.fromCenter(center: chosen, width: 0, height: 0), ''),
        ],
      );
  }

  @override
  Widget build(BuildContext context) {
    final vs = elementsTimeline(w, widget.jobs), current = active(vs);
    final indexPage = historyPage.clamp(
      0,
      vs.isEmpty ? 0 : (vs.length - 1) ~/ recordPageSize,
    );
    final source = w.source;
    final valid =
        source != null &&
        [
          p['elementCategory'],
          p['elementDetail'],
          p['inputText'],
        ].any((v) => v is String && v.trim().isNotEmpty);
    final point = w.selections.firstOrNull?.box.center;
    final instruction = field(
      'inputText',
      '本轮指令',
      hint: '补充元素大小、材质、颜色及保留要求',
      multi: true,
    );
    final submission = <Widget>[
      widget.primaryControls?.call(
            () => action(() => submit('generate', vs)),
          ) ??
          WorkbenchActions(
            maxColumns: 2,
            children: [
              FilledButton(
                onPressed: !valid || busy
                    ? null
                    : () => action(() => submit('generate', vs)),
                child: const Text('生成加元素效果'),
              ),
            ],
          ),
      if (!valid) Text(source == null ? '先添加服装原图。' : '填写本轮指令，或在「元素与位置」中选择元素。'),
      if (issue != null)
        Text(
          issue!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ];
    final editingOptions = <Widget>[
      OptionSection(
        key: ValueKey('elements:${w.id}:features'),
        title: '元素与位置',
        summary: [
          p['elementCategory'],
          p['elementDetail'],
          if (point == null) p['elementPlacement'],
          if (point != null) '已标记位置',
        ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' · '),
        children: [
          heading('选择元素'),
          for (final e in _elements.entries) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 8),
              child: Text(e.key),
            ),
            WorkbenchActions(
              minWidth: 68,
              maxColumns: 5,
              children: [
                for (final s in e.value)
                  ChoiceChip(
                    label: Text(s),
                    selected: p['elementCategory'] == s,
                    onSelected: busy
                        ? null
                        : (v) =>
                              change(() => p['elementCategory'] = v ? s : ''),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          field('elementDetail', '元素细节', hint: '例如花朵刺绣、金属纽扣'),
          heading('添加位置'),
          if (point == null) ...[
            WorkbenchActions(
              minWidth: 70,
              maxColumns: 4,
              children: [
                for (final s in _placements)
                  ChoiceChip(
                    label: Text(s),
                    selected: p['elementPlacement'] == s,
                    onSelected: busy
                        ? null
                        : (v) => change(() => p['elementPlacement'] = v ? s : ''),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            field('elementPlacement', '自定义位置'),
          ] else
            const Text('本次按图片上的标记定位。清除标记后可改用部位。'),
          const SizedBox(height: 8),
          WorkbenchActions(
            maxColumns: 2,
            children: [
              OutlinedButton.icon(
                onPressed: busy || source == null
                    ? null
                    : () => action(markPoint),
                icon: const Icon(Icons.gps_fixed),
                label: Text(point == null ? '在图上标记位置' : '修改位置标记'),
              ),
              if (point != null)
                TextButton(
                  onPressed: busy ? null : () => change(w.selections.clear),
                  child: Text(
                    '清除标记 ${(point.dx * 100).round()}% / ${(point.dy * 100).round()}%',
                  ),
                ),
            ],
          ),
        ],
      ),
      ElementReferenceInput(
        key: ValueKey('elements:${w.id}:references'),
        work: w,
        busy: busy,
        pick: widget.pickReference,
        annotationKey: widget.referenceAnnotationKey,
        addFromDevice: widget.addReferencesFromDevice,
        addFromCloud: widget.addReferencesFromCloud,
        onDrop: widget.dropReferences,
        changed: change,
      ),
    ];
    final assistant = OptionSection(
      key: ValueKey('elements:${w.id}:history'),
      title: '设计助手与版本',
      childSpacing: StudioStyle.itemGap,
      summary: current == null ? '' : '当前基准 V${current.number}',
      children: [
        if (source == null) const Text('添加服装原图后，可分析面料、选择元素或输入设计想法。'),
        for (final v
            in vs.skip(indexPage * recordPageSize).take(recordPageSize)) ...[
          if (v.instruction.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: Card(
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(v.instruction),
                ),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                spacing: StudioStyle.itemGap,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '设计助手 · V${v.number}${v.number == 0 ? ' 原稿' : ''}',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      if (current == v)
                        const Icon(Icons.check_circle, size: 18),
                    ],
                  ),
                  if (v.analysis?['category'] != null ||
                      v.analysis?['fabric'] != null)
                    Text(
                      [
                        v.analysis?['category'],
                        v.analysis?['fabric'],
                      ].whereType<String>().join(' · '),
                    ),
                  if (v.analysis?['source'] == 'fallback')
                    const Text('识别暂不可用，以下为默认工艺建议。'),
                  if (_ideas(v.analysis).isNotEmpty)
                    WorkbenchActions(
                      minWidth: 180,
                      maxColumns: 2,
                      children: [
                        for (final idea in _ideas(v.analysis))
                          TextButton.icon(
                            onPressed: busy
                                ? null
                                : () => action(() => useIdea(v, idea)),
                            icon: const Icon(Icons.add, size: 16),
                            label: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(idea),
                            ),
                          ),
                      ],
                    ),
                  WorkbenchActions(
                    maxColumns: 2,
                    children: [
                      if (current != v)
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => action(() => select(v)),
                          child: Text('以 V${v.number} 为基准'),
                        ),
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => action(() async {
                                if (current != v) await select(v);
                                await submit(
                                  _ideas(v.analysis).isEmpty
                                      ? 'analyze'
                                      : 'refresh',
                                  vs,
                                );
                              }),
                        child: Text(
                          _ideas(v.analysis).isEmpty ? '分析此版本' : '换一批建议',
                        ),
                      ),
                      if (v.job != null &&
                          v.item != null &&
                          widget.previewVersion != null)
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => action(
                                  () => widget.previewVersion!(v.job!, v.item!),
                                ),
                          child: const Text('原图对比'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        RecordPager(
          page: indexPage,
          hasNext: (indexPage + 1) * recordPageSize < vs.length,
          onPrevious: () => setState(() => historyPage = indexPage - 1),
          onNext: () => setState(() => historyPage = indexPage + 1),
        ),
        OutlinedButton(
          onPressed: busy || source == null
              ? null
              : () => action(() => submit('hd', vs)),
          child: const Text('高清重绘'),
        ),
      ],
    );
    if (widget.arrange case final arrange?) {
      return arrange(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading('设计想法'),
            instruction,
            const SizedBox(height: 16),
            ...editingOptions,
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: submission,
        ),
        assistant,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading('设计想法'),
        instruction,
        const SizedBox(height: 12),
        ...submission,
        const SizedBox(height: 16),
        ...editingOptions,
        assistant,
      ],
    );
  }
}
