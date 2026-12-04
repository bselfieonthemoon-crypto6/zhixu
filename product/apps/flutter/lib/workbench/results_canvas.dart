import '../image_spec_caption.dart';
import '../task_cancel_button.dart';
import '../task_policy.dart';
import '../record_pager.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'option_section.dart';
import 'studio_analysis_result.dart';
import '../gallery_actions.dart' show compareImages, exportImages;
import 'workbench_actions.dart';
import '../studio_theme.dart' show StudioStyle, StudioListRow;
import '../studio_api.dart';
import '../studio_thumbnail.dart';
export '../studio_thumbnail.dart' show CloudResultThumbnail;
import 'draft.dart';
import 'design_handoff.dart';
import 'operations.dart';
import 'result_exports.dart';
import 'result_destination.dart';

bool hasResultImage(Json item) =>
    item['kind'] == 'image' &&
    !galleryImageRemoved(item) &&
    item['output'] != null &&
    ['settled', 'acknowledged'].contains(item['status']);

Map<String, String> _comparisonSettings(Json job, Json item, WorkDraft work) {
  final spec = job['spec'];
  final params = spec is Map ? spec['parameters'] : null;
  final metadata = item['metadata'];
  final output = spec is Map ? spec['outputSettings'] : null;
  final modes = records(work.tool['modes']);
  final modeId = spec is Map ? spec['mode'] : null;
  final mode = modes.where((mode) => mode['id'] == modeId).firstOrNull;
  final settings = {
    '模式': mode?['label'],
    '视角': metadata is Map ? metadata['view'] : null,
    '姿势': params is Map ? params['poseLibraryLabel'] ?? params['pose'] : null,
    '背景': params is Map ? params['background'] : null,
    '配色': params is Map
        ? params['colorStrategy'] ?? params['paletteDirection']
        : null,
    '面料': params is Map ? params['materialSource'] : null,
    '修改要求': params is Map
        ? ['creativePrompt', 'inputText', 'instruction']
              .map((key) => params[key])
              .whereType<String>()
              .firstWhere((value) => value.trim().isNotEmpty, orElse: () => '')
        : null,
    '画质': output is Map ? output['resolution'] : null,
    '比例': output is Map ? output['aspectRatio'] : null,
  };
  return {
    for (final value in settings.entries)
      if (value.value case final String text when text.trim().isNotEmpty)
        value.key: text == 'auto' && value.key == '比例' ? '自适应' : text.trim(),
  };
}

class WorkbenchResults extends StatefulWidget {
  final StudioApi api;
  final WorkDraft work;
  final List<Json> jobs;
  final bool busy;
  final ValueListenable<int> Function(Json)? progressOf;
  final VoidCallback onHistory, onDraftChanged;
  final void Function(Future<void> Function()) run;
  final Future<void> Function(Json, Json) open, continueWith, detail;
  final Future<void> Function(Json) cancel;
  final Future<void> Function(Json)? onTaskDetails;
  final ResultRecommendation? recommendation;
  final Future<void> Function(Json, Json, ResultDestination) useRecommended;
  final Future<void> Function(Json, String, List<Json>) repeat;
  final bool Function(Json) retryable;
  const WorkbenchResults({
    super.key,
    required this.api,
    required this.work,
    required this.jobs,
    required this.busy,
    this.progressOf,
    required this.run,
    required this.onHistory,
    required this.onDraftChanged,
    required this.open,
    required this.continueWith,
    required this.recommendation,
    required this.useRecommended,
    required this.detail,
    required this.cancel,
    this.onTaskDetails,
    required this.repeat,
    required this.retryable,
  });
  @override
  State<WorkbenchResults> createState() => WorkbenchResultsState();
}

class WorkbenchResultsState extends State<WorkbenchResults> {
  final requestedImage = GlobalKey();
  String? requestedImageId;

