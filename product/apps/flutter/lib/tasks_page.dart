import 'image_spec_caption.dart';
import 'task_cancel_button.dart';
import 'task_policy.dart';
export 'task_policy.dart' show taskStates, activeStates;
import 'customer_support.dart' show contactAbout;
import 'studio_select.dart';
import 'creation_tool_names.dart';
import 'workbench/studio_analysis_result.dart';
import 'generation_billing.dart';
import 'record_pager.dart';
import 'studio_theme.dart';
import 'management_widgets.dart';
import 'dialog_buttons.dart';
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'account_controls.dart' show hundredths, RecordDetails, announce;
import 'gallery.dart' show GalleryDetail;
import 'module_buttons.dart';
import 'studio_api.dart';
import 'workbench/draft.dart' show WorkCatalog;

typedef TaskWorkspaceAction =
    Future<bool> Function(String id, {String? restoreJobId, bool resume});
const groups = {
  'all': '全部',
  'running': '进行中',
  'review': '待核对',
  'completed': '已完成',
  'failed': '失败',
  'cancelled': '已取消',
};
typedef _Row = Map<String, dynamic>;

class TasksPage extends StatefulWidget {
  const TasksPage({
    super.key,
    required this.api,
    required this.openWorkspace,
    required this.onContinue,
  });
  final StudioApi api;
  final TaskWorkspaceAction openWorkspace;
  final ValueChanged<PickedFileData> onContinue;
  @override
  State<TasksPage> createState() => _TasksState();
}

class _TasksState extends State<TasksPage> {
  String group = 'all', work = '', error = '', draftError = '';
  final pages = RecordCursor();
  final scroll = ScrollController();
  bool loading = false, loadingDrafts = false;
  int epoch = 0, retryPage = 0;
  List<_Row> items = [];
  Map<String, _Row> drafts = {};
  Timer? timer;
  @override
  void initState() {
    super.initState();
    load();
    loadDrafts();
    timer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (!loading &&
          error.isEmpty &&
          ModalRoute.of(context)?.isCurrent == true)
        load(page: pages.page);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    scroll.dispose();
    super.dispose();
  }

  Future<void> loadDrafts() async {
    if (loadingDrafts) return;
    setState(() => loadingDrafts = true);
    try {
      final r = await widget.api.get('/workspace');
      if (mounted)
        setState(() {
          drafts = {
            for (final p in r['draft']?['pages'] ?? [])
              p['id']: Map<String, dynamic>.from(p),
          };
          draftError = '';
        });
    } catch (e) {
      if (mounted) setState(() => draftError = e.toString());
    } finally {
      if (mounted) setState(() => loadingDrafts = false);
    }
  }

  Future<void> load({int page = 0, bool reset = false}) async {
    final request = ++epoch;
    final previousPage = pages.page;
    if (reset) pages.reset();
    setState(() {
      loading = true;
      error = '';
      retryPage = page;
      if (reset) items = [];
    });
    try {
      var index = page;
      while (true) {
        final after = pages.start(index);
        final query = Uri(
          queryParameters: {
            'limit': '$recordPageSize',
            'group': group,
            if (work.isNotEmpty) 'work': work,
            if (after != null) 'cursor': after,
          },
        ).query;
        final data = await widget.api.get('/task-center?$query');
        if (!mounted || request != epoch) return;
        final batch = List<_Row>.from(data['items']);
        // Rows may leave this filter while a job is running.
        if (batch.isEmpty && index > 0) {
          index--;
          continue;
        }
        setState(() {
          pages.accept(index, data['nextCursor'] as String?);
          items = batch;
          retryPage = index;
        });
        if (index != previousPage && scroll.hasClients) scroll.jumpTo(0);
        break;
      }
    } catch (e) {
      if (mounted && request == epoch) setState(() => error = e.toString());
    } finally {
      if (mounted && request == epoch) setState(() => loading = false);
    }
  }