  Future<void> revealImage(String id) async {
    var offset = 0;
    for (final job in widget.jobs) {
      final items = records(job['items']);
      final position = items.indexWhere((item) => item['id'] == id);
      if (position >= 0) {
        setState(() {
          page = (offset + position) ~/ recordPageSize;
          requestedImageId = id;
        });
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        if (requestedImage.currentContext case final target?) {
          await Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 240),
          );
        }
        return;
      }
      offset += math.max(1, items.length);
    }
  }

  int page = 0;
  final pageTop = GlobalKey();
  late String? newestJob = widget.jobs.firstOrNull?['id'];

  void showPage(int value) {
    setState(() => page = value);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (pageTop.currentContext case final target?) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 200),
        );
      }
    });
  }

  final selected = <String, Json>{};
  bool choosing = false;
  @override
  void didUpdateWidget(WorkbenchResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (newestJob != widget.jobs.firstOrNull?['id']) {
      newestJob = widget.jobs.firstOrNull?['id'];
      page = 0;
    }
    final available = widget.jobs
        .expand((j) => records(j['items']))
        .where(hasResultImage)
        .map((i) => i['id'])
        .toSet();
    selected.removeWhere((id, _) => !available.contains(id));
    if (available.length < 2 && selected.isEmpty) choosing = false;
  }

  FrameSettings get frame => whiteFrameFor(widget.work);
  List<String> operations(Json job) =>
      additionalOperations[job['spec']?['toolId'] ?? widget.work.toolId] ??
      const [];
  Widget action(String label, Future<void> Function()? fn) => OutlinedButton(
    onPressed: fn == null || widget.busy ? null : () => widget.run(fn),
    child: Text(label),
  );

  Json row(Json i) => {
    'id': i['id'],
    'label': designResultTitle(widget.work.toolId, i),
    'bytes': i['output']?['bytes'],
    'mime': i['output']?['mime'],
    'observed': i['metadata']?['observed'],
  };
  Future<void> options(Json job, Json item) async {
    final tool = widget.work.toolId;
    final started = DateTime.tryParse(item['startedAt']?.toString() ?? '');
    final delivery = item['delivery'];
    final finished = delivery is Map
        ? DateTime.tryParse(
            (delivery['completedAt'] ?? delivery['acknowledgedAt'] ?? '')
                .toString(),
          )
        : null;
    final elapsed = started == null
        ? null
        : (finished ?? (item['status'] == 'executing' ? DateTime.now() : null))
              ?.difference(started);
    final plan = item['metadata']?['plan'];
    final next = widget.recommendation;
    final available = <String, String>{
      if (next != null) 'recommended': next.label,
      'detail': '查看大图与编辑',
      'continue': '更多用途',
      'compare': selected.containsKey(item['id']) ? '移出比较' : '加入并排比较',
      'original': '原款对照',
      'export': '下载原图',
      if (tool == 'white') 'frame': '按设置导出',
      if (tool == 'swatch' || tool == 'outfit')
        'card': tool == 'swatch' ? '导出方案卡 PNG' : '导出搭配展示卡 PNG',
      if (job['spec'] != null)
        for (final op in operations(
          job,
        ).where((op) => !['append', 'fill', 'retry'].contains(op)))
          op: labels[op]!,
    };
    final op = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                designResultTitle(tool, item),
                style: Theme.of(c).textTheme.titleMedium,
              ),
              if (elapsed != null && !elapsed.isNegative)
                Text(
                  '用时 ${elapsed.inMinutes} 分 ${elapsed.inSeconds.remainder(60)} 秒',
                ),
              if ((job['spec']?['toolId'] == 'photo' ||
                  job['spec']?['toolId'] == 'angle-display' &&
                      item['metadata']?['observed'] != null))
                Text(
                  item['metadata']?['referenceEvidence']?.toString() ??
                      (item['metadata']?['observed'] == true
                          ? '视角依据 · 实图参考'
                          : '视角依据 · AI 推测'),
                ),
              if (plan is Map && widget.work.toolId == 'swatch')
                Text(swatchRecipe(item, job, widget.work).join(' · ')),
              if (widget.work.toolId == 'outfit' &&
                  (item['metadata']?['brief'] ?? '') != '')
                OptionSection(
                  title: '查看搭配方案',
                  children: [
                    for (final line in outfitHandoffLines(
                      job,
                      item,
                      widget.work,
                    ).where((v) => !v.startsWith('搭配备注')))
                      StudioListRow(
                        child: ListTile(dense: true, title: Text(line)),
                      ),
                  ],
                ),
              if (widget.work.toolId == 'outfit')
                TextFormField(
                  initialValue:
                      widget.work.params['_outfitNote:${item['id']}'] ?? '',
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: '搭配备注',
                    counterText: '',
                  ),
                  onChanged: (v) {
                    widget.work.params['_outfitNote:${item['id']}'] = v;
                    widget.onDraftChanged();
                  },
                ),
              const SizedBox(height: 12),
              WorkbenchActions(
                minWidth: 132,
                children: [
                  for (final e in available.entries)
                    OutlinedButton(
                      onPressed: () => Navigator.pop(c, e.key),
                      child: Text(e.value),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (op == null || !mounted) return;
    if (op == 'recommended' && next != null)
      return widget.useRecommended(job, item, next.destination);
    if (op == 'compare') return toggle(job, item);
    if (op == 'continue') return widget.continueWith(job, item);
    if (op == 'detail') return widget.detail(job, item);
    if (op == 'original') return widget.open(job, item);
    if (operations(job).contains(op)) return widget.repeat(job, op, [item]);
    final bytes = await widget.api.bytes('/gallery/${item['id']}/content');
    if (!mounted) return;
    if (op == 'export')
      return saveResultBytes(
        designResultTitle(tool, item),
        bytes,
        item['output']['mime'],
      );
    if (op == 'frame') {
      final output = await renderWhiteExport(bytes, frame);
      return saveResultBytes(
        "${item['label']}-${frame.width}x${frame.height}",
        output,
        'image/${frame.format}',
      );
    }
    if (op == 'card') {
      final lines = tool == 'swatch'
          ? swatchRecipe(item, job, widget.work)
          : outfitHandoffLines(job, item, widget.work);
      final name = designResultTitle(tool, item);
      return saveResultBytes(
        '$name-方案卡',
        await renderDesignCard(
          name,
          bytes,
          lines,
          documentKind: tool == 'swatch' ? '织片工艺卡' : '搭配方案卡',
        ),
        'image/png',
      );
    }
  }

  void toggle(Json job, Json item) {
    if (!selected.containsKey(item['id']) && selected.length >= 4) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('最多可比较 4 张结果')));
      return;
    }
    setState(() {
      choosing = true;
      if (selected.remove(item['id']) == null) {
        selected[item['id']] = {
          ...row(item),
          'comparisonSettings': _comparisonSettings(job, item, widget.work),
        };
      }
    });
  }

  Widget thumbnail(Json item) {
    final image = CloudResultThumbnail(
      key: ValueKey(item['id']),
      api: widget.api,
      id: item['id'],
    );
    if (widget.work.toolId != 'white' || frame.brightness == 100) return image;
    return ColorFiltered(
      colorFilter: whiteBrightness(frame.brightness),
      child: image,
    );
  }

  Widget itemCard(Json job, Json item) {
    final ready = hasResultImage(item), analysis = item['kind'] == 'analysis';
    if (galleryImageRemoved(item)) {
      return StudioListRow(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          leading: const Icon(Icons.delete_outline),
          title: Text(designResultTitle(widget.work.toolId, item)),
          subtitle: Text(
            item['galleryState'] == 'purged' ? '图片已永久删除' : '图片已移至回收站',
          ),
        ),
      );
    }
    final generation = item['generation'] as Map? ?? {};
    final progress = generation['progress'];
    final status =
        taskStates[item['status']] ?? item['status']?.toString() ?? '等待生成';
    final state = item['safeError'] ?? job['safeError']?['message'];
    final retry =
        job['spec'] != null &&
        taskAllows(job, 'retry', fallback: operations(job).contains('retry')) &&
        taskAllows(item, 'retry', fallback: widget.retryable(item));
    final failedImage =
        item['kind'] == 'image' &&
        !ready &&
        (['failed', 'released', 'cancelled'].contains(item['status']) ||
            job['status'] == 'failed');
    final cancelled =
        item['status'] == 'cancelled' || job['status'] == 'cancelled';
    if (analysis &&
        (item['output'] != null || item['metadata']?['analysis'] != null)) {
      return WorkbenchActions(
        children: [action('查看${item['label']}', () => widget.open(job, item))],
      );
    }
    return Material(
      color: selected.containsKey(item['id'])
          ? StudioStyle.lilacSoft
          : StudioStyle.canvas,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(StudioStyle.panelRadius),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!analysis)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(StudioStyle.controlRadius),
                child: ColoredBox(
                  color: StudioStyle.surface,
                  child: AspectRatio(
                    aspectRatio: StudioStyle.thumbnailAspect,
                    child: ready
                        ? InkWell(
                            onLongPress: () => toggle(job, item),
                            onTap: choosing
                                ? () => toggle(job, item)
                                : () => widget.run(
                                    () => widget.detail(job, item),
                                  ),
                            key: requestedImageId == item['id']
                                ? requestedImage
                                : null,
                            child: thumbnail(item),
                          )
                        : failedImage
                        ? Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.broken_image_outlined,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    cancelled ? '已取消' : '生成失败',
                                    textAlign: TextAlign.center,
                                  ),
                                  if (retry) ...[
                                    const SizedBox(height: 8),
                                    action(
                                      '重试此项',
                                      () => widget.repeat(job, 'retry', [item]),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          )
                        : Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  retry ? Icons.refresh : Icons.image_outlined,
                                ),
                                Text(
                                  status,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                if (progress is num) ...[
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 4,
                                    ),
                                    child: LinearProgressIndicator(
                                      value: progress.clamp(0, 100) / 100,
                                      minHeight: 4,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  Text(
                                    '$progress%',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ],
                            ),
                          ),
                  ),
                ),
              ),
            ),
          Stack(
            alignment: Alignment.centerRight,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 48, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: Text(
                    designResultTitle(widget.work.toolId, item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ),
              if (ready)
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 2,
                  width: 44,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: '更多图片操作',
                    icon: const Icon(Icons.more_horiz),
                    onPressed: widget.busy
                        ? null
                        : () => widget.run(() => options(job, item)),
                  ),
                ),
            ],
          ),
          if (item['metadata']?['imageSpec'] case final Map spec when ready)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: ImageSpecCaption(spec),
            ),
          if ((!ready &&
                  !failedImage &&
                  (analysis || retry || state != null)) ||
              (ready && choosing))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                spacing: StudioStyle.itemGap,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!ready && analysis)
                    Text(status, style: Theme.of(context).textTheme.bodySmall),
                  if (state != null)
                    Text(
                      state is Map
                          ? (state['message'] ?? state['code'] ?? '任务未完成')
                                .toString()
                          : state.toString(),
                    ),
                  if (ready && choosing)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('加入并排比较'),
                      value: selected.containsKey(item['id']),
                      onChanged: (_) => toggle(job, item),
                    ),
                  if (!ready && retry)
                    WorkbenchActions(
                      children: [
                        action(
                          '重试此项',
                          () => widget.repeat(job, 'retry', [item]),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  double resultWidth(BuildContext context, double width) {
    const gap = 12.0;
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(14) / 14,
    );
    final columns = width >= 3 * 245 * scale + 2 * gap
        ? 3
        : width >= 2 * 160 * scale + gap
        ? 2
        : 1;
    return (width - gap * (columns - 1)) / columns;
  }

  Widget batch(Json j, List<Json> visible) {
    final items = records(j['items']),
        images = items.where(hasResultImage).map(row).toList();
    final missing = items
        .where((i) => taskAllows(i, 'retry', fallback: widget.retryable(i)))
        .toList();
    final removed = items.where(galleryImageRemoved).length;
    final terminal = terminalTaskStates.contains(j['status']);
    final promptResult = widget.work.toolId == 'reverse-prompt';
    final statusRow = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      child: Row(
        children: [
          Expanded(
            child: Text(
              [
                taskStates[j['status']] ?? j['status'],
                if (queueWaitLabel(j) case final wait?) wait,
                if (!promptResult && images.isNotEmpty) '${images.length} 张结果',
                if (!promptResult && removed > 0) '$removed 张已移除',
              ].join(' · '),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          if (!terminal && widget.onTaskDetails != null)
            IconButton(
              tooltip: '任务详情',
              icon: const Icon(Icons.info_outline),
              onPressed: () => widget.onTaskDetails!(j),
            ),
          TaskCancelButton(
            j,
            onPressed: widget.busy
                ? null
                : () => widget.run(() => widget.cancel(j)),
          ),
        ],
      ),
    );
    if (promptResult) {
      final error =
          j['safeError']?['message'] ??
          visible.map((item) => item['safeError']).nonNulls.firstOrNull;
      return StudioListRow(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: StudioStyle.itemGap,
            children: [
              statusRow,
              for (final item in visible)
                if (item['metadata']?['analysis'] != null ||
                    item['output'] != null ||
                    ['acknowledged', 'settled'].contains(item['status']))
                  InlinePromptResult(
                    key: ValueKey(item['id']),
                    api: widget.api,
                    jobId: j['id'],
                    itemId: item['id'],
                    analysis: item['metadata']?['analysis'],
                  ),
              if (error != null)
                Text(
                  error is Map
                      ? (error['message'] ?? error['code'] ?? '任务未完成')
                            .toString()
                      : error.toString(),
                ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioListRow(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: statusRow,
          ),
        ),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(j['safeError']?['message'] ?? '正在读取任务明细'),
          ),
        LayoutBuilder(
          builder: (c, b) {
            final width = items.length == 1
                ? b.maxWidth
                : resultWidth(c, b.maxWidth);
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final i in visible)
                  SizedBox(
                    key: ValueKey(i['id']),
                    width: width,
                    child: itemCard(j, i),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 8),
        WorkbenchActions(
          minWidth: 125,
          children: [
            if (j['spec'] != null &&
                !comparisonExhausted(j, widget.jobs) &&
                taskAllows(
                  j,
                  'append',
                  fallback: terminal && operations(j).contains('append'),
                ))
              action(
                '追加一批',
                j['actions'] is! List &&
                        widget.work.toolId == 'swatch' &&
                        missing.isNotEmpty
                    ? null
                    : () => widget.repeat(j, 'append', []),
              ),
            if (j['spec'] != null &&
                taskAllows(
                  j,
                  'fill',
                  fallback: terminal && operations(j).contains('fill'),
                ) &&
                missing.isNotEmpty)
              action(
                '补齐 ${missing.length} 项',
                () => widget.repeat(j, 'fill', missing),
              ),
            if (images.isNotEmpty &&
                ['look', 'photo'].contains(widget.work.toolId))
              action(
                widget.work.toolId == 'photo' ? '按视角导出 ZIP' : '下载整组',
                () => exportImages(
                  widget.api,
                  images,
                  name:
                      '${widget.work.toolId == 'photo' ? '实拍视角' : '模特LOOK'}-${j['id'].toString().split('-').first}',
                  photoEvidence: widget.work.toolId == 'photo',
                ),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final white = widget.work.toolId == 'white';
    final total = widget.jobs.fold<int>(
      0,
      (count, j) =>
          count + math.max<int>(1, (j['items'] as List?)?.length ?? 0),
    );
    final index = math.min<int>(
      page,
      math.max<int>(0, (total - 1) ~/ recordPageSize),
    );
    var offset = 0;
    final batches = <({String id, bool singleImage, Widget child})>[];
    for (final j in widget.jobs) {
      final items = records(j['items']);
      final end = offset + math.max<int>(1, items.length);
      if (end > index * recordPageSize &&
          offset < (index + 1) * recordPageSize) {
        final from = math.max<int>(0, index * recordPageSize - offset);
        final to = math.min<int>(
          items.length,
          (index + 1) * recordPageSize - offset,
        );
        final progress = widget.progressOf?.call(j);
        batches.add((
          id: j['id'] as String,
          singleImage:
              items.length == 1 &&
              items.single['kind'] == 'image' &&
              !widget.work.analysisOutput,
          child: progress == null
              ? batch(j, items.sublist(from, to))
              : ValueListenableBuilder<int>(
                  valueListenable: progress,
                  builder: (_, _, _) => batch(
                    j,
                    records(j['items']).skip(from).take(to - from).toList(),
                  ),
                ),
        ));
      }
      offset = end;
    }
    return Column(
      key: pageTop,
      spacing: StudioStyle.itemGap,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.work.toolId == 'production'
                    ? '识别记录'
                    : widget.work.analysisOutput
                    ? widget.work.tool['outputLabel'] as String
                    : '生成结果',
                style: StudioStyle.sectionTitle(context),
              ),
            ),
            TextButton(onPressed: widget.onHistory, child: const Text('生成记录')),
          ],
        ),
        if (white)
          WorkbenchActions(
            children: [
              action('成品图导出设置', () async {
                final v = await frameSettings(context, frame);
                if (!mounted || v == null) return;
                setState(() {
                  widget.work.params['_whiteExport'] = {
                    'width': v.width,
                    'height': v.height,
                    'padding': v.padding,
                    'format': v.format,
                  };
                  widget.work.params['brightness'] = v.brightness;
                });
                widget.onDraftChanged();
              }),
            ],
          ),
        if (widget.jobs.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: StudioStyle.paper,
              borderRadius: BorderRadius.circular(StudioStyle.controlRadius),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.collections_outlined,
                  size: 22,
                  color: StudioStyle.muted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.work.toolId == 'production'
                        ? '识别完成后，可以在这里核对款式与工艺。'
                        : widget.work.analysisOutput
                        ? '完成后可在这里查看并复制${widget.work.tool['outputLabel']}。'
                        : '提交生成后，可以在这里查看每一张结果。',
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: StudioStyle.muted),
                  ),
                ),
              ],
            ),
          )
        else ...[
          if (choosing)
            WorkbenchActions(
              children: [
                action(
                  '并排比较（${selected.length}/4）',
                  selected.length < 2
                      ? null
                      : () => compareImages(
                          context,
                          widget.api,
                          selected.values.toList(),
                        ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    selected.clear();
                    choosing = false;
                  }),
                  child: const Text('退出比较'),
                ),
              ],
            )
          else if (widget.jobs
                  .expand((job) => records(job['items']))
                  .where(hasResultImage)
                  .take(2)
                  .length ==
              2)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => choosing = true),
                icon: const Icon(Icons.compare_outlined),
                label: const Text('选择图片比较'),
              ),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = resultWidth(context, constraints.maxWidth);
              return Wrap(
                spacing: 12,
                runSpacing: StudioStyle.itemGap,
                children: [
                  for (final batch in batches)
                    SizedBox(
                      key: ValueKey(batch.id),
                      width: batch.singleImage ? width : constraints.maxWidth,
                      child: batch.child,
                    ),
                ],
              );
            },
          ),
          RecordPager(
            page: index,
            hasNext: (index + 1) * recordPageSize < total,
            onPrevious: () => showPage(index - 1),
            onNext: () => showPage(index + 1),
          ),
        ],
      ],
    );
  }
}