  Future<void> open(_Row item) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TaskDetailPage(
          api: widget.api,
          item: item,
          draft: drafts[item['workInstanceId']],
          onContinue: widget.onContinue,
          openWorkspace: widget.openWorkspace,
        ),
      ),
    );
    if (mounted && changed == true) {
      await load(page: pages.page);
      await loadDrafts();
    }
  }

  void selectGroup(String? value) {
    if (value == null || value == group) return;
    group = value;
    load(reset: true);
  }

  @override
  Widget build(BuildContext context) => ListView(
    controller: scroll,
    padding: StudioStyle.pageInsets(context),
    children: [
      StudioPageHeading(
        '任务中心',
        trailing: IconButton(
          tooltip: '刷新任务',
          onPressed: loading
              ? null
              : () {
                  load(page: pages.page);
                  loadDrafts();
                },
          icon: const Icon(Icons.refresh),
        ),
      ),
      const SizedBox(height: 16),
      StudioPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (MediaQuery.sizeOf(context).width < 600)
              StudioSelect<String>.field(
                initialValue: group,
                decoration: const InputDecoration(labelText: '任务状态'),
                isExpanded: true,
                items: [
                  for (final g in groups.entries)
                    DropdownMenuItem(value: g.key, child: Text(g.value)),
                ],
                onChanged: selectGroup,
              )
            else
              ModuleButtons(
                maxColumns: 6,
                minWidth: 82,
                children: [
                  for (final g in groups.entries)
                    ChoiceChip(
                      label: Text(g.value),
                      selected: g.key == group,
                      onSelected: (_) => selectGroup(g.key),
                    ),
                ],
              ),
            if (draftError.isNotEmpty)
              ListTile(
                title: const Text('工作页筛选加载失败'),
                subtitle: Text(draftError),
                trailing: TextButton(
                  onPressed: loadingDrafts ? null : loadDrafts,
                  child: const Text('重试'),
                ),
              ),
            if (drafts.isNotEmpty || work.isNotEmpty)
              const SizedBox(height: 12),
            if (drafts.isNotEmpty || work.isNotEmpty)
              StudioSelect<String>.field(
                initialValue: work,
                decoration: const InputDecoration(labelText: '工作页'),
                isExpanded: true,
                items: [
                  const DropdownMenuItem(value: '', child: Text('全部工作页')),
                  if (work.isNotEmpty && !drafts.containsKey(work))
                    DropdownMenuItem(value: work, child: const Text('已关闭的工作页')),
                  for (final d in drafts.values)
                    DropdownMenuItem(
                      value: d['id'] as String,
                      child: Text(d['title'] ?? '工作页'),
                    ),
                ],
                onChanged: (v) {
                  if (v != null && v != work) {
                    work = v;
                    load(reset: true);
                  }
                },
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      if (loading && items.isEmpty) const LinearProgressIndicator(),
      if (error.isNotEmpty)
        ListTile(
          title: Text(error),
          trailing: TextButton(
            onPressed: loading ? null : () => load(page: retryPage),
            child: const Text('重试'),
          ),
        ),
      if (items.isEmpty && !loading && error.isEmpty)
        ManagementEmpty(
          group == 'all' && work.isEmpty ? '还没有生成任务' : '没有符合条件的任务',
          icon: Icons.assignment_outlined,
        ),
      for (final row in items)
        StudioListRow(
          child: ListTile(
            title: Text(
              _taskTitle(row, drafts[row['workInstanceId']]?['title']),
            ),
            subtitle: Text(
              [
                taskStates[row['status']] ?? row['status'],
                queueWaitLabel(row) ??
                    '${(row['items'] as List? ?? []).length} 项',
                _date(row['createdAt']),
              ].join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(row),
          ),
        ),
      pages.controls(loading, (index) => load(page: index)),
    ],
  );
}

String taskToolName(Map<String, dynamic> job) =>
    creationToolName(job) ?? '创作任务';
String _taskTitle(Map<String, dynamic> job, String? workTitle) =>
    previewOperationName(job) ??
    ((workTitle ?? '').trim().isEmpty ? taskToolName(job) : workTitle!.trim());
String shortTaskDate(dynamic value) {
  final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (date == null) return '';
  final stamp = date.toString().substring(0, 16);
  final today = DateTime.now();
  if (date.year != today.year) return stamp;
  return date.month == today.month && date.day == today.day
      ? '今天 ${stamp.substring(11)}'
      : stamp.substring(5);
}

String _date(dynamic value) =>
    DateTime.tryParse(
      value?.toString() ?? '',
    )?.toLocal().toString().split('.').first ??
    '—';

class TaskDetailPage extends StatefulWidget {
  const TaskDetailPage({
    required this.api,
    required this.item,
    super.key,
    this.draft,
    this.catalog,
    this.resolveDraft = false,
    required this.openWorkspace,
    required this.onContinue,
  });
  final StudioApi api;
  final _Row item;
  final _Row? draft;
  final Future<WorkCatalog>? catalog;
  final bool resolveDraft;
  final TaskWorkspaceAction openWorkspace;
  final ValueChanged<PickedFileData> onContinue;
  @override
  State<TaskDetailPage> createState() => _TaskDetailState();
}

class _TaskDetailState extends State<TaskDetailPage> {
  late _Row job = widget.item;
  late _Row? draft = widget.draft;
  bool busy = false, refreshing = false;
  int outputPage = 0, billingPage = 0;
  final scroll = ScrollController(), billingAnchor = GlobalKey();
  final previews = <String, Future<Uint8List>>{};
  String? problem;
  Timer? timer;
  late Future<WorkCatalog>? parameterCatalog = widget.catalog;
  late Future<_Row> snapshot = params();
  @override
  void initState() {
    super.initState();
    if (widget.resolveDraft) loadDraft();
    timer = Timer.periodic(imageProgressInterval, (_) {
      if (!busy &&
          ModalRoute.of(context)?.isCurrent == true &&
          (activeStates.contains(job['status']) ||
              job['status'] == 'reconciliation_required'))
        refresh();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    scroll.dispose();
    super.dispose();
  }

  Future<void> loadDraft() async {
    try {
      final workspace = await widget.api.get('/workspace');
      final pages = workspace['draft']?['pages'] as List? ?? [];
      final match = pages
          .whereType<_Row>()
          .where((p) => p['id'] == job['workInstanceId'])
          .firstOrNull;
      if (mounted && match != null) setState(() => draft = match);
    } on Exception {
      // Task details and delivered results remain available if the workspace is offline.
    }
  }

  Future<void> refresh() async {
    if (refreshing) return;
    setState(() => refreshing = true);
    try {
      final r = await widget.api.get('/jobs/${job['id']}');
      if (mounted)
        setState(() {
          job = r;
          final total = (job['items'] as List).length;
          final lastPage = total == 0 ? 0 : (total - 1) ~/ recordPageSize;
          outputPage = outputPage.clamp(0, lastPage);
          billingPage = billingPage.clamp(0, lastPage);
          problem = null;
          final activeIds = (job['items'] as List)
              .whereType<_Row>()
              .where(
                (i) => _outputStage(i, job['status']) == _OutputStage.image,
              )
              .map((i) => i['id'])
              .toSet();
          previews.removeWhere((id, _) => !activeIds.contains(id));
        });
    } catch (e) {
      if (mounted) setState(() => problem = e.toString());
    } finally {
      if (mounted) setState(() => refreshing = false);
    }
  }

  Future<_Row> params() async {
    final r = await widget.api.get('/task-center/${job['id']}/parameters');
    final WorkCatalog catalog;
    try {
      catalog = await (parameterCatalog ??= WorkCatalog.load(widget.api));
    } catch (_) {
      parameterCatalog = null;
      rethrow;
    }
    final cfg =
        catalog.tools
            .where((tool) => tool['id'] == job['toolId'])
            .firstOrNull ??
        {};
    final names = {for (final f in cfg['fields'] ?? []) f['id']: f['label']};
    final modes = {
      if (job['toolId'] == 'single-design')
        for (final m in cfg['modes'] ?? []) m['id']: m['label'],
    };
    final display = <String, dynamic>{
      '模式': modes[r['mode']] ?? r['mode'],
      for (final e in (r['parameters'] as Map).entries)
        (names[e.key] ?? e.key).toString(): e.value,
      if ((r['regions'] as List).isNotEmpty) '框选要求': r['regions'],
      if ((r['inputs'] as List).isNotEmpty) '提交的图片': r['inputs'],
    };
    return display;
  }

  Future<void> backToWork({bool restore = false, bool resume = false}) async {
    try {
      final ok = await widget.openWorkspace(
        job['workInstanceId'],
        restoreJobId: restore || resume ? job['id'] : null,
        resume: resume,
      );
      if (!mounted) return;
      if (ok) {
        Navigator.pop(context, true);
      } else {
        announce(context, '找不到可恢复的原工作页或输入图片');
      }
    } catch (e) {
      if (mounted) setState(() => problem = e.toString());
    }
  }

  Future<void> cancel() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('取消未完成项目？'),
        content: const Text('已交付的结果可继续查看。'),
        actions: [
          DialogButtons(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('返回'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('确认取消'),
              ),
            ],
          ),
        ],
      ),
    );
    if (yes != true || !mounted || busy) return;
    setState(() => busy = true);
    try {
      await widget.api.post('/jobs/${job['id']}/cancel', null, {
        'Idempotency-Key': const Uuid().v4(),
      });
      await refresh();
    } catch (e) {
      if (mounted) setState(() => problem = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> result(_Row i) async {
    try {
      if (i['kind'] == 'analysis') {
        final data = i['metadata']?['analysis'];
        if (data != null &&
            ['palette-extract', 'reverse-prompt'].contains(job['toolId'])) {
          await showStudioAnalysisResult(context, widget.api, i['label'], data);
          return;
        }
        if (data is Map) {
          await showDialog(
            context: context,
            builder: (c) => AlertDialog(
              title: Text(i['label']),
              content: SingleChildScrollView(
                child: RecordDetails(Map<String, dynamic>.from(data)),
              ),
              actions: [
                DialogButtons(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
              ],
            ),
          );
        }
        return;
      }
      final row = await widget.api.get('/gallery/${i['id']}/summary');
      if (!mounted) return;
      final edited = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => GalleryDetail(
            api: widget.api,
            row: row,
            onContinue: (v) {
              Navigator.pop(context, true);
              widget.onContinue(v);
            },
          ),
        ),
      );
      if (mounted && edited == true) await refresh();
    } catch (e) {
      if (mounted) setState(() => problem = e.toString());
    }
  }

  Widget resultPreview(_Row item, _OutputStage stage) {
    final id = item['id'] as String;
    if (stage == _OutputStage.image) {
      final path = '/gallery/$id/preview';
      Widget retry() => Center(
        child: TextButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('重试预览'),
          onPressed: () => setState(() {
            previews.remove(id);
          }),
        ),
      );
      return FutureBuilder<Uint8List>(
        future: previews.putIfAbsent(id, () => widget.api.bytes(path)),
        builder: (_, snap) {
          if (snap.hasError) return retry();
          if (!snap.hasData) return const Center(child: Text('正在载入预览'));
          return Semantics(
            button: true,
            label: '放大${item['label'] ?? '生成结果'}',
            child: InkWell(
              onTap: () => result(item),
              child: SizedBox.expand(
                child: Image.memory(
                  snap.data!,
                  fit: StudioStyle.thumbnailFit,
                  errorBuilder: (_, __, ___) => retry(),
                ),
              ),
            ),
          );
        },
      );
    }
    final generation = item['generation'];
    final progress = generation is Map ? generation['progress'] : null;
    final showProgress =
        progress is num &&
        progress.isFinite &&
        progress >= 0 &&
        progress <= 100 &&
        (stage == _OutputStage.processing || stage == _OutputStage.delivering);
    final asyncStage = generation is Map ? generation['stage'] : null;
    final detail = switch (asyncStage) {
      'retrying' => '正在重试获取进度',
      'submitting' => '正在提交生成请求',
      _ => null,
    };
    final color = stage == _OutputStage.failed
        ? Theme.of(context).colorScheme.error
        : StudioStyle.muted;
    final caption =
        stage == _OutputStage.processing && item['kind'] == 'analysis'
        ? '分析中'
        : stage.label;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(stage.icon, color: color, size: 30),
            const SizedBox(height: 8),
            Text(
              showProgress ? '$caption · ${progress.round()}%' : caption,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(color: color),
            ),
            if (showProgress)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  width: 100,
                  child: LinearProgressIndicator(value: progress / 100),
                ),
              ),
            if (detail != null && stage == _OutputStage.processing)
              Text(
                detail,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: StudioStyle.muted),
              ),
          ],
        ),
      ),
    );
  }

  Widget outputCard(_Row item) {
    final stage = _outputStage(item, job['status']);
    if (job['toolId'] == 'reverse-prompt' && stage == _OutputStage.analysis) {
      return StudioListRow(
        key: ValueKey('task-result-${item['id']}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: InlinePromptResult(
            api: widget.api,
            jobId: job['id'],
            itemId: item['id'],
            analysis: item['metadata']?['analysis'],
          ),
        ),
      );
    }
    final action = switch (stage) {
      _OutputStage.image => '查看结果',
      _OutputStage.analysis when item['metadata']?['analysis'] is Map => '查看分析',
      _OutputStage.trashed => '查看回收站图片',
      _ => null,
    };
    final error = _itemErrorMessage(item);
    final preview = ColoredBox(
      color: stage == _OutputStage.processing
          ? StudioStyle.lilacSoft
          : StudioStyle.paper,
      child: resultPreview(item, stage),
    );
    final isImage = item['kind'] == 'image';
    final portrait = AspectRatio(
      aspectRatio: StudioStyle.thumbnailAspect,
      child: preview,
    );
    final caption = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            item['label'] ?? '输出项目',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (item['metadata']?['imageSpec'] case final Map spec)
            ImageSpecCaption(spec),
          if (error != null)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(error)),
          if (action != null)
            TextButton.icon(
              onPressed: () => result(item),
              icon: Icon(
                stage == _OutputStage.analysis
                    ? Icons.description_outlined
                    : Icons.open_in_full,
                size: 16,
              ),
              label: Text(action),
            ),
        ],
      ),
    );
    return StudioListRow(
      key: ValueKey('task-result-${item['id']}'),
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth / MediaQuery.textScalerOf(context).scale(1) >= 600) {
            return Row(
              children: [
                SizedBox(
                  width: 160,
                  child: isImage
                      ? portrait
                      : SizedBox(height: 148, child: preview),
                ),
                Expanded(child: caption),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              isImage ? portrait : SizedBox(height: 160, child: preview),
              caption,
            ],
          );
        },
      ),
    );
  }

  void showOutputPage(int page) {
    setState(() => outputPage = page);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void showBillingPage(int page) {
    setState(() => billingPage = page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final section = billingAnchor.currentContext;
      if (mounted && section != null)
        Scrollable.ensureVisible(section, alignment: .05);
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = (job['items'] as List).cast<_Row>();
    BigInt total(String key) => items.fold(
      BigInt.zero,
      (s, i) => s + (BigInt.tryParse('${i[key]}') ?? BigInt.zero),
    );
    final quoted = total('quotedUnits'),
        settled = total('settledUnits'),
        released = total('releasedUnits');
    final recover = (draft?['jobs'] as List? ?? []).any(
      (r) => r['id'] == job['id'] && r['spec'] != null,
    );
    final pending = draft?['pending'];
    final workTitle = draft?['title']?.toString().trim() ?? '';
    final status = job['status']?.toString() ?? '';
    final jobState = taskStates[status] ?? (status.isEmpty ? '状态待更新' : status);
    final stageIcon = switch (status) {
      'succeeded' => Icons.check_circle_outline,
      'partial' => Icons.pie_chart_outline,
      'failed' || 'reconciliation_required' => Icons.error_outline,
      'cancelled' => Icons.block,
      'running' || 'delivering' => Icons.timelapse,
      _ => Icons.schedule,
    };
    final completed = items
        .where((item) => ['settled', 'acknowledged'].contains(item['status']))
        .length;
    final queue = job['queue'], jobError = _errorMessage(job['safeError']);
    return Scaffold(
      appBar: AppBar(
        title: const Text('任务详情'),
        actions: [
          TextButton(
            onPressed: () =>
                contactAbout(context, widget.api, 'job', job['id']),
            child: const Text('联系客服'),
          ),
        ],
      ),
      body: ListView(
        controller: scroll,
        padding: StudioStyle.pageInsets(context),
        children: [
          StudioPageHeading(
            _taskTitle(job, workTitle),
            subtitle: [
              if (workTitle.isNotEmpty)
                previewOperationName(job) == null
                    ? taskToolName(job)
                    : '来源工作页 · $workTitle',
              _date(job['createdAt']),
            ].join(' · '),
          ),
          const SizedBox(height: 16),
          StudioListRow(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        stageIcon,
                        color: job['status'] == 'failed'
                            ? Theme.of(context).colorScheme.error
                            : StudioStyle.ink,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          jobState,
                          style: StudioStyle.sectionTitle(context),
                        ),
                      ),
                      IconButton(
                        tooltip: '刷新状态',
                        icon: const Icon(Icons.refresh),
                        onPressed: busy || refreshing ? null : refresh,
                      ),
                      TaskCancelButton(job, onPressed: busy ? null : cancel),
                    ],
                  ),
                  if (queueWaitLabel(job) case final wait?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(wait),
                    ),
                  if (job['status'] == 'queued' &&
                      queue is Map && queue['ahead'] is num && queue['ahead'] > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('前方约有 ${queue['ahead']} 个任务'),
                    ),
                  if (jobError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(jobError),
                    ),
                  if (job['cancelRequested'] == true &&
                      activeStates.contains(job['status']))
                    const Text('已提交取消请求'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text('生成结果', style: StudioStyle.sectionTitle(context)),
              ),
              if (items.isNotEmpty)
                Text(
                  '已完成 $completed / ${items.length} 项',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: StudioStyle.muted),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final item
              in items.skip(outputPage * recordPageSize).take(recordPageSize))
            outputCard(item),
          if (items.length > recordPageSize)
            RecordPager(
              key: const ValueKey('task-outputs-pager'),
              page: outputPage,
              hasNext: (outputPage + 1) * recordPageSize < items.length,
              onPrevious: () => showOutputPage(outputPage - 1),
              onNext: () => showOutputPage(outputPage + 1),
            ),
          if (items.isEmpty)
            const StudioListRow(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('暂无输出项目')),
              ),
            ),
          if (problem != null)
            StudioListRow(
              child: ListTile(
                title: Text(problem!),
                trailing: TextButton(
                  onPressed: refreshing ? null : refresh,
                  child: const Text('重试'),
                ),
              ),
            ),
          ModuleButtons(
            children: [
              if (draft != null)
                OutlinedButton(
                  onPressed: busy ? null : () => backToWork(),
                  child: const Text('回到工作页'),
                ),
              if (recover && !activeStates.contains(job['status']))
                OutlinedButton(
                  onPressed: busy ? null : () => backToWork(restore: true),
                  child: const Text('恢复设置到新页'),
                ),
              if (pending is Map &&
                  pending['jobId'] == job['id'] &&
                  taskAllows(
                    job,
                    'resume',
                    fallback: [
                      'awaiting_upload',
                      'ready',
                    ].contains(job['status']),
                  ))
                FilledButton(
                  onPressed: busy ? null : () => backToWork(resume: true),
                  child: const Text('继续提交'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          StudioListRow(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('任务信息', style: StudioStyle.sectionTitle(context)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          '任务号　${job['id']}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: '复制任务号',
                        icon: const Icon(Icons.copy, size: 18),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: job['id']),
                          );
                          if (context.mounted) announce(context, '已复制任务号');
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '报价 ${hundredths(quoted)} · 已结算 ${hundredths(settled)} · 已释放 ${hundredths(released)} · 仍预占 ${hundredths(quoted - settled - released)} 积分',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (job['billing'] case final Map billing) ...[
                    if (billing['priceVersionId'] != null)
                      SelectableText('定价版本　${billing['priceVersionId']}'),
                    if (billing['deliveryPolicyVersion'] != null)
                      SelectableText(
                        '交付规则版本　${billing['deliveryPolicyVersion']}',
                      ),
                    if (billing['maximumUnits'] != null)
                      Text('报价上限　${hundredths(billing['maximumUnits'])} 积分'),
                  ],
                  if (queue is Map) ...[
                    const SizedBox(height: StudioStyle.itemGap),
                    RecordDetails(Map<String, dynamic>.from(queue)),
                  ],
                ],
              ),
            ),
          ),
          if (items.isNotEmpty)
            StudioListRow(
              key: billingAnchor,
              child: ExpansionTile(
                title: Text('积分明细', style: StudioStyle.sectionTitle(context)),
                shape: const Border(),
                collapsedShape: const Border(),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                children: [
                  for (final item
                      in items
                          .skip(billingPage * recordPageSize)
                          .take(recordPageSize))
                    StudioListRow(
                      child: ListTile(
                        title: Text(item['label'] ?? '输出项目'),
                        subtitle: Text(itemBillingDescription(item)),
                      ),
                    ),
                  if (items.length > recordPageSize)
                    RecordPager(
                      key: const ValueKey('task-billing-pager'),
                      page: billingPage,
                      hasNext:
                          (billingPage + 1) * recordPageSize < items.length,
                      onPrevious: () => showBillingPage(billingPage - 1),
                      onNext: () => showBillingPage(billingPage + 1),
                    ),
                ],
              ),
            ),
          StudioListRow(
            child: ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              title: Text('提交时的参数', style: StudioStyle.sectionTitle(context)),
              children: [
                Builder(
                  builder: (_) => FutureBuilder<_Row>(
                    future: snapshot,
                    builder: (c, s) => s.hasData
                        ? RecordDetails(s.data!)
                        : s.hasError
                        ? TextButton(
                            onPressed: () => setState(() {
                              snapshot = params();
                            }),
                            child: Text('加载失败 · 重试'),
                          )
                        : const CircularProgressIndicator.adaptive(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _OutputStage {
  waiting('待生成', Icons.hourglass_empty),
  queued('排队中', Icons.schedule),
  processing('生成中', Icons.timelapse),
  delivering('正在交付', Icons.cloud_download_outlined),
  image('已生成', Icons.image_outlined),
  analysis('分析完成', Icons.description_outlined),
  failed('生成失败', Icons.error_outline),
  cancelled('已取消', Icons.block),
  review('待核对', Icons.fact_check_outlined),
  released('已释放预留', Icons.info_outline),
  trashed('图片已移至回收站', Icons.delete_outline),
  purged('图片已永久删除', Icons.hide_image_outlined);

  const _OutputStage(this.label, this.icon);
  final String label;
  final IconData icon;
}

String? _errorMessage(dynamic error) {
  final message = error is Map ? error['message'] ?? error['code'] : error;
  final text = message?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

String? _itemErrorMessage(_Row item) {
  final raw = _errorMessage(item['safeError']);
  if (raw == null) return null;
  final diagnostic = item['metadata']?['providerDiagnostic'];
  final upload = diagnostic?['phase'] == 'reference_upload';
  final unsent = diagnostic?['operationDispatch'] == 'not_sent';
  final http = diagnostic?['httpStatus'];
  final cause = switch (raw.split(':').first) {
    'PATTERN_REPEAT_DISCONTINUITY' => '纹样边缘有断花，本次未交付。可缩小单个纹样或改用完整散点花型',
    'PATTERN_SOURCE_COLOR_MISSING' => '未在原图中找到全部指定原色，请重新取色或选择自定义配色',
    'MASK_ASPECT_MISMATCH' => '蒙版与服装原图比例不同，请上传按同一原图绘制的蒙版',
    'TEXTILE_OUTPUT_TOO_LARGE' => '图片超过无损交付上限，请使用尺寸较小的原图',
    'PROVIDER_INPUT_REJECTED' => '生成服务未接受本次输入，请检查参考图和描述后再试',
    'PROVIDER_OUTPUT_EXPIRED' => '生成服务的取图链接已过期，本张图片未能保存',
    'PROVIDER_ASYNC_CANCELLED' => '本张图片的生成已取消',
    'PROVIDER_ASYNC_DEADLINE' => '本张图片超过了交付时限',
    'PROVIDER_ASYNC_FAILED' => '生成服务未能完成这张图片',
    'PROVIDER_EGRESS_DENIED' => '当前环境无法连接生成服务，请稍后重试',
    'PROVIDER_TIMEOUT' => upload ? '服务商接收参考图超时' : '连接生成服务超时',
    'PROVIDER_HTTP_ERROR' => upload ? '参考图传到生成服务时失败' : '生成服务请求失败',
    'PROVIDER_UNCERTAIN' when upload => '传输参考图时连接中断',
    _ when upload => '生成服务未能接收参考图',
    _ => null,
  };
  if (cause == null) return raw;
  final amount = BigInt.tryParse('${item['releasedUnits']}') ?? BigInt.zero;
  final released =
      item['status'] == 'released' &&
      amount > BigInt.zero &&
      '${item['quotedUnits']}' == amount.toString() &&
      '${item['settledUnits']}' == '0';
  return [
    '$cause${http is int ? '（HTTP $http）' : ''}。',
    if (unsent) '生成尚未开始。',
    if (released) '预留的 ${hundredths(amount)} 积分已退回可用余额。',
  ].join();
}

_OutputStage _outputStage(_Row item, String? jobState) {
  switch (item['galleryState']) {
    case 'trashed':
      return _OutputStage.trashed;
    case 'purged':
      return _OutputStage.purged;
  }
  switch (item['status']) {
    case 'settled':
    case 'acknowledged':
      return item['kind'] == 'image'
          ? _OutputStage.image
          : _OutputStage.analysis;
    case 'failed':
      return _OutputStage.failed;
    case 'cancelled':
      return _OutputStage.cancelled;
    case 'delivery_uncertain':
    case 'delivery_review':
      return _OutputStage.review;
    case 'released':
      if (jobState == 'cancelled') return _OutputStage.cancelled;
      return item['safeError'] != null ||
              jobState == 'failed' ||
              jobState == 'partial'
          ? _OutputStage.failed
          : _OutputStage.released;
    case 'available':
      return _OutputStage.delivering;
  }
  switch (item['generation']?['stage']) {
    case 'queued':
      return _OutputStage.queued;
    case 'downloading':
      return _OutputStage.delivering;
    case 'generating':
    case 'submitting':
    case 'retrying':
      return _OutputStage.processing;
  }
  if (item['status'] == 'running' || item['status'] == 'executing')
    return _OutputStage.processing;
  return switch (jobState) {
    'running' => _OutputStage.processing,
    'delivering' => _OutputStage.delivering,
    'cancelled' => _OutputStage.cancelled,
    'failed' => _OutputStage.failed,
    'reconciliation_required' => _OutputStage.review,
    _ => _OutputStage.waiting,
  };
}
