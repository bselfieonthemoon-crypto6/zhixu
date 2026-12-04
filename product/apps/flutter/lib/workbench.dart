import 'account_controls.dart' show collectFields, InputSpec, announce;
import 'workbench/recolor_picker.dart';
import 'workbench/eyedropper.dart';
import 'workbench/batch_fitting.dart';
import 'workbench/prompt_library.dart';
import 'workbench/studio_composition.dart';
import 'studio_select.dart';
import 'workbench/studio_analysis_result.dart';
import 'pose_library.dart';
import 'resource_management.dart';
import 'generation_billing.dart';
import 'tasks_page.dart' show TaskDetailPage;
import 'task_policy.dart';
import 'dialog_buttons.dart';
import 'dart:async';
import 'package:collection/collection.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'package:file_selector/file_selector.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'studio_api.dart';
import 'studio_theme.dart'
    show StudioStyle, StudioPanel, StudioListRow, StudioMenuItem;
import 'gallery_actions.dart'
    show galleryImageStateChanges, removeGalleryImages;
import 'workbench/creation_stage.dart';
import 'workbench/detail_reference_input.dart';
import 'workbench/managed_image_input.dart';
import 'workbench/region_requirements_input.dart';
import 'workbench/workbench_actions.dart';
import 'cloud_picker.dart';
import 'workbench/draft.dart';
import 'workbench/desktop_tool_columns.dart';
import 'workbench/tool_usage_example.dart';
import 'workbench/white_preset.dart';
import 'workbench/desktop_workspace_tabs.dart';
import 'workbench/tool_pages.dart';
import 'workbench/option_section.dart';
import 'workbench/tool_directory.dart';
import 'workbench/favorite_tools.dart';
import 'workbench/elements_controls.dart';
import 'workbench/recolor_controls.dart';
import 'workbench/sketch_transform.dart';
import 'model_library.dart';
import 'illustrated_choice_field.dart';
import 'workbench/sketch_paste.dart';
import 'workbench/sketch_garment.dart';
import 'workbench/single_design_controls.dart';
import 'workbench/series_item_briefs.dart';
import 'workbench/single_sketch.dart';
import 'workbench/fields.dart';
import 'workbench/photo_checklist.dart';
import 'workbench/input_navigation.dart';
import 'workbench/image_editor_surface.dart';
import 'workbench/review.dart';
import 'workbench/swatch_sheet.dart';
import 'workbench/fabric_controls.dart';
import 'gallery.dart' show GalleryDetail;
import 'module_buttons.dart';
import 'workbench/results_canvas.dart';
import 'workbench/result_evidence.dart';
import 'workbench/professional_review.dart';
import 'workbench/result_exports.dart' show whiteBrightness, whiteFrameFor;
import 'workbench/result_input.dart';
import 'workbench/result_destination.dart';
import 'workbench/design_handoff.dart';
import 'workbench/presets.dart';
import 'workbench/analysis_review.dart';
import 'workbench/operations.dart';
import 'workbench/production.dart';
import 'workbench/selection_editor.dart';
import 'workbench/workspace.dart';
import 'workbench/workspace_journal_native.dart'
    if (dart.library.js_interop) 'workbench/workspace_journal_web.dart';
import 'workbench/overview.dart';

const _ink = StudioStyle.ink,
    _lime = StudioStyle.lime,
    _lavender = StudioStyle.lilac;
const _icons = <String, IconData>{
  'elements': Icons.auto_awesome_outlined,
  'region': Icons.crop_free,
  'recolor': Icons.palette_outlined,
  'revision': Icons.content_cut,
  'knit': Icons.checkroom,
  'sketch': Icons.draw_outlined,
  'single-design': Icons.design_services_outlined,
  'inspiration': Icons.auto_awesome_outlined,
  'swatch': Icons.grid_on,
  'tryon': Icons.checkroom_outlined,
  'white': Icons.photo_outlined,
  'photo': Icons.photo_camera_outlined,
  'look': Icons.portrait_outlined,
  'outfit': Icons.layers_outlined,
  'production': Icons.straighten,
};

class WorkbenchController {
  VoidCallback? _open;
  Future<bool> Function(String, String?, bool)? _openTask;
  bool Function(String)? _supportsRestore, _supportsResume;
  Future<void> Function(String?)? _prepare;
  Future<void> prepareTaskRecovery([String? workId]) async {
    await _prepare?.call(workId);
  }

  bool supportsTaskRestore(String jobId) =>
      _supportsRestore?.call(jobId) ?? false;
  bool supportsTaskResume(String jobId) =>
      _supportsResume?.call(jobId) ?? false;
  Future<bool> openTaskWorkspace(
    String workId, {
    String? restoreJobId,
    bool resume = false,
  }) async => await _openTask?.call(workId, restoreJobId, resume) ?? false;
  List<WorkDraft>? _guestDrafts;
  int _guestPage = 0;
  String? _resumeOperation;
  (String, bool, bool)? _resumeCloud;
  final count = ValueNotifier<int?>(null);
  void openWorkspaces() => _open?.call();
}

class Workbench extends StatefulWidget {
  static const overviewSection = 2;
  final WorkbenchController? controller;
  final StudioApi api;
  final VoidCallback onHistory;
  final ValueChanged<String>? onNavigate;
  final int section;
  final bool visible;
  final ValueChanged<int>? onSection;
  final PickedFileData? importedResult;
  final VoidCallback? onImportConsumed;
  const Workbench({
    super.key,
    this.controller,
    required this.api,
    required this.onHistory,
    this.onNavigate,
    this.section = 0,
    this.visible = true,
    this.onSection,
    this.importedResult,
    this.onImportConsumed,
  });
  @override
  State<Workbench> createState() => _WorkbenchState();
}

class _WorkbenchState extends State<Workbench> with WidgetsBindingObserver {
  WorkCatalog? catalog;
  final pages = <WorkDraft>[];
  final pending = <String, PendingSubmission>{};
  final jobs = <String, List<Json>>{};
  WorkDraft get work => pages[current];
  int current = 0, localSection = 0, revision = 0;
  bool busy = false, workspaceLoaded = false;
  final polling = <WorkDraft>{};
  final jobRevisions = Expando<ValueNotifier<int>>();
  ValueNotifier<int> jobRevision(Json job) =>
      jobRevisions[job] ??= ValueNotifier(0);
  final pageLoads = <WorkDraft, Future<void>?>{};
  WorkDraft? pollPage;
  bool foreground = true;
  String? draggingRole;
  Timer? poll;
  StreamSubscription<({List<String> ids, String state})>? galleryUpdates;
  late final favorites = FavoriteTools(widget.api);
  bool managingFavorites = false;
  Future<void> manageFavorites() async {
    if (managingFavorites) return;
    managingFavorites = true;
    try {
      final tools = await catalogData;
      if (mounted && widget.visible)
        await editFavoriteTools(
          context,
          favorites,
          tools,
          _icons,
          refresh: activeSection == 1,
        );
    } finally {
      managingFavorites = false;
    }
  }

  final directorySearch = TextEditingController();
  String error = '';
  final scroll = ScrollController();
  Timer? saveTimer;
  final knownInputs = <String>{};
  late final bool guestAtMount = !widget.api.signedIn;
  bool cloudReady = false, saveQueued = false;
  Future<void>? saving;
  int cloudRevision = 0;
  String savedBody = '', syncError = '';
  WorkspaceJournal? deviceJournal;
  late final deviceReady = openDeviceJournal();
  final deviceFileWrites = <String, Future<void>>{};
  final deviceFiles = <String>{};
  String deviceSyncError = '';
  String? lastDeviceWrite;
  String get workspaceSyncNotice => syncError.isNotEmpty ? syncError : deviceSyncError;
  int get activeSection =>
      widget.onSection == null ? localSection : widget.section;
  WorkCatalog? directory;
  Future<void>? readingVisibility;
  bool directoryUnavailable = false;
  int? checkedNavigationSection;
  late final catalogData = loadDirectory();
  Future<WorkCatalog> loadDirectory() async {
    final tools = await WorkCatalog.load();
    directory = tools;
    await refreshVisibility();
    return tools;
  }

  Future<void> refreshVisibility() => readingVisibility ??= readVisibility()
      .whenComplete(() => readingVisibility = null);
  Future<void> readVisibility() async {
    if (directory == null) return;
    try {
      await directory!.refresh(widget.api);
      directoryUnavailable = false;
      if (!mounted) return;
      setState(() {
        for (final page in pages) {
          page.refreshDirectory(directory!);
        }
      });
      if (pages.isNotEmpty) widget.controller?.count.value = openTabs.length;
    } catch (_) {
      directoryUnavailable = true;
      // Keep the last directory while offline. Server-side quotes verify availability.
    }
  }

  bool visibleTool(String id) =>
      !(directory?.hiddenToolIds.contains(id) ?? false);
  void requireTool(String id) {
    if (!visibleTool(id)) throw const FormatException('该工具已下架，请选择其他工具。');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    syncPolling();
    if (foreground && widget.visible) refreshVisibility();
  }

  Future<void>? initializing;
  Future<Json>? initialSnapshot;
  Future<Json> snapshot() async =>
      Json.from(await widget.api.get('/workspace'));
  List<OverviewDraft> savedDrafts = [];
  bool overviewUnavailable = false;

  Future<void> readOverview() async {
    if (!widget.api.signedIn) return;
    try {
      await deviceReady;
      if (!mounted) return;
      final ownDraft = readDeviceDraft();
      final draft = ownDraft?['draft'] ??
          (await (initialSnapshot ??= snapshot()))['draft'];
      final tools = await catalogData;
      if (overviewUnavailable && directoryUnavailable)
        await refreshVisibility();
      if (!mounted) return;
      final saved = records(draft?['pages']);
      if (saved.isEmpty) {
        setState(() {
          savedDrafts = [];
          overviewUnavailable = false;
        });
        return;
      }
      final sampleImages = records(draft['images'])
          .where((im) => im['asset'] != null)
          .map((im) => im['id'] as String)
          .toSet();
      final active = (draft['current'] as int? ?? 0).clamp(0, saved.length - 1);
      final ordered = [
        saved[active],
        ...saved.reversed.where((p) => p != saved[active]),
      ];
      setState(() {
        savedDrafts = [
          for (final p in ordered.where((p) => p['closed'] != true))
            (
              editedAt: restoredEditTime(p, tools, sampleImages),
              id: p['id'] as String,
              title: WorkDraft.restoredTitle(
                tools.tool(p['toolId'])['name'],
                p['title'],
              ),
              toolId: p['toolId'] as String,
              tool: tools.tool(p['toolId'])['name'] as String,
              preview: null,
            ),
        ];
        overviewUnavailable = false;
      });
    } catch (_) {
      initialSnapshot = null;
      if (mounted) setState(() => overviewUnavailable = true);
    } finally {
      initialSnapshot = null;
    }
  }

  Future<void> ensureEditor() => initializing ??= load();

  Future<void> fromOverview(Future<void> Function() action) =>
      run(() => openFromOverview(action));

  bool get onOverview =>
      mounted && widget.visible && activeSection == Workbench.overviewSection;

  Future<void> openFromOverview(Future<void> Function() action) async {
    if (!onOverview) return;
    await ensureEditor();
    if (!onOverview) return;
    if (error.isNotEmpty) throw FormatException(error);
    if (onOverview) await action();
  }

  void openDraft(String id) {
    final index = pages.indexWhere((p) => p.id == id);
    if (index < 0) throw const FormatException('这个工作页已关闭');
    requireTool(pages[index].toolId);
    setState(() => current = index);
    nav(0);
  }

  Future<void> newFromHome() => run(() async {
    final directory = await catalogData;
    if (!onOverview) return;
    if (directory.tools.isEmpty) throw const FormatException('暂无开放的创作工具');
    final id = await pickNewTool(context, directory.directoryTools, _icons);
    if (id == null || !onOverview) return;
    await refreshVisibility();
    if (!onOverview) return;
    requireTool(id);
    final checked = !directoryUnavailable;
    await openFromOverview(
      () => chooseTool(id, newPage: true, directoryChecked: checked),
    );
  });

  Future<void> openDeviceJournal() async {
    if (!widget.api.signedIn) return;
    try {
      if (widget.api.workspaceScope case final String scope) {
        final storage = await WorkspaceJournal.open(scope);
        if (mounted && widget.api.workspaceScope == scope) deviceJournal = storage;
      }
    } catch (_) {
      deviceSyncError = '此设备无法暂存工作页，仍可同步到云端。';
    }
  }

  String? readDeviceRecord() {
    try {
      return deviceJournal?.load();
    } catch (_) {
      return null;
    }
  }

  Json? parseDeviceDraft(String? data) {
    try {
      return data == null ? null : Json.from(jsonDecode(data));
    } catch (_) {
      return null;
    }
  }

  Json? readDeviceDraft() => parseDeviceDraft(readDeviceRecord());

  WorkspaceSnapshot currentSnapshot() {
    for (final recent in [8, 3, 1, 0]) {
      final state = WorkspaceSnapshot.capture(pages, current, jobs, pending, jobLimit: recent);
      if (recent == 0 || utf8.encode(jsonEncode(state.draft)).length <= 950 * 1024)
        return state;
    }
    throw StateError('无法建立工作页快照');
  }

  Future<void> persistDeviceFiles(Iterable<WorkImage> images) async {
    final journal = deviceJournal;
    if (journal == null) return;
    for (final image in images) {
      if (!image.loaded || image.assetKey != null || image.galleryId != null ||
          knownInputs.contains(image.digest) || deviceFiles.contains(image.digest)) continue;
      final digest = image.digest;
      final task = deviceFileWrites.putIfAbsent(digest, () async {
        await journal.writeImage(digest, image.file.bytes);
        deviceFiles.add(digest);
      });
      if (mounted) journal.protectUnsavedImages(true);
      try {
        await task;
      } finally {
        deviceFileWrites.remove(digest);
        if (deviceFileWrites.isEmpty && deviceSyncError.isEmpty)
          journal.protectUnsavedImages(false);
      }
    }
  }

  void writeDeviceDraft(WorkspaceSnapshot state, {bool storeFiles = true}) {
    final journal = deviceJournal;
    if (journal == null) return;
    try {
      final record = jsonEncode({'revision': cloudRevision, 'draft': state.draft});
      if (journal.load() != record) journal.save(record);
      lastDeviceWrite = record;
      deviceSyncError = '';
      if (storeFiles) {
        unawaited(persistDeviceFiles(state.images.values).catchError((_) {
          if (mounted) {
            journal.protectUnsavedImages(true);
            setState(() => deviceSyncError = '部分原图尚未暂存，请等待同步完成。');
          }
        }));
      }
    } catch (_) {
      deviceSyncError = '此设备无法暂存工作页，请等待云端同步完成。';
      journal.protectUnsavedImages(true);
      rethrow;
    }
  }

  void discardDeviceDraft(String? record, {Set<String> serverBacked = const {}}) {
    final journal = deviceJournal;
    if (journal == null || record == null) return;
    try {
      if (!journal.clearIfCurrent(record)) return;
      if (lastDeviceWrite == record) lastDeviceWrite = null;
      for (final digest in serverBacked) {
        if (deviceFileWrites.containsKey(digest) || !deviceFiles.remove(digest)) continue;
        // A newer checkpoint can carry different images. Only remove bytes the
        // acknowledged revision already saved on the server.
        unawaited(journal.removeImage(digest).catchError((_) {}));
      }
    } catch (_) {
      // The server still retains an acknowledged draft.
    }
  }

  Json? readDeviceSubmission(String work) {
    try {
      final record = deviceJournal?.loadSubmission(work);
      if (record == null) return null;
      final data = Json.from(jsonDecode(record));
      return data['quoteId'] is String ? data : null;
    } catch (_) {
      return null;
    }
  }

  void clearPendingSubmission(String work) {
    final intent = pending.remove(work);
    try {
      if (intent == null || readDeviceSubmission(work)?['quoteId'] == intent.quote['id']) {
        deviceJournal?.removeSubmission(work);
      }
    } catch (_) {
      // A stale journal reuses the original quote ID on recovery.
    }
  }

  void restoreDeviceSubmissions(RestoredWorkspace state, WorkCatalog tools) {
    for (final page in state.pages) {
      final checkpoint = readDeviceSubmission(page.id);
      if (checkpoint == null || state.pending.containsKey(page.id)) continue;
      if (state.jobs[page.id]?.any((job) => job['quoteId'] == checkpoint['quoteId']) == true)
        continue;
      try {
        final recovered = RestoredWorkspace.fromDraft(
          Json.from(checkpoint['draft']), tools, widget.api, knownInputs,
          readDeviceImage: deviceJournal?.readImage,
        ).pending[page.id];
        if (recovered != null) state.pending[page.id] = recovered;
      } catch (_) {
        // A malformed local intent cannot prevent opening server work pages.
      }
    }
  }

  Future<({RestoredWorkspace? state, int revision, String? notice, bool fromDevice})> readCloudWorkspace(
    WorkCatalog tools, {
    bool initial = false,
    bool useDevice = true,
  }) async {
    await deviceReady;
    final originalLocal = readDeviceRecord();
    final local = useDevice ? parseDeviceDraft(originalLocal) : null;
    final localDraft = local?['draft'];
    final localRevision = local?['revision'];
    final request = initial ? initialSnapshot ?? snapshot() : snapshot();
    if (initial) initialSnapshot = null;
    Json? response;
    try {
      response = localDraft is Map && localRevision is int
          ? await request.timeout(const Duration(seconds: 4))
          : await request;
    } catch (_) {
      if (localDraft is! Map || localRevision is! int) rethrow;
    }
    RestoredWorkspace? restore(dynamic data, {bool device = false}) {
      if (data == null || !mounted) return null;
      final state = RestoredWorkspace.fromDraft(
        Json.from(data), tools, widget.api, knownInputs,
        readDeviceImage: device ? deviceJournal?.readImage : null,
      );
      restoreDeviceSubmissions(state, tools);
      return state;
    }
    if (localDraft is Map && localRevision is int &&
        !const DeepCollectionEquality().equals(localDraft, response?['draft'])) {
      final notice = response == null
          ? '云端暂不可用，已打开本机未同步的工作页。'
          : response['revision'] != localRevision
          ? '云端工作页已在其他设备更新，已保留本机未同步的修改。'
          : null;
      return (state: restore(localDraft, device: true), revision: localRevision,
        notice: notice, fromDevice: true);
    }
    final state = restore(response?['draft']);
    discardDeviceDraft(originalLocal);
    return (state: state, revision: response!['revision'] as int,
      notice: null, fromDevice: false);
  }

  void applyCloudWorkspace(({RestoredWorkspace? state, int revision, String? notice, bool fromDevice}) cloud) {
    final state = cloud.state ?? RestoredWorkspace();
    pages
      ..clear()
      ..addAll(state.pages);
    pageLoads
      ..clear()
      ..addEntries(state.pages.map((page) => MapEntry(page, null)));
    current = state.current;
    jobs
      ..clear()
      ..addAll(state.jobs);
    pending
      ..clear()
      ..addAll(state.pending);
    revision++;
    cloudReady = cloud.notice == null;
    cloudRevision = cloud.revision;
    syncError = cloud.notice ?? '';
    savedBody = cloud.fromDevice ? '' : jsonEncode(currentSnapshot().draft);
  }

  Future<void> preparePage(WorkDraft page) {
    if (!pageLoads.containsKey(page)) return Future.value();
    return pageLoads[page] ??=
        loadPageImages(page, jobs[page.id] ?? [], pending).then((_) {
          if (mounted && pageLoads.containsKey(page)) {
            setState(() {
              pageLoads.remove(page);
            });
          }
        });
  }

  Future<void> restoreCloud() async {
    if (!widget.api.signedIn || catalog == null) return;
    cloudReady = false;
    try {
      final cloud = await readCloudWorkspace(catalog!, useDevice: false);
      if (!mounted) return;
      setState(() => applyCloudWorkspace(cloud));
      widget.controller?.count.value = openTabs.length;
    } catch (e) {
      if (mounted) setState(() => syncError = '工作页同步失败：$e');
    }
  }

  void closeWorkspacePage(WorkDraft page) {
    final active = work;
    final index = pages.indexOf(page);
    pages.removeAt(index);
    jobs.remove(page.id);
    clearPendingSubmission(page.id);
    pageLoads.remove(page);
    savedDrafts.removeWhere((draft) => draft.id == page.id);
    if (pages.isEmpty) {
      current = 0;
    } else if (active != page) {
      current = pages.indexOf(active);
    } else {
      current = index.clamp(0, pages.length - 1);
      if (!visibleTool(work.toolId) && openTabs.isNotEmpty) {
        current = pages.indexOf(openTabs.first);
      }
    }
    revision++;
    queueSave();
    unawaited(flushSave());
  }

  void rememberGuestPages(WorkbenchController controller) {
    controller._guestDrafts = List.of(pages);
    controller._guestPage = current;
  }

  void queueSave() {
    if (!mounted || !workspaceLoaded) return;
    widget.controller?.count.value = openTabs.length;
    if (!widget.api.signedIn && guestAtMount && catalog != null) {
      final controller = widget.controller;
      if (controller != null) rememberGuestPages(controller);
      return;
    }
    if (!widget.api.signedIn) return;
    if (deviceJournal != null) {
      try {
        final state = currentSnapshot();
        if (savedBody == jsonEncode(state.draft)) {
          discardDeviceDraft(lastDeviceWrite);
        } else {
          writeDeviceDraft(state);
        }
      } catch (_) {
        // Cloud synchronization can still checkpoint this draft.
      }
    }
    if (!cloudReady) return;
    saveQueued = true;
    saveTimer?.cancel();
    saveTimer = Timer(const Duration(milliseconds: 500), flushSave);
  }

  Future<void> flushSave() =>
      saving ??= saveWorkspace().whenComplete(() => saving = null);

  Future<void> saveWorkspace() async {
    try {
      while (saveQueued && mounted && cloudReady && widget.api.signedIn) {
        saveQueued = false;
        final snapshot = currentSnapshot(), encoded = jsonEncode(snapshot.draft);
        if (savedBody == encoded) continue;
        final deviceRecord = jsonEncode({'revision': cloudRevision, 'draft': snapshot.draft});
        final owner = widget.api.workspaceScope;
        bool isCurrent() => mounted && widget.api.signedIn && widget.api.workspaceScope == owner;
        await snapshot.uploadNewInputs(
          widget.api, knownInputs,
          readDeviceImage: deviceJournal?.readImage,
          isCurrent: isCurrent,
        );
        if (!isCurrent()) return;
        final response = await widget.api.put('/workspace', {
          'revision': cloudRevision,
          'draft': snapshot.draft,
        });
        if (!mounted) return;
        cloudRevision = response['revision'];
        savedBody = encoded;
        if (jsonEncode(currentSnapshot().draft) == encoded) {
          discardDeviceDraft(deviceRecord, serverBacked: {
            for (final image in snapshot.images.values)
              if (image.loaded && deviceFiles.contains(image.digest) && knownInputs.contains(image.digest)) image.digest,
          });
        } else {
          queueSave();
        }
        if (syncError.isNotEmpty || deviceSyncError.isNotEmpty)
          setState(() {
            syncError = '';
            deviceSyncError = '';
          });
        if (deviceFileWrites.isEmpty) deviceJournal?.protectUnsavedImages(false);
      }
    } catch (e) {
      if (mounted)
        setState(() {
          if (e is ApiFailure && e.status == 409) cloudReady = false;
          syncError = '工作页尚未同步：$e';
        });
    }
  }

  Future<void> retrySync() async {
    if (cloudReady) {
      queueSave();
      await flushSave();
      return;
    }
    try {
      final cloud = await snapshot();
      if (!mounted) return;
      if (cloud['revision'] == cloudRevision) {
        setState(() => cloudReady = true);
        queueSave();
        await flushSave();
        return;
      }
    } catch (e) {
      if (mounted) setState(() => syncError = '工作页尚未同步：$e');
      return;
    }
    final reload = await showAdaptiveDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('重新载入云端工作页？'),
        content: const Text('将在此设备打开服务器上的版本。尚未同步的修改会被替换。'),
        actions: [
          DialogButtons(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('保留当前草稿'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('重新载入'),
              ),
            ],
          ),
        ],
      ),
    );
    if (reload == true && mounted) await restoreCloud();
  }

  Json? findStoredJob(String id) =>
      jobs.values.expand((js) => js).where((j) => j['id'] == id).firstOrNull;
  bool supportsTaskRestore(String id) {
    final j = findStoredJob(id);
    if (j == null ||
        j['spec'] == null ||
        j['files'] is! Map ||
        !visibleTool(j['spec']['toolId'] ?? ''))
      return false;
    final inputs = records(j['spec']['inputs']);
    return (inputs.isNotEmpty ||
            [
              'pattern-generate',
              'moodboard',
              'single-design',
            ].contains(j['spec']['toolId'])) &&
        inputs.every((i) {
          final image = j['files'][i['inputId']] as WorkImage?;
          return image != null && image.loaded && image.digest == i['sha256'];
        });
  }

  bool supportsTaskResume(String id) =>
      pending.values.any((p) => p.jobId == id);
  Future<bool> openTaskWorkspace(
    String id,
    String? archived,
    bool resume,
  ) async {
    await ensureEditor();
    if (!mounted || busy || widget.api.signedIn && !cloudReady || pages.isEmpty)
      return false;
    final origin = pages.indexWhere((w) => w.id == id);
    if (origin < 0 || (!resume && !visibleTool(pages[origin].toolId)))
      return false;
    await preparePage(pages[origin]);
    if (!mounted) return false;
    if (resume) {
      final intent = pending[id];
      if (intent == null || intent.jobId != archived) return false;
    }
    if (archived != null && !resume) {
      final job = findStoredJob(archived);
      if (job == null ||
          job['spec']?['workInstanceId'] != id ||
          !supportsTaskRestore(archived))
        return false;
      final clone = restoreJobDraft(job, catalog!);
      if (clone == null) return false;
      clone.markEdited();
      pages.add(clone);
      current = pages.length - 1;
    } else {
      current = origin;
    }
    nav(0);
    queueSave();
    if (resume) await run(() => quote(pending[id]!.spec['operation']));
    return true;
  }

  late final VoidCallback openPages = () {
    if (activeSection == Workbench.overviewSection) {
      fromOverview(pagesDialog);
    } else {
      run(() async {
        await ensureEditor();
        if (mounted && workspaceLoaded) await pagesDialog();
      });
    }
  };
  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    if (widget.visible) {
      unawaited(catalogData);
    }
    galleryUpdates = galleryImageStateChanges.listen((event) {
      if (!mounted) return;
      setState(() {
        for (final job in jobs.values.expand((page) => page)) {
          for (final item in records(job['items'])) {
            if (event.ids.contains(item['id']))
              item['galleryState'] = event.state;
          }
        }
        if (event.state == 'purged') forgetGalleryInputs(event.ids.toSet());
      });
      if (event.state == 'purged') queueSave();
    });
    if (widget.visible && activeSection == Workbench.overviewSection)
      favorites.load();
    widget.controller?._open = openPages;
    widget.controller?._openTask = openTaskWorkspace;
    widget.controller?._prepare = (id) async {
      await ensureEditor();
      final page = pages.where((p) => p.id == id).firstOrNull;
      if (mounted && page != null) await preparePage(page);
    };
    widget.controller?._supportsRestore = supportsTaskRestore;
    widget.controller?._supportsResume = supportsTaskResume;
    if (!widget.visible) return;
    if (activeSection == Workbench.overviewSection &&
        widget.controller?._guestDrafts == null) {
      readOverview();
    } else {
      ensureEditor();
    }
  }

  @override
  void didUpdateWidget(Workbench old) {
    super.didUpdateWidget(old);
    final checked = old.visible && checkedNavigationSection == widget.section;
    checkedNavigationSection = null;
    if (widget.visible &&
        (!old.visible || widget.section != old.section) &&
        !checked) {
      refreshVisibility();
    }
    if (widget.visible &&
        (!old.visible || widget.section != old.section) &&
        activeSection == Workbench.overviewSection)
      favorites.load();
    if (!widget.visible) return;
    if (!old.visible &&
        activeSection == Workbench.overviewSection &&
        !workspaceLoaded)
      readOverview();
    if (activeSection != Workbench.overviewSection) ensureEditor();
    if (widget.importedResult != null &&
        old.importedResult != widget.importedResult &&
        workspaceLoaded) {
      scheduleImport(widget.importedResult!);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    deviceJournal?.protectUnsavedImages(false);
    saveTimer?.cancel();
    poll?.cancel();
    galleryUpdates?.cancel();
    if (identical(widget.controller?._open, openPages)) {
      widget.controller?._open = null;
      widget.controller?._openTask = null;
      widget.controller?._prepare = null;
      widget.controller?._supportsRestore = null;
      widget.controller?._supportsResume = null;
    }
    inputNavigation?.dispose();
    favorites.dispose();
    directorySearch.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final retryDirectory = error.isNotEmpty && directoryUnavailable;
    if (error.isNotEmpty) setState(() => error = '');
    try {
      final tools = await catalogData;
      if (retryDirectory) await refreshVisibility();
      if (!mounted) return;
      setState(() => catalog = tools);
      final cloud = widget.api.signedIn
          ? await readCloudWorkspace(tools, initial: true)
          : null;
      if (!mounted) return;
      final controller = widget.controller;
      final incoming = cloud == null ? null : controller?._guestDrafts;
      setState(() {
        workspaceLoaded = true;
        if (cloud != null) applyCloudWorkspace(cloud);
        if (incoming != null && incoming.isNotEmpty) {
          current = pages.length + controller!._guestPage;
          pages.addAll(incoming);
          revision++;
        }
      });
      controller?.count.value = openTabs.length;

      if (cloud?.fromDevice == true && cloud?.notice == null) queueSave();

      if (!mounted) return;
      if (incoming != null && controller != null) {
        final resume = controller._resumeOperation,
            slot = controller._resumeCloud;
        controller._guestDrafts = null;
        controller._resumeOperation = null;
        controller._resumeCloud = null;
        queueSave();
        if (resume != null) await run(() => quote(resume));
        if (slot != null && mounted)
          await run(() => addCloud(slot.$1, slot.$2, openMaterials: slot.$3));
      }
      if (!mounted) return;
      if (widget.importedResult != null) scheduleImport(widget.importedResult!);
    } catch (e) {
      if (mounted)
        setState(() {
          initializing = null;
          error = '$e';
        });
    }
  }

  PickedFileData? scheduledImport;
  void scheduleImport(PickedFileData file) {
    if (identical(scheduledImport, file)) return;
    scheduledImport = file;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(file, widget.importedResult)) return;
      if (busy) {
        scheduledImport = null;
        return;
      }
      widget.onImportConsumed?.call();
      run(() => importResult(file)).whenComplete(() {
        if (identical(scheduledImport, file)) scheduledImport = null;
      });
    });
  }

  Future<void> importResult(PickedFileData file) async {
    if (pages.isNotEmpty) await preparePage(work);
    if (!mounted) return;
    if (file is RoutedResult && visibleTool(file.destination.tool)) {
      // A gallery action can target a saved job before its page has polled.
      final job = (jobs[file.sourcePage] ?? const <Json>[])
          .where((j) => j['id'] == file.sourceJob)
          .firstOrNull;
      if (job != null &&
          needsPoll(job) &&
          !records(job['items']).any((item) => item['id'] == file.galleryId)) {
        final details = Json.from(await widget.api.get('/jobs/${job['id']}'));
        if (!mounted) return;
        if (!records(
          job['items'],
        ).any((item) => item['id'] == file.galleryId)) {
          job.addAll(details);
          final owner = pages.where((p) => p.id == file.sourcePage).firstOrNull;
          if (owner != null &&
              job['status'] == 'succeeded' &&
              consumeRecolorOverride(owner, job['overrideToken']))
            queueSave();
        }
      }
      return applyResultDestination(
        file.destination,
        file,
        sourcePage: file.sourcePage,
      );
    }
    return chooseResultDestination(
      () async => file,
      primaryGarment: file.preserveDetails != null,
    );
  }

  void nav(int n, {bool directoryChecked = false}) {
    if (widget.onSection != null) {
      if (directoryChecked && widget.section != n) {
        // Only the parent rebuild caused by this navigation can reuse its check.
        checkedNavigationSection = n;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          checkedNavigationSection = null;
        });
      }
      widget.onSection!(n);
    } else {
      setState(() => localSection = n);
      if (!directoryChecked) refreshVisibility();
    }
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e is FormatException ? e.message : '$e')),
        );
    } finally {
      if (mounted) {
        setState(() => busy = false);
        queueSave();
        final incoming = widget.importedResult;
        if (incoming != null && workspaceLoaded) scheduleImport(incoming);
      }
    }
  }

  static const imageGroup = XTypeGroup(
    label: '图片',
    extensions: ['jpg', 'jpeg', 'png', 'webp'],
    mimeTypes: ['image/jpeg', 'image/png', 'image/webp'],
    uniformTypeIdentifiers: [
      'public.jpeg',
      'public.png',
      'org.webmproject.webp',
    ],
  );
  Future<WorkImage?> pickImage() async {
    final x = await openFile(acceptedTypeGroups: [imageGroup]);
    if (x == null) return null;
    return readFile(x);
  }

  Future<WorkImage> readFile(XFile x) async {
    if (await x.length() > 12 * 1024 * 1024)
      throw const FormatException('请选用 12 MB 以内的图片');
    final data = await x.readAsBytes();
    final mime = lookupMimeType(x.name, headerBytes: data);
    if (!['image/png', 'image/jpeg', 'image/webp'].contains(mime))
      throw const FormatException('请选择 JPG、PNG 或 WebP 图片');
    return WorkImage.read(PickedFileData(x.name, data, mime!));
  }

  Future<WorkImage?> pickSlotImage() async {
    if (!widget.api.signedIn) return pickImage();
    final fromCloud = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              StudioListRow(
                child: ListTile(
                  leading: const Icon(Icons.add_photo_alternate_outlined),
                  title: const Text('从设备选图'),
                  onTap: () => Navigator.pop(c, false),
                ),
              ),
              StudioListRow(
                child: ListTile(
                  leading: const Icon(Icons.cloud_outlined),
                  title: const Text('历史记录'),
                  onTap: () => Navigator.pop(c, true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (fromCloud == null || !mounted) return null;
    if (!fromCloud) return pickImage();
    final selected = await pickCloudImages(context, widget.api, limit: 1);
    return selected.isEmpty ? null : WorkImage.read(selected.first);
  }

  int roomFor(WorkDraft w, String role, bool multiple) {
    if (!multiple) {
      if (['detail', 'garmentDetail'].contains(role) &&
          (w.files['detailReferences'] ?? []).length >= 6)
        return 0;
      return 1;
    }
    final legacy = role == 'detailReferences'
        ? (w.files['detail']?.length ?? 0) +
              (w.files['garmentDetail']?.length ?? 0)
        : 0;
    final slot = w.slots.where((slot) => slot['id'] == role).firstOrNull;
    final limit = slot?['max'] as int? ?? 6;
    return (limit - (w.files[role]?.length ?? 0) - legacy).clamp(0, limit);
  }

  void acceptImages(
    WorkDraft w,
    String role,
    bool multiple,
    List<WorkImage> images,
  ) {
    if (!mounted || work != w || images.isEmpty) return;
    if (role == 'yarns' && yarnLocked(w))
      throw const FormatException('请先更换纱线，重新开始');
    if (images.length > roomFor(w, role, multiple))
      throw const FormatException('所选图片超过此用途的剩余数量');
    final current = multiple ? [...?w.files[role], ...images] : images;
    if (role == 'partReferences' &&
        current.map((im) => im.id).toSet().length != current.length)
      throw const FormatException('该部位参考图已添加，请编辑已有说明');
    if (role == 'detailReferences' &&
        current.map((im) => im.digest).toSet().length != current.length)
      throw const FormatException('细节参考图不能重复');
    if (role == 'elementReferenceImage') {
      final digests = current.map((im) => im.digest).toSet();
      if (digests.length != current.length) {
        throw const FormatException('元素参考图不能重复');
      }
      if (digests.contains(w.source?.digest)) {
        throw const FormatException('请选择与服装原图不同的元素参考图');
      }
    }
    if (['region', 'local-redesign'].contains(w.toolId) &&
        role == w.primaryRole &&
        w.source != null &&
        w.source!.digest != images.first.digest) {
      w.files.remove('mask');
    }
    if (w.toolId == 'production' && role == w.primaryRole && w.source != null) {
      if (w.source!.digest == images.first.digest) return;
      resetProductionPage(w);
    }
    if (w.toolId == 'single-design' &&
        role == 'sketch' &&
        w.source?.digest != images.first.digest) {
      w.clearSingleSketchLayers();
    }
    w.files[role] = List<WorkImage>.of(current);
    if (w.toolId == 'pose-variants' && role == 'poseReference') {
      w.params['_poseRequestSource'] = 'reference';
      w.params.remove('_preferLibraryPoses');
    }
    if (w.usesSketchGarment) reconcileSketchReference(w, role);
    if (w.toolId == 'tryon' && role == 'swatch')
      w.params.remove('swatchMeasurement');
    if (['sketch', 'pattern-extract', 'palette-extract'].contains(w.toolId)) {
      w.files.remove('_original:$role');
      w.params.remove('_confirmed');
    }
    if (w.toolId == 'production') unconfirmProduction(w);
    if (w.primaryRole == role) {
      w.original = null;
      w.selections = [];
      w.params['_version'] = 0;
      w.recipe = null;
    }
    changed();
  }

  Future<void> receiveDrop(
    List<DropItem> items,
    String role,
    bool multiple,
  ) async {
    if (items.isEmpty) return;
    final w = work, available = roomFor(w, role, multiple);
    if (items.length > available)
      throw FormatException(
        multiple ? '此输入剩余 $available 张位置' : '该用途一次只能拖入一张图片',
      );
    final images = <WorkImage>[];
    for (final item in items) {
      if (item is DropItemDirectory) throw const FormatException('请选择图片文件');
      final bookmark = item.extraAppleBookmark;
      bool authorized = false;
      try {
        if (bookmark != null && bookmark.isNotEmpty)
          authorized = await DesktopDrop.instance
              .startAccessingSecurityScopedResource(bookmark: bookmark);
        images.add(await readFile(item));
      } finally {
        if (authorized && bookmark != null)
          await DesktopDrop.instance.stopAccessingSecurityScopedResource(
            bookmark: bookmark,
          );
      }
    }
    acceptImages(w, role, multiple, images);
  }

  Future<void> chooseTool(
    String id, {
    bool newPage = false,
    bool directoryChecked = false,
  }) async {
    requireTool(id);
    final found = pages.lastIndexWhere(
      (p) =>
          (p.toolId == id ||
              id == 'revision' && catalog!.directoryId(p.toolId) == id) &&
          !(id == 'outfit' && p.mode == 'series'),
    );
    if (!newPage && found >= 0) {
      setState(() => current = found);
      nav(0, directoryChecked: directoryChecked);
      return;
    }
    final w = WorkDraft(catalog!.tool(id));
    w.selectRedesignMode(catalog!, w.mode);
    setState(() {
      final name = w.title;
      final existing = pages.map((p) => p.title).toSet();
      for (var number = 2; existing.contains(w.title); number++) {
        w.title = '$name $number';
      }
      pages.add(w);
      current = pages.length - 1;
      revision++;
    });
    nav(0, directoryChecked: directoryChecked);
  }

  Future<void> changeSource() async {
    final w = work;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('更换原款', style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 16),
              Row(
                children: [
                  for (final (key, label) in [
                    ('base', '米白针织开衫'),
                    ('shirt', '鼠尾草绿衬衫'),
                    ('navy', '藏青针织开衫'),
                  ])
                    Expanded(
                      child: InkWell(
                        onTap: () => Navigator.pop(c, key),
                        child: Column(
                          children: [
                            Image.asset(
                              '$workAssets$key.webp',
                              width: 80 * StudioStyle.thumbnailAspect,
                              height: 80,
                              fit: StudioStyle.thumbnailFit,
                            ),
                            Text(label, textAlign: TextAlign.center),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(c, 'upload'),
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('从设备选图'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null) return;
    final image = choice == 'upload'
        ? await pickImage()
        : await WorkImage.sample(
            choice,
            {'base': '米白针织开衫', 'shirt': '鼠尾草绿衬衫', 'navy': '藏青针织开衫'}[choice]!,
          );
    if (image != null && mounted)
      setState(() {
        w.markEdited();
        if (['region', 'local-redesign'].contains(w.toolId))
          w.files.remove('mask');
        w.files[w.primaryRole] = [image];
        w.original = null;
        w.params['_version'] = 0;
        w.selections = [];
      });
  }

  Future<void> draw([int? initialRegion, bool focusNote = false]) async {
    final w = work, src = work.source;
    if (src == null) return;
    if (!['region', 'elements', 'local-redesign'].contains(w.toolId)) {
      await showImageEditor<void>(
        context: context,
        builder: (c) => Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: CloseButton(onPressed: () => Navigator.pop(c)),
            ),
            Expanded(
              child: InteractiveViewer(
                minScale: .7,
                maxScale: 6,
                child: SizedBox.expand(
                  child: Image.memory(src.file.bytes, fit: BoxFit.contain),
                ),
              ),
            ),
          ],
        ),
      );
      return;
    }
    final boxes = await showImageEditor<List<Selection>>(
      context: context,
      builder: (context) => SelectionEditor(
        image: src,
        regions: w.selections,
        initialSelection: initialRegion,
        focusInitialNote: focusNote,
        note: w.note,
        pick: pickSlotImage,
        allowReference: w.toolId != 'elements',
      ),
    );
    if (boxes != null && mounted && w.source == src) {
      w.selections = boxes;
      changed();
    }
  }

  List<WorkDraft> get openTabs => [
    ...pages.where((p) => p.pinned && visibleTool(p.toolId)),
    ...pages.where((p) => !p.pinned && visibleTool(p.toolId)),
  ];

  void movePage(WorkDraft source, WorkDraft target) {
    if (source == target || source.pinned != target.pinned) return;
    final active = work;
    final destination = pages.indexOf(target);
    pages.remove(source);
    pages.insert(destination, source);
    current = pages.indexOf(active);
  }

  bool get desktopWebTabs {
    final platform = Theme.of(context).platform;
    return kIsWeb &&
        MediaQuery.sizeOf(context).width >= 720 &&
        platform != TargetPlatform.android &&
        platform != TargetPlatform.iOS;
  }

  Widget workspaceTabs() {
    final tabs = openTabs;
    if (tabs.isEmpty) return const SizedBox.shrink();

    void reorder(int from, int to) {
      setState(() => movePage(tabs[from], tabs[to]));
      queueSave();
    }

    if (desktopWebTabs) {
      final gutter = StudioStyle.pageGutter(context);
      return Padding(
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 0),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1350),
            child: DesktopWorkspaceTabs(
              tabs: tabs,
              activeId: work.id,
              onOpen: (page) => run(() async => openDraft(page.id)),
              onClose: busy
                  ? null
                  : (page) => setState(() => closeWorkspacePage(page)),
              onReorder: reorder,
            ),
          ),
        ),
      );
    }

    if (tabs.length < 2) return const SizedBox.shrink();
    return SizedBox(
      height: 52,
      child: ReorderableListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        buildDefaultDragHandles: false,
        scrollDirection: Axis.horizontal,
        itemCount: tabs.length,
        onReorderItem: reorder,
        itemBuilder: (c, i) {
          final p = tabs[i];
          final active = p == work;
          return Padding(
            key: ValueKey(p.id),
            padding: const EdgeInsets.only(right: 6),
            child: SizedBox(
              width: 166,
              child: ReorderableDelayedDragStartListener(
                index: i,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: active ? _lime : null,
                  ),
                  onPressed: () => run(() async => openDraft(p.id)),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (p.pinned) const Icon(Icons.push_pin, size: 14),
                        Text(p.title),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> pagesDialog() async {
    var search = '';
    final choice = await showModalBottomSheet<({String id, bool create})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          final tabs = openTabs;
          final selected = current >= 0 && current < pages.length ? work : null;
          final matches = tabs
              .where(
                (p) => '${p.title} ${p.tool['name']}'.toLowerCase().contains(
                  search,
                ),
              )
              .toList();

          void save(VoidCallback f) {
            setState(f);
            update(() {});
            queueSave();
          }

          WorkDraft? neighbor(WorkDraft p, int step) {
            final group = tabs
                .where((other) => other.pinned == p.pinned)
                .toList();
            final at = group.indexOf(p);
            return at < 0 || at + step < 0 || at + step >= group.length
                ? null
                : group[at + step];
          }

          Future<void> action(WorkDraft p, String act) async {
            if (act == 'rename') {
              String value = p.title;
              final name = await showDialog<String>(
                context: c,
                builder: (d) => AlertDialog(
                  title: const Text('工作页名称'),
                  content: TextFormField(
                    initialValue: value,
                    autofocus: true,
                    maxLength: 80,
                    onChanged: (v) => value = v,
                    onFieldSubmitted: (v) => Navigator.pop(d, v.trim()),
                  ),
                  actions: [
                    DialogButtons(
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(d),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(d, value.trim()),
                          child: const Text('保存'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
              if (name != null && name.isNotEmpty && mounted && c.mounted)
                save(() {
                  p.title = name;
                  p.markEdited();
                });
              return;
            }
            if (act == 'copy') {
              try {
                await preparePage(p);
              } catch (error) {
                if (c.mounted)
                  ScaffoldMessenger.of(
                    c,
                  ).showSnackBar(SnackBar(content: Text('$error')));
                return;
              }
              if (!mounted || !c.mounted) return;
              final draft = p.duplicate()..markEdited();
              save(() => pages.add(draft));
              if (c.mounted) Navigator.pop(c, (id: draft.id, create: false));
              return;
            }
            if (act == 'pin') {
              save(() => p.pinned = !p.pinned);
              return;
            }
            final target = neighbor(p, act == 'up' ? -1 : 1);
            if (target != null) save(() => movePage(p, target));
          }

          Widget pageRow(WorkDraft p) {
            final active = p == selected;
            final subtitle = [
              if (active) '当前工作页',
              if (p.pinned) '已固定',
              if (p.title != p.tool['name']) p.tool['name'],
            ].join(' · ');
            return Material(
              key: ValueKey('workspace-row:${p.id}'),
              color: active ? StudioStyle.lilacSoft : StudioStyle.rowFill,
              borderRadius: BorderRadius.circular(StudioStyle.controlRadius),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                selected: active,
                selectedColor: StudioStyle.ink,
                selectedTileColor: Colors.transparent,
                contentPadding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                minLeadingWidth: 32,
                horizontalTitleGap: 12,
                leading: Icon(
                  directoryToolIcon(p.tool, _icons),
                  color: StudioStyle.ink,
                ),
                title: Text(
                  p.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: active
                      ? Theme.of(c).textTheme.titleMedium
                      : Theme.of(c).textTheme.bodyLarge,
                ),
                subtitle: subtitle.isEmpty
                    ? null
                    : Text(subtitle, style: Theme.of(c).textTheme.bodySmall),
                onTap: () => Navigator.pop(c, (id: p.id, create: false)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PopupMenuButton<String>(
                      tooltip: '管理工作页',
                      onSelected: (v) => action(p, v),
                      itemBuilder: (_) => [
                        const StudioMenuItem(
                          value: 'rename',
                          child: Text('重命名'),
                        ),
                        const StudioMenuItem(
                          value: 'copy',
                          child: Text('复制工作页'),
                        ),
                        StudioMenuItem(
                          value: 'pin',
                          child: Text(p.pinned ? '取消固定' : '固定工作页'),
                        ),
                        if (neighbor(p, -1) != null)
                          const StudioMenuItem(value: 'up', child: Text('上移')),
                        if (neighbor(p, 1) != null)
                          const StudioMenuItem(
                            value: 'down',
                            child: Text('下移'),
                          ),
                      ],
                    ),
                    IconButton(
                      key: ValueKey('close-workspace:${p.id}'),
                      tooltip: '关闭工作页「${p.title}」',
                      icon: const Icon(Icons.close, size: 19),
                      onPressed: () => save(() => closeWorkspacePage(p)),
                    ),
                  ],
                ),
              ),
            );
          }

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: math.min(MediaQuery.sizeOf(c).height * .76, 600),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '工作页',
                              style: Theme.of(c).textTheme.titleLarge,
                            ),
                          ),
                          CloseButton(onPressed: () => Navigator.pop(c)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      TextField(
                        decoration: const InputDecoration(
                          labelText: '搜索工作页',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (v) =>
                            update(() => search = v.trim().toLowerCase()),
                      ),
                      const SizedBox(height: StudioStyle.groupGap),
                      Expanded(
                        child: ListView.separated(
                          key: const ValueKey('workspace-results'),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: matches.isEmpty ? 1 : matches.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: StudioStyle.itemGap),
                          itemBuilder: (_, index) => matches.isEmpty
                              ? Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 24,
                                  ),
                                  child: Text(
                                    tabs.isEmpty ? '暂无打开的工作页' : '未找到匹配的工作页',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(c).textTheme.bodyMedium
                                        ?.copyWith(color: StudioStyle.muted),
                                  ),
                                )
                              : pageRow(matches[index]),
                        ),
                      ),
                      const SizedBox(height: StudioStyle.groupGap),
                      FilledButton.icon(
                        onPressed: catalog?.tools.isNotEmpty != true
                            ? null
                            : () async {
                                FocusScope.of(c).unfocus();
                                final id = await pickNewTool(
                                  c,
                                  catalog!.directoryTools,
                                  _icons,
                                );
                                if (id != null && c.mounted) {
                                  Navigator.pop(c, (id: id, create: true));
                                }
                              },
                        icon: const Icon(Icons.add),
                        label: const Text('新建工作页'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || choice == null) return;
    if (choice.create) {
      await refreshVisibility();
      if (mounted) {
        await chooseTool(
          choice.id,
          newPage: true,
          directoryChecked: !directoryUnavailable,
        );
      }
    } else {
      openDraft(choice.id);
    }
  }

  Future<void> quote(
    String operation, {
    Json? supplied,
    Map<String, WorkImage>? suppliedFiles,
    String? origin,
  }) async {
    final w = work;
    final productionSource = w.toolId == 'production' ? w.source : null;
    final executionId =
        pending[w.id]?.spec['toolId'] as String? ??
        supplied?['toolId'] as String? ??
        (operation == 'generate' ? w.submissionToolId : w.toolId);
    if (pending[w.id]?.jobId == null) requireTool(executionId);
    final hold =
        catalog?.submissionHold(executionId, operation) ??
        (supplied == null
            ? null
            : catalog?.submissionHold(executionId, supplied['operation']));
    if (pending[w.id] == null && hold != null)
      throw FormatException(hold == '待定价' ? '价格发布后可提交' : '此工具暂未开放提交');
    if (!widget.api.signedIn &&
        guestAtMount &&
        widget.controller != null &&
        widget.api.onLoginRequired != null) {
      final controller = widget.controller!;
      rememberGuestPages(controller);
      controller._resumeOperation = operation;
      final ok = await widget.api.onLoginRequired!();
      if (!ok) {
        controller._resumeOperation = null;
      }
      return;
    }

    if (pending[w.id] == null) {
      if (supplied == null && operation == 'generate') {
        final reason = validationMessage(w);
        if (reason != null) throw FormatException(reason);
      }
      if (activeJob(w)) throw const FormatException('当前工作页已有任务正在处理');
      var spec = supplied ?? w.spec(operation);
      final files = suppliedFiles ?? w.uploadFiles;
      if (spec['followUp'] != null) {
        for (final input in records(spec['inputs'])) {
          final file = files[input['inputId']];
          if (file == null ||
              !await file.load() ||
              file.digest != input['sha256']) {
            throw const FormatException('原任务输入图已缺失或更换，请重新选择原图');
          }
        }
        if (!mounted) return;
      }
      if ((supplied == null || operation == 'append') &&
          toolChapters.containsKey(w.toolId))
        addHistory(spec, jobs[w.id] ?? []);
      if (w.toolId == 'sketch' &&
          operation == 'generate' &&
          w.params['_confirmed'] is Map) {
        final confirmation = w.params['_confirmed'] as Map;
        if (jsonEncode(confirmation['binding']) ==
            jsonEncode(sketchBinding(spec)))
          spec['parameters']['confirmedAnalysis'] = jsonEncode(confirmation);
      }
      final baseline = w.toolId == 'production' && operation == 'analyze'
          ? <String, dynamic>{
              for (final f in w.fields) f['id']: w.params[f['id']],
            }
          : null;
      final toneToken = operation == 'generate' && supplied == null
          ? captureRecolorOverride(w)
          : null;
      Future<Json> price(Json request) async => Map<String, dynamic>.from(
        await widget.api.post('/gallery/quotes', request),
      );
      final order = await reviewGeneration(
        context,
        spec,
        description: w.tool['name'],
        inputAspects: {
          for (final f in files.values)
            if (f.loaded) f.id: f.aspect,
        },
        fixedOutput: w.analysisOutput || w.toolId == 'color-adjust',
        preferredOutput: w.toolId == 'white' && operation == 'generate'
            ? w.params[whitePreferredOutputKey] as Json?
            : null,
        discoverCount:
            spec['toolId'] == 'photo' ||
            !toolChapters.containsKey(spec['toolId']),
        price: price,
      );
      if (order == null || !mounted || !pages.contains(w)) return;
      if (w.toolId == 'production' && w.source != productionSource) return;
      spec = order.spec;
      if (spec['outputSettings'] case final Map output
          when w.toolId == 'white' && operation == 'generate') {
        w.params[whitePreferredOutputKey] = {
          'resolution': output['resolution'],
          'aspectRatio': output['aspectRatio'],
        };
      }
      final q = order.quote;
      w.markEdited();
      pending[w.id] = PendingSubmission(spec, q, files)
        ..overrideToken = toneToken
        ..productionBaseline = baseline;
    }
    final intent = pending[w.id];
    if (intent == null) return;
    if (widget.api.signedIn && intent.jobId == null) {
      var recoverableOnDevice = false;
      if (deviceJournal != null) {
        try {
          final sourceFiles = records(intent.spec['inputs'])
              .map((input) => intent.files[input['inputId']])
              .whereType<WorkImage>();
          await persistDeviceFiles(sourceFiles);
          if (!mounted || !identical(pending[w.id], intent)) return;
          final stored = readDeviceSubmission(w.id);
          if (stored != null && stored['quoteId'] != intent.quote['id']) {
            pending.remove(w.id);
            throw const WorkInputIssue(
              '此工作页已有另一笔待确认的提交，请重新打开页面后继续',
              WorkInputTarget.field, '', '重新打开工作页',
            );
          }
          final checkpoint = WorkspaceSnapshot.capture([w], 0, {}, pending, jobLimit: 0);
          deviceJournal!.saveSubmission(w.id, jsonEncode({
            'quoteId': intent.quote['id'], 'draft': checkpoint.draft,
          }));
          writeDeviceDraft(currentSnapshot(), storeFiles: false);
          recoverableOnDevice = true;
        } on WorkInputIssue {
          rethrow;
        } catch (_) {
          deviceSyncError = '此设备无法暂存本次提交，请等待云端同步完成。';
        }
      }
      if (!mounted || !identical(pending[w.id], intent)) return;
      queueSave();
      if (!recoverableOnDevice) {
        await flushSave();
        if (!mounted || !identical(pending[w.id], intent)) return;
        if (!cloudReady || syncError.isNotEmpty) {
          throw const FormatException('此设备暂存不可用且云端未保存本次提交，请重试同步');
        }
      }
    }
    String id;
    try {
      id = await intent.start(widget.api);
    } on ApiFailure catch (e) {
      if (identical(pending[w.id], intent) &&
          (e.code == 'INVALID_JOB_IMAGE' || intent.jobId == null && [
            'QUOTE_INVALID',
            'QUOTE_POLICY_CHANGED',
            'QUOTE_MISMATCH',
            'INSUFFICIENT_CREDITS',
            'PRICE_UNAVAILABLE',
            'JOB_ATTEMPT_CAPACITY',
            'LOOKBOOK_MASTER_UNAVAILABLE',
            'FOLLOW_UP_UNAVAILABLE',
            'FOLLOW_UP_MISMATCH',
            'FOLLOW_UP_SOURCE_REQUIRED',
          ].contains(e.code))) {
        clearPendingSubmission(w.id);
      }
      rethrow;
    }
    if (!mounted || !identical(pending[w.id], intent)) return;
    setState(() {
      clearPendingSubmission(w.id);
      (jobs[w.id] ??= []).insert(0, {
        'id': id,
        'quoteId': intent.quote['id'],
        'status': 'queued',
        if (intent.queue != null) 'queue': intent.queue,
        'items': [],
        if (records(intent.spec['inputs']).firstOrNull case final input?)
          'before': intent.files[input['inputId']],
        'spec': intent.spec,
        if (intent.productionBaseline != null)
          'productionBaseline': intent.productionBaseline,
        if (intent.overrideToken != null) 'overrideToken': intent.overrideToken,
        'files': intent.files,
        'origin': origin,
      });
    });
    queueSave();
    await refresh(includeJob: intent.spec['followUp']?['jobId']);
  }

  bool routeVisible = true;
  WorkDraft? get visibleEditor =>
      mounted &&
          foreground &&
          routeVisible &&
          widget.visible &&
          activeSection == 0 &&
          pages.isNotEmpty &&
          !pageLoads.containsKey(work)
      ? work
      : null;

  WorkDraft? get pageToPoll {
    final page = visibleEditor;
    if (page == null) return null;
    return (jobs[page.id] ?? const <Json>[]).any(needsPoll) ? page : null;
  }

  bool needsPoll(Json job) =>
      !terminalTaskStates.contains(job['status']) ||
      job['status'] == 'reconciliation_required';

  void syncPolling() {
    final page = pageToPoll;
    if (identical(pollPage, page)) return;
    poll?.cancel();
    pollPage = page;
    if (page == null) return;
    unawaited(refresh());
    poll = Timer.periodic(imageProgressInterval, (_) => refresh());
  }

  // Provider progress is displayed only in its own result card.
  Json editorItem(Json item) => Map.of(item)..remove('generation');

  Future<void> refresh({String? includeJob}) async {
    final page = visibleEditor;
    if (page == null || !polling.add(page)) return;
    try {
      for (final job in List<Json>.of(jobs[page.id] ?? [])) {
        if (visibleEditor != page) return;
        if (job['id'] != includeJob && !needsPoll(job)) continue;
        try {
          final next = Json.from(await widget.api.get('/jobs/${job['id']}'));
          if (visibleEditor != page) return;
          const deep = DeepCollectionEquality();
          if (next.entries.every((e) => deep.equals(e.value, job[e.key])) &&
              job.containsKey('queue') == next.containsKey('queue') &&
              job.containsKey('safeError') == next.containsKey('safeError')) {
            // The elapsed-time label is live even when the provider hasn't sent progress.
            if (records(job['items']).any(
              (i) =>
                  i['status'] == 'executing' &&
                  i['startedAt'] != null &&
                  i['delivery']?['completedAt'] == null &&
                  i['delivery']?['acknowledgedAt'] == null,
            ))
              jobRevision(job).value++;
            continue;
          }

          final before = records(job['items']), after = records(next['items']);
          final editorChanged =
              job['status'] != next['status'] ||
              before.length != after.length ||
              !const IterableEquality(
                DeepCollectionEquality(),
              ).equals(before.map(editorItem), after.map(editorItem));
          job.remove('queue');
          job.remove('safeError');
          job.addAll(next);
          final resetTone =
              job['status'] == 'succeeded' &&
              consumeRecolorOverride(page, job['overrideToken']);
          if (editorChanged || resetTone) {
            setState(() {});
            if (resetTone) queueSave();
          } else {
            jobRevision(job).value++;
          }
        } catch (_) {
          // Retry transient status requests on the next visible poll.
        }
      }
    } finally {
      polling.remove(page);
    }
  }

  Future<void> applySuggestion(Map data) async {
    final opts = (data['suggestions'] as List? ?? [])
        .map(
          (v) => v is Map
              ? (v['text'] ?? v['prompt'] ?? v['label'] ?? v['name'] ?? '')
                    .toString()
              : v.toString(),
        )
        .where((v) => v.trim().isNotEmpty)
        .toList();
    if (opts.isEmpty) throw const FormatException('此分析没有可用建议');
    final v = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('选择设计建议'),
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        children: [
          for (final item in opts)
            StudioListRow(
              child: SimpleDialogOption(
                onPressed: () => Navigator.pop(c, item),
                child: Text(item),
              ),
            ),
        ],
      ),
    );
    if (v != null && mounted)
      setState(() {
        work.params['inputText'] = v;
        work.params['_usedSuggestions'] = <String>{
          ...(work.params['_usedSuggestions'] as List? ?? []).cast<String>(),
          v,
        }.take(120).toList();
        revision++;
      });
  }

  Future<void> result(Json j, Json item) async {
    final before = (j['before'] as WorkImage?)?.file;
    if (item['kind'] == 'analysis') {
      final data =
          item['metadata']?['analysis'] ??
          jsonDecode(
            utf8.decode(
              await widget.api.bytes(
                '/jobs/${j['id']}/items/${item['id']}/content',
              ),
            ),
          );
      if (!mounted) return;
      if (['palette-extract', 'reverse-prompt'].contains(work.toolId)) {
        await showStudioAnalysisResult(
          context,
          widget.api,
          item['label'],
          data,
        );
        return;
      }
      final editable = data is Map
          ? Map<String, dynamic>.from(jsonDecode(jsonEncode(data)))
          : null;
      final productionRecognitionFields = <String>{};
      final productionBaseline = Json.from(j['productionBaseline'] ?? {});
      final accept = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(item['label']),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: editable == null
                  ? SelectableText(data.toString())
                  : AnalysisReview(
                      work.toolId,
                      editable,
                      productionWork: work.toolId == 'production' ? work : null,
                      productionBaseline: productionBaseline,
                      productionFields: productionRecognitionFields,
                    ),
            ),
          ),
          actions: [
            DialogButtons(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('关闭'),
                ),
                if (['sketch', 'production', 'elements'].contains(work.toolId))
                  FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(work.toolId == 'sketch' ? '确认此结构' : '使用识别结果'),
                  ),
              ],
            ),
          ],
        ),
      );
      if (accept == true && mounted) {
        if (work.toolId == 'sketch') {
          final original = sketchBinding(j['spec']);
          if (jsonEncode(original) !=
              jsonEncode(sketchBinding(work.spec('analyze'))))
            throw const FormatException('输入已变化，请重新识别手绘结构');
          if (editable == null ||
              editable.values
                  .whereType<Map>()
                  .expand((v) => v.values)
                  .whereType<String>()
                  .any((v) => v.trim().isEmpty))
            throw const FormatException('请补齐手绘与参考图识别字段');
          work.params['_confirmed'] = {
            'version': 'sketch-confirmation-v2',
            'binding': original,
            'analysis': editable,
          };
        } else if (work.toolId == 'production' && editable != null) {
          final inputs = records(j['spec']?['inputs']);
          final sameBack =
              inputs
                  .where((i) => i['role'] == 'back')
                  .map((i) => i['inputId'])
                  .join(',') ==
              (work.files['back'] ?? []).map((f) => f.id).join(',');
          if (!sameBack || j['before']?.id != work.source?.id)
            throw const FormatException('原款已更换，请重新识别');
          applyProductionFacts(
            work,
            editable,
            productionBaseline,
            catalog!.easePresets,
            acceptedFields: productionRecognitionFields,
          );
        } else if (work.toolId == 'elements' && data is Map) {
          await applySuggestion(data);
        }
        if (mounted) {
          revision++;
          changed();
        }
      }
      return;
    }
    final after = await widget.api.bytes('/gallery/${item['id']}/content');
    if (!mounted) return;
    final next = resultRecommendation, sourcePage = work.id;
    final exportBrightness = work.toolId == 'white'
        ? whiteFrameFor(work).brightness
        : 100;
    bool matchExport = exportBrightness != 100;
    Widget outputPreview() {
      final photo = Image.memory(after, fit: BoxFit.contain);
      return matchExport
          ? ColorFiltered(
              colorFilter: whiteBrightness(exportBrightness),
              child: photo,
            )
          : photo;
    }

    double split = .5;
    String view = before == null ? 'after' : 'split';
    bool removing = false;
    final again = await showImageEditor<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => ImageEditorPanel(
          title: '改款对照',
          child: SizedBox(
            width: 540,
            child: Column(
              children: [
                if (before != null)
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'before', label: Text('原款')),
                      ButtonSegment(value: 'split', label: Text('对比')),
                      ButtonSegment(value: 'after', label: Text('改后')),
                    ],
                    selected: {view},
                    onSelectionChanged: (v) => set(() => view = v.first),
                  ),
                if (exportBrightness != 100)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text('按导出亮度 $exportBrightness% 预览'),
                    value: matchExport,
                    onChanged: (v) => set(() => matchExport = v),
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  height: math.min(MediaQuery.sizeOf(c).height * .42, 420),
                  child: LayoutBuilder(
                    builder: (c, b) => Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(
                          color: _lavender,
                          child: view == 'after' || before == null
                              ? outputPreview()
                              : Image.memory(before.bytes, fit: BoxFit.contain),
                        ),
                        if (view == 'split')
                          ClipRect(
                            clipper: _Wipe(split),
                            child: ColoredBox(
                              color: _lavender,
                              child: outputPreview(),
                            ),
                          ),
                        if (view == 'split')
                          Positioned(
                            left: (b.maxWidth * split).clamp(0, b.maxWidth - 2),
                            top: 0,
                            bottom: 0,
                            width: 2,
                            child: const ColoredBox(color: _ink),
                          ),
                      ],
                    ),
                  ),
                ),
                if (view == 'split')
                  Slider.adaptive(
                    value: split,
                    semanticFormatterCallback: (v) =>
                        '对比分界 ${(v * 100).round()}%',
                    onChanged: (v) => set(() => split = v),
                  ),
                ResultEvidence(j, after),
                ProfessionalReview(work, j, item, () {
                  set(() {});
                  changed();
                }),
                ResultReview(work, item, changed, job: j),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: removing
                  ? null
                  : () async {
                      set(() => removing = true);
                      final removed = await removeGalleryImages(c, widget.api, [
                        item['id'] as String,
                      ]);
                      if (!c.mounted) return;
                      if (removed) {
                        Navigator.pop(c);
                      } else {
                        set(() => removing = false);
                      }
                    },
              child: const Text('移至回收站'),
            ),
            PopupMenuButton<String>(
              enabled: !removing,
              tooltip: '更多图片操作',
              icon: const Icon(Icons.more_horiz),
              onSelected: (value) => Navigator.pop(c, value),
              itemBuilder: (_) => [
                const StudioMenuItem(value: 'other', child: Text('更多用途')),
              ],
            ),
            if (next != null)
              FilledButton(
                onPressed: removing ? null : () => Navigator.pop(c, 'continue'),
                child: Text(next.label),
              ),
          ],
        ),
      ),
    );
    if (!mounted || again == null) return;
    final file = PickedFileData(
      item['label'],
      after,
      item['output']?['mime'] ?? 'image/png',
      galleryId: item['id'],
    );
    if (again == 'other') {
      await chooseResultDestination(() async => file);
    } else if (again == 'continue' && next != null) {
      await applyResultDestination(
        next.destination,
        file,
        sourcePage: sourcePage,
      );
    }
  }

  ResultRecommendation? get resultRecommendation {
    final next = recommendedResultUse(work.toolId);
    return next != null && visibleTool(next.destination.tool) ? next : null;
  }

  @override
  Widget build(BuildContext context) {
    routeVisible = ModalRoute.isCurrentOf(context) ?? true;
    if (pollPage != pageToPoll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) syncPolling();
      });
    }
    if (!widget.visible) return const SizedBox.shrink();
    if (activeSection == Workbench.overviewSection) {
      final available = workspaceLoaded;
      final ordered = available && pages.isNotEmpty
          ? [work, ...pages.reversed.where((p) => p != work)]
          : <WorkDraft>[];
      final drafts = available
          ? <OverviewDraft>[
              for (final p in ordered.where((p) => visibleTool(p.toolId)))
                (
                  editedAt: p.editedAt,
                  id: p.id,
                  title: p.title,
                  toolId: p.toolId,
                  tool: p.tool['name'] as String,
                  preview:
                      p.source?.loaded == true && p.source?.assetKey == null
                      ? p.source!.file.bytes
                      : null,
                ),
            ]
          : savedDrafts.where((d) => visibleTool(d.toolId)).toList();
      drafts.removeWhere((d) => d.editedAt == 0);
      mergeSort(drafts, compare: (a, b) => b.editedAt.compareTo(a.editedAt));
      return WorkspaceOverview(
        drafts: drafts.take(3).toList(),
        signedIn: widget.api.signedIn,
        onRetry: readOverview,
        unavailable:
            !available && (overviewUnavailable || workspaceSyncNotice.isNotEmpty),
        onNew: busy || (directory != null && directory!.defaultTool == null)
            ? null
            : newFromHome,
        onPages: busy ? null : openPages,
        favorites: favorites,
        catalog: catalogData,
        icons: _icons,
        onManage: manageFavorites,
        onContinue: (image) => fromOverview(() => importResult(image)),
        onNavigate: widget.onNavigate,
        api: widget.visible ? widget.api : null,
        onResume: (id) => fromOverview(() async => openDraft(id)),
        onTool: (id) => fromOverview(() => chooseTool(id)),
      );
    }
    if (catalog == null || activeSection == 0 && !workspaceLoaded) {
      return Center(
        child: error.isEmpty
            ? const CircularProgressIndicator.adaptive(
                semanticsLabel: '正在载入工作台',
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('工作页暂时无法载入'),
                  const SizedBox(height: StudioStyle.itemGap),
                  OutlinedButton(
                    onPressed: ensureEditor,
                    child: const Text('重新载入'),
                  ),
                ],
              ),
      );
    }
    if (activeSection == 0 && pages.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('暂无打开的工作页'),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('新建工作页'),
              onPressed: busy
                  ? null
                  : () => run(() async {
                      final id = await pickNewTool(
                        context,
                        catalog!.directoryTools,
                        _icons,
                      );
                      if (id != null && mounted)
                        await chooseTool(id, newPage: true);
                    }),
            ),
            if (workspaceSyncNotice.isNotEmpty)
              TextButton(onPressed: retrySync, child: Text(workspaceSyncNotice)),
          ],
        ),
      );
    }
    if (activeSection == 0 && pageLoads.containsKey(work)) {
      final page = work;
      return Column(
        children: [
          if (openTabs.length > 1 || desktopWebTabs) workspaceTabs(),
          Expanded(
            child: Center(
              child: FutureBuilder<void>(
                future: preparePage(page),
                builder: (context, snapshot) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(page.title),
                    if (snapshot.hasError) ...[
                      Text('工作页图片暂时无法载入：${snapshot.error}'),
                      TextButton(
                        onPressed: () => setState(() => pageLoads[page] = null),
                        child: const Text('重新载入'),
                      ),
                    ] else
                      const CircularProgressIndicator.adaptive(
                        semanticsLabel: '正在载入工作页图片',
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }
    if (activeSection == 0 && !visibleTool(work.toolId)) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(catalog!.tools.isEmpty ? '暂无开放的创作工具' : '当前工具已下架，工作页已保留。'),
            TextButton(onPressed: () => nav(1), child: const Text('查看开放工具')),
          ],
        ),
      );
    }
    final section = activeSection;
    final mac = Theme.of(context).platform == TargetPlatform.macOS;
    SingleActivator keys(LogicalKeyboardKey key) =>
        SingleActivator(key, meta: mac, control: !mac);
    return CallbackShortcuts(
      bindings: {
        if (pages.isNotEmpty) ...{
          keys(LogicalKeyboardKey.keyO): () => run(() async {
            final page = work;
            await preparePage(page);
            if (mounted && page == work) {
              final slot = page.slots.firstOrNull;
              if (slot != null) await add(slot['id'], slot['multiple'] == true);
            }
          }),
          keys(LogicalKeyboardKey.keyS): () => run(() async {
            if (!widget.api.signedIn) throw const FormatException('请先登录以同步工作页');
            queueSave();
            await flushSave();
          }),
          keys(LogicalKeyboardKey.keyN): () =>
              run(() => chooseTool(work.toolId, newPage: true)),
        },
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, c) {
            final mobile = c.maxWidth < 720;
            return Column(
              children: [
                if (!mobile && section == 0) workspaceTabs(),
                Expanded(
                  child: SingleChildScrollView(
                    controller: scroll,
                    padding: EdgeInsets.symmetric(
                      horizontal: StudioStyle.pageGutter(context),
                      vertical: mobile ? 12 : 24,
                    ),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1350),
                        child: section == 1
                            ? catalogView()
                            : editor(mobile, c.maxWidth),
                      ),
                    ),
                  ),
                ),
                if (mobile &&
                    section == 0 &&
                    !['elements', 'production'].contains(work.toolId))
                  Material(
                    color: StudioStyle.surface,
                    elevation: 3,
                    shadowColor: Theme.of(
                      context,
                    ).colorScheme.shadow.withValues(alpha: .24),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: execution(docked: true),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  void changed() {
    if (!mounted) return;
    work.markEdited();
    setState(() {});
    queueSave();
  }

  WorkInputNavigation? inputNavigation;
  WorkInputNavigation get inputLinks => inputNavigation!;

  final resultAnchor = GlobalKey();

  Widget chapter(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: StudioStyle.sectionTitle(context)),
          ),
          for (final child in children)
            Padding(padding: const EdgeInsets.only(top: 12), child: child),
        ],
      ),
    ),
  );

  Widget button(
    String label,
    IconData icon,
    VoidCallback? action, {
    ButtonStyle? style,
  }) => OutlinedButton.icon(
    style: style,
    onPressed: action,
    icon: Icon(icon, size: 17),
    label: Text(label),
  );

  void setMode(String value, {String? redesignMethod}) {
    if (['revision', 'knit'].contains(work.toolId)) {
      work.selectRedesignMode(catalog!, value, method: redesignMethod);
    } else {
      work.mode = value;
    }
    work.recipe = null;
    if (work.toolId == 'outfit' && value == 'outfit')
      work.params['targets'] = '${work.params['targets'] ?? ''}'
          .split(',')
          .first;
    revision++;
    changed();
  }

  Future<void> useVersion(String itemId, {PickedFileData? loaded}) async {
    final w = work;
    final lineage = (jobs[w.id] ?? <Json>[]).where(
      (j) => records(j['items']).any(
        (i) =>
            i['id'] == itemId &&
            i['kind'] == 'image' &&
            !galleryImageRemoved(i),
      ),
    );
    if (lineage.isEmpty) throw const FormatException('此版本不在当前工作页');
    final bytes =
        loaded?.bytes ?? await widget.api.bytes('/gallery/$itemId/content');
    final item = records(
      lineage.first['items'],
    ).firstWhere((i) => i['id'] == itemId);
    final source = await WorkImage.read(
      PickedFileData(
        item['label'] ?? '改款版本',
        bytes,
        lookupMimeType('output', headerBytes: bytes) ?? 'image/png',
        galleryId: itemId,
      ),
      id: itemId,
    );
    if (!mounted || w != work) return;
    w.original ??= w.source;
    w.files[w.primaryRole] = [source];
    w.selections = [];
    w.params['_version'] =
        item['metadata']?['version'] ??
        ((lineage.first['spec']?['parameters']?['baseVersion'] ?? 0) + 1);
    w.params['anchorMode'] = '当前版本';
    changed();
  }

  List<ToolChapter> chaptersFor(WorkDraft draft) {
    if (['region', 'local-redesign'].contains(draft.toolId) &&
        draft.params.containsKey('creativePrompt')) {
      return const [
        (title: '修改要求', fields: ['creativePrompt']),
        (title: '部位与保留要求', fields: ['category', 'parts', 'brand', 'preserve']),
      ];
    }
    if (draft.toolId == 'angle-display') {
      return [
        (title: '拍摄清单', fields: ['angles']),
        (
          title: '摄影背景与补充要求',
          fields: [
            if (draft.params.containsKey('background')) 'background',
            'creativePrompt',
          ],
        ),
      ];
    }
    final builtIn = toolChapters[draft.toolId];
    if (builtIn != null) return builtIn;
    final groups = <String, List<String>>{};
    for (final field in draft.fields) {
      final title = field['group'] as String? ?? '创作设置';
      groups.putIfAbsent(title, () => []).add(field['id'] as String);
    }
    return [
      for (final group in groups.entries)
        (title: group.key, fields: group.value),
    ];
  }

  Future<void> applyDesignResource(WorkDraft draft, ResourceKind kind) async {
    if (!widget.api.signedIn &&
        !await (widget.api.onLoginRequired?.call() ?? Future.value(false)))
      return;
    if (!mounted || !pages.contains(draft)) return;
    if (draft.toolId == 'inspiration' && kind == ResourceKind.genes) {
      final picked = await showDialog<({ResourceRow? gene})>(
        context: context,
        builder: (_) => ResourceLibrary.genePicker(
          api: widget.api,
          selectedGeneId: draft.params['_geneResourceId'] as String?,
          selectedGeneName: draft.params['geneName'] as String? ?? '',
        ),
      );
      if (!mounted || picked == null || !pages.contains(draft)) return;
      clearInspirationGene(draft);
      final item = picked.gene;
      if (item != null) {
        final fields = Json.from(item['fields'] as Map);
        draft.params.addAll(fields);
        draft.params['geneName'] = item['name'];
        draft.params['_geneResourceId'] = item['id'];
        final preferences = Json.from(item['locks'] ?? {});
        final lockable = List<String>.from(
          draft.fields.firstWhere((f) => f['id'] == 'geneLocks')['options'],
        );
        draft.params['geneLocks'] = [
          for (final field in draft.fields)
            if (lockable.contains(field['label']) &&
                fields.containsKey(field['id']) &&
                preferences[field['id']] != false)
              field['label'],
        ].join(',');
      }
    } else {
      final item = await Navigator.of(context).push<ResourceRow>(
        MaterialPageRoute(
          builder: (_) =>
              ResourceLibrary(api: widget.api, kind: kind, picking: true),
        ),
      );
      if (!mounted || item == null || !pages.contains(draft)) return;
      final fields = Json.from(item['fields'] as Map);
      final supported = draft.fields.map((field) => field['id']).toSet();
      draft.params.addEntries(
        fields.entries.where((e) => supported.contains(e.key)),
      );
      if (kind == ResourceKind.genes) {
        final details = [
          if ((fields['dna'] ?? '').toString().isNotEmpty) fields['dna'],
          for (final entry in const {
            'collar': '领型',
            'pockets': '口袋',
            'trims': '辅料',
            'craft': '工艺语言',
          }.entries)
            if (fields.containsKey(entry.key))
              '${entry.value}：${fields[entry.key]}',
        ];
        if (details.isNotEmpty)
          draft.params['dna'] = details
              .join('\n')
              .characters
              .take(2000)
              .toString();
      }
    }
    revision++;
    changed();
  }

  void clearInspirationGene(WorkDraft w) {
    w.params.remove('_geneResourceId');
    for (final field in w.fields) {
      if (!const {
        'locks',
        'strength',
        'developmentAxis',
        'creativePrompt',
      }.contains(field['id'])) {
        w.params[field['id']] = field['defaultValue'];
      }
    }
  }

  Widget inspirationControls(WorkDraft w) {
    final directions = Map<String, String>.from(w.tool['promptPresets'] as Map);
    final gene = (w.params['geneName'] ?? '').toString();
    final locks = (w.params['locks'] ?? '').toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        chapter('创作方向', [
          Wrap(
            spacing: StudioStyle.itemGap,
            runSpacing: StudioStyle.itemGap,
            children: [
              for (final entry in directions.entries)
                ChoiceChip(
                  label: Text(entry.key),
                  selected: w.params['creativePrompt'] == entry.value,
                  onSelected: busy
                      ? null
                      : (selected) {
                          w.params['creativePrompt'] = selected
                              ? entry.value
                              : '';
                          revision++;
                          changed();
                        },
                ),
            ],
          ),
          if (w.params.containsKey('developmentAxis'))
            parameter('developmentAxis'),
          parameter('creativePrompt'),
        ]),
        chapter('原款结构保留', [
          Wrap(
            spacing: StudioStyle.itemGap,
            runSpacing: StudioStyle.itemGap,
            children: [
              for (final label in List<String>.from(
                w.fields.firstWhere((f) => f['id'] == 'locks')['options'],
              ))
                FilterChip(
                  label: Text(label),
                  selected: locks.split(',').contains(label),
                  onSelected: busy
                      ? null
                      : (on) {
                          final current = locks
                              .split(',')
                              .where((s) => s.isNotEmpty)
                              .toSet();
                          if (on) {
                            current.add(label);
                          } else {
                            current.remove(label);
                          }
                          w.params['locks'] = current.join(',');
                          changed();
                        },
                ),
            ],
          ),
          if (locks.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    '已锁定 ${locks.split(',').length} 项',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () {
                          w.params['locks'] = '';
                          revision++;
                          changed();
                        },
                  child: const Text('清空'),
                ),
              ],
            ),
            Text(
              "保留强度 · ${(w.params['strength'] as num).round()}%",
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Slider.adaptive(
              min: 50,
              max: 100,
              divisions: 50,
              value: (w.params['strength'] as num).toDouble(),
              onChanged: busy
                  ? null
                  : (value) {
                      w.params['strength'] = value.round();
                      changed();
                    },
            ),
          ] else
            const Text('当前可自由调整原款结构'),
        ]),
        chapter('品牌 / 系列基因', [
          StudioListRow(
            child: ListTile(
              leading: const Icon(Icons.layers_outlined),
              title: Text(gene.isEmpty ? '无' : gene),
              trailing: const Icon(Icons.expand_more),
              onTap: busy
                  ? null
                  : () => applyDesignResource(w, ResourceKind.genes),
            ),
          ),
        ]),
      ],
    );
  }

  Widget seriesBriefTemplates(WorkDraft draft, Map presets) {
    final entries = presets.entries.where((entry) => entry.value is Map);
    final selected = entries
        .where(
          (entry) => (entry.value as Map).entries.every(
            (field) => draft.params[field.key] == field.value,
          ),
        )
        .firstOrNull;
    return StudioSelect<String>.field(
      key: ValueKey((draft.id, revision, 'briefTemplates')),
      initialValue: selected?.key as String? ?? '',
      decoration: const InputDecoration(labelText: 'Brief 模板'),
      items: [
        const DropdownMenuItem(
          value: '',
          enabled: false,
          child: Text('手动填写或选择模板'),
        ),
        for (final name in presets.keys.cast<String>())
          DropdownMenuItem(value: name, child: Text(name)),
        const DropdownMenuItem(value: 'clear', child: Text('清空设计 Brief')),
      ],
      onChanged: (name) {
        if (name == null || name.isEmpty) return;
        if (name == 'clear') {
          for (final f in draft.fields.where((f) => f['group'] == '设计 Brief')) {
            draft.params[f['id']] = f['type'] == 'select' ? '未指定' : '';
          }
        } else {
          draft.params.addAll(Json.from(presets[name] as Map));
        }
        revision++;
        changed();
      },
    );
  }

  bool chapterAlwaysOpen(WorkDraft draft, ToolChapter group) =>
      draft.toolId != 'swatch' && group.title == chaptersFor(draft).first.title;

  Widget fieldChapter(WorkDraft draft, ToolChapter group, List<Widget> fields) {
    if (chapterAlwaysOpen(draft, group)) {
      return chapter(group.title, fields);
    }
    if (draft.toolId == 'swatch' && group.title == '探索偏好') {
      final specs = records(
        draft.tool['fields'],
      ).where((f) => group.fields.contains(f['id']));
      final overrides = specs
          .where(
            (f) =>
                draft.showField(f['id']) &&
                draft.params[f['id']] != f['defaultValue'],
          )
          .toList();
      return OptionSection(
        key: ValueKey('exploration:${draft.id}'),
        controller: inputLinks.chapter(group.title),
        title: group.title,
        summary: explorationSummary(draft, overrides),
        childSpacing: StudioStyle.groupGap,
        children: [
          ...fields,
          if (overrides.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: busy || pending.containsKey(draft.id)
                    ? null
                    : () {
                        for (final f in specs) {
                          draft.params[f['id']] = f['defaultValue'];
                        }
                        revision++;
                        changed();
                      },
                child: const Text('恢复默认偏好'),
              ),
            ),
        ],
      );
    }
    final defaults = <String>[], edits = <String>[];
    for (final spec in draft.fields.where(
      (f) => group.fields.contains(f['id']),
    )) {
      final value = draft.params[spec['id']];
      if (value == null || value.toString().trim().isEmpty) continue;
      final values = value.toString() == spec['defaultValue']?.toString()
          ? defaults
          : edits;
      values.add(switch (value) {
        bool enabled => '${spec['label']}${enabled ? '开' : '关'}',
        num quantity => '${spec['label']} $quantity',
        _ => value.toString().replaceAll('\n', ' '),
      });
    }
    if (draft.toolId == 'tryon' && group.fields.contains('swatchSize')) {
      final measurement = fabricMeasurement(draft.params['swatchMeasurement']);
      if (measurement != null &&
          measurement['imageId'] == draft.files['swatch']?.firstOrNull?.id) {
        final width = double.tryParse('${measurement['widthCm']}');
        final height = double.tryParse('${measurement['heightCm']}');
        defaults.clear();
        edits
          ..clear()
          ..add(
            width != null && width > 0 && height != null && height > 0
                ? '实测 ${cm(width)} × ${cm(height)} cm'
                : '待填写实测长宽',
          );
      }
    }
    return OptionSection(
      key: ValueKey('settings:${draft.id}:${group.title}'),
      controller: inputLinks.chapter(group.title),
      title: group.title,
      summary:
          group.title == '设计 Brief' &&
              edits.isEmpty &&
              draft.tool['briefPresets'] is Map
          ? '${(draft.tool['briefPresets'] as Map).length} 套模板 · 可自行填写'
          : [...edits, ...defaults].take(2).join(' · '),
      children: [
        for (final field in fields)
          Padding(padding: const EdgeInsets.only(top: 12), child: field),
      ],
    );
  }

  Widget keepDetailsCard(WorkDraft page) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: StudioPanel(
      child: ListTile(
        title: const Text('主方案保留要求'),
        subtitle: Text(
          (page.params['_keepDetails'] as String).isEmpty
              ? '添加需要保留的领型、门襟等细节'
              : page.params['_keepDetails'],
        ),
        trailing: const Icon(Icons.edit_outlined),
        onTap: () async {
          final result = await collectFields(context, '编辑保留要求', [
            InputSpec(
              'keep',
              '需要保留的细节',
              initial: page.params['_keepDetails'],
              optional: true,
              multiline: true,
            ),
          ]);
          if (result == null || !mounted) return;
          final text = result['keep']!.trim();
          if (text.length > 600) {
            announce(context, '保留要求最多 600 字');
            return;
          }
          setState(() {
            page.params['_keepDetails'] = text;
            page.markEdited();
            revision++;
          });
          queueSave();
        },
      ),
    ),
  );

  Widget editor(bool mobile, double width) {
    final w = work, tool = w.toolId;
    final desktopColumns = desktopWebTabs && width >= 930;
    if (inputNavigation?.draftId != w.id) {
      final previous = inputNavigation;
      inputNavigation = WorkInputNavigation(w.id);
      if (previous != null)
        WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
    final annotate = tool == 'region' || tool == 'local-redesign';
    final integratedLocal = annotate && w.params.containsKey('creativePrompt');
    final canvasTool = tool == 'elements' || annotate;
    final modes = records(w.tool['modes']);
    final locked = yarnLocked(w);
    final fitting =
        w.isModelFitting &&
        w.params.containsKey('bodyShape') &&
        w.params.containsKey('modelMode');
    final controlsFirst = w.usesSketchGarment || tool == 'single-design';
    final optionInputs = {
      if (tool == 'scene-swap') 'scene': 'background',
      if (tool == 'pattern-transfer') 'style': 'styleReference',
    };
    final fittingExtras = fitting
        ? w.slots
              .where(
                (slot) =>
                    ['bottom', 'shoes', 'accessories'].contains(slot['id']),
              )
              .toList()
        : <Json>[];
    final singleSlots = w.slots.where(
      (slot) =>
          slot['multiple'] != true &&
          !optionInputs.containsValue(slot['id']) &&
          (!fitting || slot['id'] == w.primaryRole) &&
          !(w.usesSketchGarment &&
              slot['id'] == 'model' &&
              w.params['presentation'] == '白底成衣 · 正面' &&
              (w.files['model'] ?? []).isEmpty) &&
          (slot['id'] != 'garmentDetail' ||
              (w.files['garmentDetail'] ?? []).isNotEmpty),
    );
    final localExtras = annotate
        ? singleSlots.where((s) => s['id'] != w.primaryRole).toList()
        : <Json>[];
    final regionRows = RegionRequirementsInput(
      work: w,
      onEdit: busy || w.source == null
          ? null
          : (int? index) => run(() => draw(index)),
    );
    final inputDetails = <Widget>[
      if (annotate && !integratedLocal && width < 930) regionRows,
      if (tool == 'knit' && w.slots.any((s) => s['id'] == 'materialImage'))
        const Text('款式图和材质图至少上传一张。'),
      if (tool == 'swatch' && locked) ...[
        const Text('当前纱线批次已锁定。补齐与追加会沿用同批纱线和规格。'),
        WorkbenchActions(
          children: [
            button(
              '更换纱线，重新开始',
              Icons.restart_alt,
              busy
                  ? null
                  : () {
                      w.files.remove('yarns');
                      changed();
                    },
            ),
          ],
        ),
      ],
    ];
    final multipleSlots = w.slots.where(
      (s) =>
          s['multiple'] == true &&
          !fitting &&
          !(tool == 'pose-variants' && s['id'] == 'poseReference') &&
          ![
            'detailReferences',
            'elementReferenceImage',
            'partReferences',
          ].contains(s['id']),
    );
    final hasDetails = w.slots.any((s) => s['id'] == 'detailReferences');
    List<Widget> sketchRecognition() => [
      button(
        '分析当前图片',
        Icons.document_scanner_outlined,
        busy || activeJob(w) ? null : () => run(() => quote('analyze')),
      ),
      for (final job
          in (jobs[w.id] ?? <Json>[])
              .where(
                (job) =>
                    job['spec']?['operation'] == 'analyze' &&
                    job['status'] == 'succeeded' &&
                    sameSketch(w, job),
              )
              .take(1))
        if (records(job['items']).isNotEmpty)
          button(
            w.usesSketchGarment && sketchConfirmed(w)
                ? '已确认结构 · 查看'
                : '查看并确认识别',
            Icons.fact_check_outlined,
            () => run(() => result(job, records(job['items']).first)),
          ),
    ];
    final inputs = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (w.slots.isNotEmpty)
          Semantics(
            header: true,
            child: Text(
              toolInputs[tool] ?? '创作素材',
              style: StudioStyle.sectionTitle(context),
            ),
          ),
        const SizedBox(height: 12),
        if (singleSlots.isNotEmpty)
          StudioPanel(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Column(
              spacing: StudioStyle.itemGap,
              children: [
                for (final slot in singleSlots.where(
                  (s) => !annotate || s['id'] == w.primaryRole,
                ))
                  if (w.usesSketchGarment) ...[
                    SketchPasteSlot(
                      role: slot['id'],
                      child: compactSlot(w, slot),
                    ),
                    if (slot['id'] == 'sketch' && w.source != null)
                      OptionSection(
                        controller: inputLinks.chapter('结构与尺寸'),
                        title: '结构与尺寸',
                        summary: w.params['sketchView'].toString(),
                        childSpacing: StudioStyle.itemGap,
                        children: [
                          for (final id in [
                            'sketchView',
                            'garmentLength',
                            'garmentChest',
                            'garmentShoulder',
                            'garmentWaist',
                            'garmentSleeve',
                            'garmentHem',
                          ])
                            parameter(id),
                          if ((w.files['reference'] ?? []).isNotEmpty) ...[
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('生成前自动识别结构与面料'),
                              value: w.params['analyzeStructure'] == true,
                              onChanged: busy
                                  ? null
                                  : (v) {
                                      w.params['analyzeStructure'] = v;
                                      changed();
                                    },
                            ),
                            if (!desktopColumns) ...sketchRecognition(),
                          ],
                        ],
                      ),
                    if (slot['id'] == 'reference' &&
                        (w.files['reference'] ?? []).isNotEmpty)
                      OptionSection(
                        controller: inputLinks.chapter('面料参考设置'),
                        title: '面料参考设置',
                        summary:
                            '材质：${w.params['materialSource']} · 花纹：${w.params['patternSource']} · 配色：${w.params['colorSource'] == '自定义' ? w.params['colorDetail'] : w.params['colorSource']}',
                        childSpacing: StudioStyle.itemGap,
                        children: [
                          for (final id in [
                            'referenceSubject',
                            'materialSource',
                            'materialStrength',
                            'materialDetail',
                            'patternSource',
                            'patternStrength',
                            'patternScale',
                            'patternDetail',
                            'colorSource',
                            'colorStrength',
                            'colorDetail',
                          ])
                            if (w.showField(id)) parameter(id),
                        ],
                      ),
                  ] else
                    compactSlot(w, slot),
                if (tool == 'revision' &&
                    w.usesGarmentReferences &&
                    (w.files['styleImage'] ?? []).isEmpty &&
                    (w.files['materialImage'] ?? []).isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text('参考版型和参考面料至少添加一张。'),
                  ),
                if (canvasTool && !annotate && w.source != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: busy ? null : () => run(draw),
                      icon: const Icon(Icons.crop_free, size: 18),
                      label: const Text('框选部位'),
                    ),
                  ),
                if (tool == 'recolor')
                  if (w.swatch case final WorkImage swatch)
                    ListTile(
                      title: const Text('参考色样'),
                      leading: Image.memory(
                        swatch.file.bytes,
                        width: 48 * StudioStyle.thumbnailAspect,
                        height: 48,
                        fit: StudioStyle.thumbnailFit,
                      ),
                      onTap: () => previewWorkImage(
                        context,
                        swatch,
                        onRemove: busy
                            ? null
                            : () {
                                w.swatch = null;
                                changed();
                              },
                      ),
                    ),
              ],
            ),
          ),
        if (fittingExtras.isNotEmpty) ...[
          const SizedBox(height: StudioStyle.itemGap),
          OptionSection(
            key: ValueKey('fitting-extras-${w.id}'),
            title: '添加搭配',
            summary: [
              for (final slot in fittingExtras)
                if (w.files[slot['id']]?.isNotEmpty == true)
                  "${slot['label']} ${w.files[slot['id']]!.length}",
            ].join(' · '),
            childSpacing: StudioStyle.itemGap,
            children: [
              for (final slot in fittingExtras)
                if (slot['multiple'] == true)
                  multipleInput(slot)
                else
                  compactSlot(w, slot),
            ],
          ),
        ],
        if (singleSlots.isNotEmpty && (multipleSlots.isNotEmpty || hasDetails))
          const SizedBox(height: StudioStyle.itemGap),
        for (final slot in multipleSlots)
          multipleInput(slot, locked: slot['id'] == 'yarns' && locked),
        if (hasDetails) annotationInput('detailReferences'),
        if (w.source != null &&
            [
              'print-placement',
              'relight',
              'outpaint',
              'color-adjust',
            ].contains(tool))
          Padding(
            padding: const EdgeInsets.only(top: StudioStyle.groupGap),
            child: StudioComposition(w, changed),
          ),
        if (inputDetails.isNotEmpty) ...[
          if (multipleSlots.isEmpty && !hasDetails && singleSlots.isNotEmpty)
            const SizedBox(height: StudioStyle.groupGap),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: StudioStyle.groupGap,
            children: inputDetails,
          ),
        ],
      ],
    );
    Widget elementControls({
      Widget Function(Widget editor, Widget submission, Widget assistant)?
      arrange,
    }) => ElementsStudioControls(
      work: w,
      jobs: jobs[w.id] ?? [],
      busy: busy || activeJob(w),
      changed: changed,
      submit: (op) => run(() => quote(op)),
      primaryControls: (submit) => execution(submitAction: submit),
      arrange: arrange,
      useVersion: useVersion,
      pickReference: pickSlotImage,
      referenceAnnotationKey: inputLinks.elements,
      instructionFocus: inputLinks.field('inputText'),
      addReferencesFromDevice: () => add('elementReferenceImage', true),
      addReferencesFromCloud: () => addCloud('elementReferenceImage', true),
      dropReferences: (files) =>
          receiveDrop(files, 'elementReferenceImage', true),
      previewVersion: result,
    );

    Widget controls({Widget? elementEditor}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tool == 'inspiration') inspirationControls(w),
        if (tool == 'single-design') ...[
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'text', label: Text('文字生成')),
              ButtonSegment(value: 'sketch', label: Text('草图生成')),
            ],
            selected: {w.usesSingleDesignSketch ? 'sketch' : 'text'},
            onSelectionChanged: busy || pending.containsKey(w.id)
                ? null
                : (values) {
                    FocusScope.of(context).unfocus();
                    w.selectSingleDesignSource(values.single);
                    changed();
                  },
          ),
          const SizedBox(height: StudioStyle.itemGap),
          if (w.usesSingleDesignSketch)
            chapter('手绘草图', [
              if (w.slots.isNotEmpty)
                compactSlot(w, {
                  ...w.slots.first,
                  'label': w.source == null ? '导入已有草图' : '当前草图',
                }),
              WorkbenchActions(
                children: [
                  button(
                    w.source == null ? '绘制草图' : '编辑草图',
                    Icons.draw_outlined,
                    busy
                        ? null
                        : () => run(() async {
                            if (await editSingleSketch(
                                  context,
                                  w,
                                  pickImage,
                                  pickImages: () async {
                                    final files = await openFiles(
                                      acceptedTypeGroups: [imageGroup],
                                    );
                                    return [
                                      for (final file in files)
                                        await readFile(file),
                                    ];
                                  },
                                ) &&
                                mounted &&
                                work == w)
                              changed();
                          }),
                  ),
                ],
              ),
              TextFormField(
                key: ValueKey((w.id, 'single-design-sketch-prompt')),
                initialValue: w.singleDesignSketchPrompt,
                enabled: !busy,
                minLines: 3,
                maxLines: 8,
                maxLength: records(w.tool['fields'])
                    .firstWhere((f) => f['id'] == 'creativePrompt')['maxLength'] as int?,
                decoration: const InputDecoration(
                  labelText: '草图补充要求（选填）',
                  hintText: '例如用米白亚麻，领口改成浅 V 领',
                ),
                onChanged: (value) {
                  w.singleDesignSketchPrompt = value;
                  changed();
                },
              ),
            ])
          else
            SingleDesignControls(
              key: ValueKey(w.id),
              work: w,
              api: widget.api,
              changed: changed,
              categoryFocus: inputLinks.field('category'),
              descriptionFocus: inputLinks.field('creativePrompt'),
            ),
          const SizedBox(height: StudioStyle.groupGap),
        ],
        if (annotate && !integratedLocal && width >= 930) regionRows,
        if (w.usesSketchGarment) ...[
          parameter('presentation'),
          const SizedBox(height: StudioStyle.itemGap),
          SketchGarmentControls(
            advancedController: inputLinks.chapter('配色与创作要求'),
            key: ValueKey(w.id),
            work: w,
            changed: changed,
            promptFocus: inputLinks.field('creativePrompt'),
            busy: busy,
          ),
          const SizedBox(height: StudioStyle.groupGap),
        ],
        if ((modes.length > 1 ||
                toolChapters.containsKey(tool) && modes.isNotEmpty) &&
            tool != 'outfit' &&
            tool != 'recolor' &&
            tool != 'single-design' &&
            !w.usesSketchGarment)
          chapter(
            tool == 'production'
                ? '单据类型'
                : tool == 'outfit'
                ? '搭配模式'
                : tool == 'look'
                ? '拍摄模式'
                : toolChapters.containsKey(tool)
                ? '选择改款方向'
                : '创作模式',
            [
              WorkbenchActions(
                minWidth: 133,
                children: [
                  for (final m in modes)
                    ChoiceChip(
                      label: Text(m['label']),
                      selected: w.mode == m['id'],
                      onSelected:
                          busy ||
                              (['revision', 'knit'].contains(tool) &&
                                  pending.containsKey(w.id))
                          ? null
                          : (_) => setMode(m['id']),
                    ),
                ],
              ),
              if (['revision', 'knit'].contains(tool) &&
                  catalog!.hasBothRedesignTools &&
                  w.usesRedesignMethod) ...[
                const SizedBox(height: StudioStyle.groupGap),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'revision', label: Text('全品类')),
                    ButtonSegment(value: 'knit', label: Text('毛织')),
                  ],
                  selected: {w.toolId},
                  onSelectionChanged: busy || pending.containsKey(w.id)
                      ? null
                      : (values) =>
                            setMode(w.mode, redesignMethod: values.single),
                ),
              ],
            ],
          ),
        if (tool == 'elements') ...[
          if (w.source?.assetKey != null && w.recipe != null)
            chapter('修改方案', [
              WorkbenchActions(
                children: [
                  for (final e in catalog!.recipes.entries.where(
                    (e) => e.value['tool'] == 'elements',
                  ))
                    ChoiceChip(
                      label: Text(e.value['name']),
                      selected: w.recipe == e.key,
                      onSelected: busy
                          ? null
                          : (_) => run(() async {
                              await w.applyRecipe(e.key, e.value);
                              changed();
                            }),
                    ),
                ],
              ),
            ]),
          StudioPanel(child: elementEditor ?? elementControls()),
        ],
        if (tool == 'recolor')
          StudioPanel(
            child: RecolorStudioControls(
              jobs: jobs[w.id] ?? [],
              previewVersion: result,
              work: w,
              catalog: catalog!,
              changed: changed,
              onMode: setMode,
              rulesFocus: inputLinks.field('colorRules'),
              pickColorSample: pickSlotImage,
            ),
          ),
        if (['look', 'recolor', 'elements'].contains(tool))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: PersonalPresets(w, pages, () {
              revision++;
              changed();
            }, prepareOwner: preparePage),
          ),
        if (tool == 'swatch')
          chapter('打样方式', [
            FabricControls(
              w,
              changed,
              enabled: !busy && !pending.containsKey(w.id),
            ),
          ]),
        if (tool == 'pose-variants')
          chapter('动作来源', [
            WorkbenchActions(
              maxColumns: 2,
              children: [
                for (final (source, label) in [
                  ('reference', '参考姿势'),
                  ('text', '动作描述'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: w.usesTextPose == (source == 'text'),
                    onSelected: busy ? null : (_) {
                      w.params['_poseRequestSource'] = source;
                      changed();
                    },
                  ),
              ],
            ),
            if (w.usesTextPose)
              parameter('creativePrompt')
            else ...[
              Text(
                w.hasPoseReference
                    ? '以选中的参考为准，沿用原片模特、服装和拍摄环境。'
                    : '可上传姿势图或从姿势库选择。留空时自动安排动作。',
              ),
              for (final slot in w.slots.where((s) => s['id'] == 'poseReference'))
                multipleInput(slot),
              posePicker(w),
            ],
          ]),
        for (final group in chaptersFor(w))
          if (!const {'single-design', 'inspiration', 'pose-variants'}.contains(tool) &&
              !w.usesSketchGarment &&
              group.fields.any((id) => w.showField(id)))
            fieldChapter(w, group, [
              if (group.title == '设计 Brief' &&
                  w.tool['briefPresets'] is Map) ...[
                seriesBriefTemplates(w, w.tool['briefPresets'] as Map),
                Wrap(
                  spacing: StudioStyle.itemGap,
                  children: [
                    TextButton.icon(
                      onPressed: () =>
                          applyDesignResource(w, ResourceKind.briefs),
                      icon: const Icon(Icons.assignment_outlined),
                      label: const Text('我的 Brief'),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          applyDesignResource(w, ResourceKind.genes),
                      icon: const Icon(Icons.layers_outlined),
                      label: const Text('系列基因库'),
                    ),
                  ],
                ),
              ],
              if (tool == 'tryon' && group.title == '花型与面料表现')
                FabricBrief(
                  w.params,
                  w.files['swatch']?.firstOrNull,
                  w.source,
                  selectedArea(
                    w.params['_crop:swatch:${w.files['swatch']?.firstOrNull?.id}'],
                  ),
                ),
              if (tool == 'white' && group.title == '立体重塑与背景')
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: busy
                        ? null
                        : () => run(() async {
                            if (await manageWhitePreset(
                                  context,
                                  widget.api,
                                  w,
                                ) &&
                                mounted &&
                                work == w) {
                              changed();
                            }
                          }),
                    icon: const Icon(Icons.bookmark_outline),
                    label: const Text('常用商品图设置'),
                  ),
                ),
              if (tool == 'tryon' &&
                  group.title == '小样尺寸与取样' &&
                  w.files['swatch']?.firstOrNull != null)
                SwatchCalibration(
                  w,
                  changed,
                  () =>
                      run(() => crop(w.files['swatch']!.first, 'swatchBounds')),
                  widthFocus: inputLinks.field('widthCm'),
                  heightFocus: inputLinks.field('heightCm'),
                ),
              if (tool == 'look' &&
                      group.title == '人物与姿态' &&
                      w.mode == 'single' ||
                  w.tool['poseLibrary'] == true &&
                      (fitting
                          ? group.title == '姿势与拍摄'
                          : group.title == chaptersFor(w).first.title))
                posePicker(w),
              for (final id in group.fields)
                if (w.showField(id) &&
                    !(tool == 'tryon' &&
                        id == 'swatchSize' &&
                        w.params['swatchMeasurement']?['imageId'] != null &&
                        w.params['swatchMeasurement']?['imageId'] ==
                            w.files['swatch']?.firstOrNull?.id))
                  ...[
                    parameter(id),
                    if (optionInputs[id] case final String role)
                      for (final slot in w.slots.where((s) => s['id'] == role))
                        compactSlot(w, slot),
                  ],
              if (fitting && group.fields.contains('modelMode'))
                for (final slot in w.slots.where(
                  (slot) => slot['id'] == 'model',
                ))
                  compactSlot(w, slot),
              if (integratedLocal &&
                  group.fields.contains('creativePrompt')) ...[
                Text(switch ((w.files['mask']?.isNotEmpty ?? false, w.selections.isNotEmpty)) {
                  (true, true) => '本次以蒙版白区为修改范围，框选说明仅在白区内生效。',
                  (true, false) => '本次只修改蒙版白区，其他区域保持原样。',
                  (false, true) => '本次只修改 ${w.selections.length} 个框选区域。',
                  (false, false) => '可框选区域、添加蒙版，或在部位选项中指定修改范围。',
                }),
                regionRows,
                if (w.slots.any((s) => s['id'] == 'partReferences'))
                  annotationInput('partReferences'),
                if (localExtras.isNotEmpty)
                  OptionSection(
                    key: ValueKey('local-references-${w.id}'),
                    title: '蒙版与整体参考',
                    summary: localExtras
                        .where((s) => w.files[s['id']]?.isNotEmpty == true)
                        .map((s) => s['label'])
                        .join(' · '),
                    childSpacing: StudioStyle.itemGap,
                    children: [
                      for (final slot in localExtras) compactSlot(w, slot),
                    ],
                  ),
              ],
              if (tool == 'sketch' && group.title == '识别与确认') ...[
                Text(
                  sketchConfirmed(w)
                      ? '已确认当前输入的结构识别，可在生成时复用。'
                      : '直接生成会识别两张输入图。也可先分析，核对并修改识别结果。',
                ),
                if (!desktopColumns)
                  WorkbenchActions(children: sketchRecognition()),
              ],
            ]),
        if (tool == 'batch-tryon')
          Padding(
            padding: const EdgeInsets.only(bottom: StudioStyle.groupGap),
            child: BatchPairReview(w, onChanged: changed),
          ),
        if (tool == 'outfit' &&
            w.source != null &&
            catalog!.tools.any((t) => t['id'] == 'series-design'))
          Padding(
            padding: const EdgeInsets.only(bottom: StudioStyle.groupGap),
            child: button(
              '用这件单品做系列设计',
              Icons.layers_outlined,
              busy
                  ? null
                  : () => run(() async {
                      final source = w.source!;
                      await chooseTool('series-design', newPage: true);
                      if (!mounted || work.toolId != 'series-design') return;
                      work.files['master'] = [
                        WorkImage.withDescription(source, source.description),
                      ];
                      if (w.mode == 'series') work.importSeriesSettings(w);
                      changed();
                    }),
            ),
          ),
        if (!mobile &&
            !desktopColumns &&
            tool != 'elements' &&
            tool != 'production')
          chapter('提交生成', [execution()]),
      ],
    );
    final output = Column(
      key: resultAnchor,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (w.usesSketchGarment &&
            w.source != null &&
            (!desktopColumns ||
                records(
                  sketchGarmentPreviewJob(w, jobs[w.id] ?? const [])?['items'],
                ).any(hasResultImage))) ...[
          SketchGarmentPreview(
            key: ValueKey((w.id, w.source?.id)),
            work: w,
            api: widget.api,
            jobs: jobs[w.id] ?? const [],
            openSketch: () {
              if (w.source case final image?) previewWorkImage(context, image);
            },
            openResult: (job, item) => run(() => openLibraryResult(job, item)),
          ),
          const SizedBox(height: StudioStyle.groupGap),
        ],
        if (desktopColumns ||
            !w.usesSketchGarment ||
            (jobs[w.id] ?? []).isNotEmpty)
          StudioPanel(child: originalResultsCanvas()),
      ],
    );
    final toolName = w.toolId == 'outfit' && w.mode == 'series'
        ? '服装系列设计'
        : w.tool['name'] as String;
    final header = Row(
      children: [
        Expanded(
          child: Tooltip(
            message: w.title,
            excludeFromSemantics: w.title == toolName,
            child: Semantics(
              header: true,
              child: Text(
                toolName,
                style: StudioStyle.primaryPageTitle(context),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (ToolUsageExample.supports(tool))
          ToolUsageExample(
            api: widget.api,
            toolId: tool,
            toolName: toolName,
            cover: w.tool['cover'] as String?,
          ),
        IconButton(
          tooltip: '全部工具',
          icon: const Icon(Icons.grid_view_outlined),
          onPressed: () => nav(1),
        ),
        if (widget.controller == null)
          TextButton(
            onPressed: busy ? null : () => run(pagesDialog),
            child: Text('工作页 · ${openTabs.length}'),
          ),
        if ((jobs[w.id] ?? const []).isNotEmpty ||
            (width < 930 && tool == 'production' && w.source != null))
          IconButton(
            tooltip: tool == 'production' ? '查看生产资料' : '查看结果',
            icon: const Icon(Icons.south),
            onPressed: () => jump(resultAnchor),
          ),
      ],
    );
    List<Widget> productionEditing() => [
      chapter(toolInputs['production']!, [
        if (w.source == null)
          const Text('上传正面款式图，先做打样用的板单。需要下单时，再填写各颜色和尺码的件数。'),
        for (final slot in singleSlots.where((s) => s['id'] == w.primaryRole))
          compactSlot(w, slot),
        if (w.source != null) ...[
          for (final id in ['category', 'sizes']) parameter(id),
        ],
      ]),
      OptionSection(
        title: '款名与版型',
        summary: [
          for (final id in ['name', 'fit', 'length', 'sleeve']) w.params[id],
        ].whereType<String>().where((v) => v.trim().isNotEmpty).join(' · '),
        childSpacing: StudioStyle.groupGap,
        children: [
          for (final id in ['name', 'fit', 'length', 'sleeve']) parameter(id),
        ],
      ),
      OptionSection(
        title: '面料与工艺',
        childSpacing: StudioStyle.groupGap,
        children: [
          for (final id in ['material', 'craft', 'notes']) parameter(id),
        ],
      ),
      OptionSection(
        title: desktopColumns ? '补充资料' : '补充资料与识图',
        childSpacing: StudioStyle.groupGap,
        children: [
          for (final slot in singleSlots.where((s) => s['id'] != w.primaryRole))
            compactSlot(w, slot),
          annotationInput('_productionDetails'),
          if (!desktopColumns && w.source != null) execution(),
          if (!desktopColumns && (jobs[w.id] ?? []).isNotEmpty)
            originalResultsCanvas(),
        ],
      ),
      if (w.source != null) ...[
        OptionSection(
          title: '调整尺码依据',
          childSpacing: StudioStyle.itemGap,
          children: [
            for (final id in [
              'chartId',
              'referenceHeight',
              'bustEase',
              'waistEase',
              'hipEase',
              'shoulderEase',
            ])
              parameter(id),
            WorkbenchActions(
              children: [
                button(
                  '载入尺码模板',
                  Icons.folder_open_outlined,
                  () => run(() => productionTemplate(false)),
                ),
                button(
                  '保存尺码模板',
                  Icons.save_outlined,
                  () => run(() => productionTemplate(true)),
                ),
              ],
            ),
          ],
        ),
        OptionSection(
          title: '下单资料',
          summary: '生成生产单时需填写款号、客户和颜色',
          childSpacing: StudioStyle.itemGap,
          children: [
            for (final id in ['code', 'customer', 'colors', 'contact'])
              parameter(id),
          ],
        ),
      ],
    ];
    Widget productionDocument({
      Widget Function(List<Widget> editing, Widget documents)? arrange,
    }) => ProductionDocument(
      widget.api,
      w,
      changed,
      key: ValueKey((w.id, w.source!.id)),
      arrange: arrange,
    );

    final keepDetails = w.params.containsKey('_keepDetails');
    Widget desktopBody() {
      if (tool == 'production') {
        Widget productionColumns(List<Widget> reviewFields, Widget documents) =>
            DesktopToolColumns(
              editing: [
                if (keepDetails) keepDetailsCard(w),
                ...productionEditing(),
                if (reviewFields.isNotEmpty) chapter('核对生产资料', reviewFields),
              ],
              generation: [
                Column(
                  key: resultAnchor,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (w.source != null)
                      chapter('制单', [documents])
                    else
                      const StudioPanel(child: Text('上传款式图后可生成板单和生产单。')),
                    if (w.source != null || (jobs[w.id] ?? []).isNotEmpty)
                      chapter('辅助识图', [
                        if (w.source != null) execution(),
                        if ((jobs[w.id] ?? []).isNotEmpty)
                          originalResultsCanvas(),
                      ]),
                  ],
                ),
              ],
            );
        return w.source == null
            ? productionColumns(const [], const SizedBox.shrink())
            : productionDocument(arrange: productionColumns);
      }
      final editorInputs = <Widget>[
        if (keepDetails) keepDetailsCard(w),
        if (tool != 'single-design' && w.slots.isNotEmpty) inputs,
      ];
      if (tool == 'elements') {
        return elementControls(
          arrange: (editor, submission, assistant) => DesktopToolColumns(
            editing: [
              ...editorInputs,
              controls(elementEditor: editor),
            ],
            generation: [
              chapter('提交生成', [submission]),
              output,
              StudioPanel(child: assistant),
            ],
          ),
        );
      }
      return DesktopToolColumns(
        editing: [...editorInputs, controls()],
        generation: [
          chapter('提交生成', [execution()]),
          output,
          if (tool == 'sketch' &&
              (w.usesSketchGarment
                  ? w.source != null && (w.files['reference'] ?? []).isNotEmpty
                  : chaptersFor(w).any(
                      (group) =>
                          group.title == '识别与确认' &&
                          group.fields.any(w.showField),
                    )))
            chapter('辅助识别', [WorkbenchActions(children: sketchRecognition())]),
        ],
      );
    }

    final page = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!desktopColumns && keepDetails) keepDetailsCard(w),
        if (workspaceSyncNotice.isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.cloud_off_outlined),
            title: Text(workspaceSyncNotice),
            trailing: TextButton(
              onPressed: () => run(retrySync),
              child: const Text('重试'),
            ),
          ),
        header,
        const SizedBox(height: StudioStyle.itemGap),
        if (desktopColumns)
          desktopBody()
        else if (tool == 'production') ...[
          ...productionEditing(),
          if (w.source != null)
            Container(
              key: resultAnchor,
              child: chapter('制单', [productionDocument()]),
            ),
        ] else if (width < 930) ...[
          if (tool != 'single-design') ...[inputs, const SizedBox(height: 24)],
          controls(),
          output,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 11,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (tool != 'single-design') ...[
                      inputs,
                      const SizedBox(height: 24),
                    ],
                    controlsFirst ? controls() : output,
                  ],
                ),
              ),
              const SizedBox(width: 24),
              Expanded(flex: 9, child: controlsFirst ? output : controls()),
            ],
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: IconButton.filled(
            tooltip: '回到顶部',
            icon: const Icon(Icons.arrow_upward_rounded, size: 20),
            style: IconButton.styleFrom(
              backgroundColor: _lime,
              foregroundColor: _ink,
              minimumSize: const Size.square(36),
              fixedSize: const Size.square(36),
              padding: EdgeInsets.zero,
              shape: const CircleBorder(),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            onPressed: () {
              final top = scroll.position.minScrollExtent;
              if (MediaQuery.disableAnimationsOf(context)) {
                scroll.jumpTo(top);
              } else {
                scroll.animateTo(
                  top,
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                );
              }
            },
          ),
        ),
      ],
    );
    if (!w.usesSketchGarment && tool != 'inspiration') return page;
    return SketchPasteArea(
      key: ValueKey(w.id),
      enabled: widget.visible && !busy && activeSection == 0,
      onError: (message) => ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message))),
      onImage: (role, name, bytes) => run(() async {
        final mime = lookupMimeType(name, headerBytes: bytes);
        if (!['image/png', 'image/jpeg', 'image/webp'].contains(mime)) {
          throw const FormatException('请选择 PNG、JPG 或 WebP 图片');
        }
        final image = await WorkImage.read(PickedFileData(name, bytes, mime!));
        if (!mounted || work != w) return;
        acceptImages(w, tool == 'inspiration' ? w.primaryRole : role, false, [
          image,
        ]);
      }),
      child: page,
    );
  }

  void jump(GlobalKey key) {
    if (key.currentContext case final ctx?)
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 240),
      );
  }

  bool sameSketch(WorkDraft w, Json j) {
    try {
      return jsonEncode(sketchBinding(w.spec('analyze'))) ==
          jsonEncode(sketchBinding(j['spec']));
    } catch (_) {
      return false;
    }
  }

  bool sketchConfirmed(WorkDraft w) {
    try {
      return jsonEncode(w.params['_confirmed']?['binding']) ==
          jsonEncode(sketchBinding(w.spec('analyze')));
    } catch (_) {
      return false;
    }
  }

  bool activeJob(WorkDraft w) => (jobs[w.id] ?? <Json>[]).any(
    (j) => !terminalTaskStates.contains(j['status']),
  );

  bool yarnLocked(WorkDraft w) =>
      w.toolId == 'swatch' &&
      w.files['yarns']?.isNotEmpty == true &&
      (jobs[w.id] ?? <Json>[]).any((j) => w.sameYarns(j['spec']));

  ({String label, VoidCallback action})? missingAction(
    WorkDraft w,
    FormatException issue,
  ) {
    if (issue is WorkInputIssue) {
      return (label: issue.action, action: () => resolveInput(w, issue));
    }
    if (issue.message == '本批还有未完成小样，请在结果中补齐') {
      return (label: '查看待补小样', action: () => jump(resultAnchor));
    }
    return null;
  }

  bool editing(WorkDraft draft) =>
      mounted &&
      widget.visible &&
      activeSection == 0 &&
      pages.isNotEmpty &&
      work == draft &&
      !busy;

  Future<void> resolveInput(WorkDraft w, WorkInputIssue issue) async {
    if (!editing(w)) return;
    final links = inputLinks;
    switch (issue.target) {
      case WorkInputTarget.field:
      case WorkInputTarget.measurement:
      case WorkInputTarget.colorRules:
        final id = issue.target == WorkInputTarget.colorRules
            ? 'colorRules'
            : issue.control;
        final chapters = chaptersFor(w);
        final chapter = chapters
            .where(
              (group) => group.fields.contains(
                issue.target == WorkInputTarget.measurement ? 'swatchSize' : id,
              ),
            )
            .firstOrNull;
        if (w.usesSketchGarment && id == 'creativePrompt') {
          links.chapter('配色与创作要求').expand();
          await WidgetsBinding.instance.endOfFrame;
        } else if (w.usesSketchGarment &&
            chapter != null &&
            id != 'presentation') {
          links
              .chapter(
                id.startsWith('garment') || id == 'sketchView'
                    ? '结构与尺寸'
                    : '面料参考设置',
              )
              .expand();
          await WidgetsBinding.instance.endOfFrame;
        } else if (chapter != null && !chapterAlwaysOpen(w, chapter)) {
          links.chapter(chapter.title).expand();
          await WidgetsBinding.instance.endOfFrame;
        }
        if (!editing(w)) return;
        final node = links.field(id);
        final target = node.context;
        if (target == null) return;
        node.requestFocus();
        await Scrollable.ensureVisible(
          target,
          alignment: .22,
          duration: const Duration(milliseconds: 240),
        );
        final current = node.context;
        if (editing(w) && current != null)
          await Scrollable.ensureVisible(current, alignment: .22);
      case WorkInputTarget.image:
        await openInputRole(w, issue.control);
      case WorkInputTarget.imageChoice:
        final roles = issue.control == 'garmentReferences'
            ? const ['styleImage', 'materialImage']
            : [
                if (w.toolId == 'angle-display') 'garment' else 'front',
                'back',
                'detailReferences',
              ];
        final selected = await showDialog<String>(
          context: context,
          builder: (dialog) => SimpleDialog(
            title: const Text('添加哪种参考图？'),
            children: [
              for (final slot in w.slots.where(
                (slot) => roles.contains(slot['id']),
              ))
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialog, slot['id']),
                  child: Text(slot['label']),
                ),
            ],
          ),
        );
        if (selected != null && editing(w)) await openInputRole(w, selected);
      case WorkInputTarget.region:
        final index = w.selections.indexWhere((r) => r.id == issue.control);
        await run(() => draw(index < 0 ? null : index, index >= 0));
      case WorkInputTarget.detailReference:
        await links.details.currentState?.openMissingPart();
      case WorkInputTarget.elementReference:
        if (issue.control == 'note') {
          await links.elements.currentState?.openMissingPart();
        } else {
          await links.elements.currentState?.manage();
        }
      case WorkInputTarget.fabricBounds:
        final image = w.files['swatch']?.firstOrNull;
        if (image != null) await run(() => crop(image, 'swatch'));
    }
  }

  Future<void> openInputRole(WorkDraft w, String role) async {
    if (inputLinks.multiple(role).currentState case final manager?) {
      await manager.manage();
      return;
    }
    if (role == 'detailReferences') {
      await inputLinks.details.currentState?.manage();
      return;
    }
    final menu = inputLinks.menu(role);
    final target = menu.currentContext;
    if (target == null) return;
    await Scrollable.ensureVisible(
      target,
      alignment: .25,
      duration: const Duration(milliseconds: 200),
    );
    if (editing(w)) menu.currentState?.showButtonMenu();
  }

  String? validationMessage(WorkDraft w) => validationIssue(w)?.message;

  FormatException? validationIssue(WorkDraft w) {
    if (pending[w.id] != null) return null;
    try {
      w.spec(w.toolId == 'production' ? 'analyze' : 'generate');
    } on FormatException catch (issue) {
      return issue;
    }
    if (activeJob(w)) return const FormatException('当前工作页已有任务正在处理');
    if (w.toolId == 'swatch' &&
        (jobs[w.id] ?? <Json>[]).any(
          (j) =>
              w.sameYarns(j['spec']) &&
              j['origin'] == null &&
              records(j['items']).any(eligible),
        ))
      return const FormatException('本批还有未完成小样，请在结果中补齐');
    return null;
  }

  Future<void> repeat(Json job, String op, List<Json> selected) async {
    if (pending[work.id] != null) throw const FormatException('请先继续本页未完成的提交');
    if (['append', 'fill', 'retry'].contains(op)) {
      if (!taskAllows(job, op, fallback: true))
        throw FormatException(taskActionReason(job, op) ?? '当前任务不支持此操作');
      for (final item in selected) {
        if (!taskAllows(item, 'retry', fallback: true))
          throw FormatException(taskActionReason(item, 'retry') ?? '所选交付项不可重试');
      }
    }
    final files = Map<String, WorkImage>.from(job['files'] ?? {});
    WorkImage? base;
    String? instruction;
    if (['pose', 'extend'].contains(op) ||
        op == 'redraw' ||
        work.toolId == 'sketch' && op == 'replace') {
      var input = '';
      final poses = List<String>.from(
        records(
              work.tool['fields'],
            ).where((f) => f['id'] == 'pose').firstOrNull?['options'] ??
            [],
      );
      input = ['pose', 'extend'].contains(op)
          ? (poses.firstOrNull ?? '站立')
          : work.note;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(labels[op]!),
          content: ['pose', 'extend'].contains(op)
              ? StudioSelect<String>.field(
                  initialValue: input,
                  isExpanded: true,
                  items: [
                    for (final o in poses)
                      DropdownMenuItem(value: o, child: Text(o)),
                  ],
                  onChanged: (v) => input = v ?? input,
                )
              : TextFormField(
                  initialValue: input,
                  minLines: 2,
                  maxLines: 4,
                  onChanged: (v) => input = v,
                ),
          actions: [
            DialogButtons(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('核对报价'),
                ),
              ],
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      if (input.trim().isEmpty) throw const FormatException('请填写处理要求');
      instruction = input.trim();
    }
    if (selected.isNotEmpty &&
        ['look', 'sketch', 'elements'].contains(work.toolId) &&
        !['retry', 'fill'].contains(op)) {
      final i = selected.first,
          bytes = await widget.api.bytes('/gallery/${i['id']}/content');
      base = await WorkImage.read(
        PickedFileData(
          i['label'],
          bytes,
          i['output']?['mime'] ?? 'image/png',
          galleryId: i['id'],
        ),
        id: i['id'],
      );
      files[base.id] = base;
    }
    final spec = repeatJob(
      job,
      op,
      selected,
      base: base,
      instruction: instruction,
      siblings: jobs[work.id] ?? [],
    );
    if (!mounted) return;
    if (work.toolId == 'sketch' && base != null) {
      final regions = await showImageEditor<List<Selection>>(
        context: context,
        builder: (c) => SelectionEditor(
          image: base!,
          regions: [],
          note: instruction ?? '局部调整',
          pick: pickSlotImage,
          allowReference: false,
          maxRegions: 1,
          title: '框选要调整的结果部位',
        ),
      );
      if (regions == null || regions.length != 1 || !mounted) return;
      spec['regions'] = [regions.first.json];
      final inputs = records(
        spec['inputs'],
      )..removeWhere((i) => i['role'] == 'base' || i['role'] == 'parentResult');
      inputs.add(base.describe('base', inputs.length));
      spec['inputs'] = [
        for (final (n, i) in inputs.indexed) {...i, 'ordinal': n},
      ];
    }
    await quote(
      op,
      supplied: spec,
      suppliedFiles: files,
      origin: op == 'retry' || op == 'fill'
          ? selected.map((i) => i['id']).join(',')
          : null,
    );
  }

  bool eligible(Json item) => taskAllows(
    item,
    'retry',
    fallback:
        ['released', 'failed'].contains(item['status']) &&
        !(jobs[work.id] ?? []).any(
          (j) =>
              (j['origin'] ?? '').toString().split(',').contains(item['id']) &&
              !['failed', 'cancelled'].contains(j['status']),
        ),
  );
  Future<PickedFileData> galleryImageFile(Json item) async => PickedFileData(
    designResultTitle(work.toolId, item),
    await widget.api.bytes('/gallery/${item['id']}/content'),
    item['output']['mime'],
    galleryId: item['id'],
  );
  Future<void> continueWithResult(Json job, Json item) =>
      chooseResultDestination(() => galleryImageFile(item));
  Future<void> chooseResultDestination(
    Future<PickedFileData> Function() getFile, {
    bool primaryGarment = false,
  }) async {
    final destination = await selectResultDestination(
      context,
      catalog!,
      primaryGarment: primaryGarment,
    );
    if (!mounted || destination == null) return;
    requireTool(destination.tool);
    final file = await getFile();
    if (!mounted) return;
    await applyResultDestination(destination, file);
  }

  Future<void> applyResultDestination(
    ResultDestination destination,
    PickedFileData file, {
    String? sourcePage,
  }) async {
    requireTool(destination.tool);
    final source = pages.where((page) => page.id == sourcePage).firstOrNull;
    final currentSource =
        source != null &&
        source == work &&
        pending[work.id] == null &&
        destination.tool == work.toolId &&
        destination.role == work.primaryRole;
    final sourceJob = (jobs[sourcePage] ?? const <Json>[])
        .where(
          (job) =>
              file.galleryId != null &&
              records(job['items']).any(
                (item) =>
                    item['id'] == file.galleryId && !galleryImageRemoved(item),
              ),
        )
        .firstOrNull;
    void markResultUsed() {
      if (sourceJob != null &&
          terminalTaskStates.contains(sourceJob['status'])) {
        sourceJob['viewedStatus'] = sourceJob['status'];
        queueSave();
      }
    }

    if (currentSource && work.toolId == 'elements' && sourceJob != null) {
      await useVersion(file.galleryId!, loaded: file);
      if (mounted && source == work) {
        markResultUsed();
        nav(0);
      }
      return;
    }

    final image = await WorkImage.read(file, id: file.galleryId);
    if (!mounted) return;
    requireTool(destination.tool);
    if (currentSource &&
        source == work &&
        pending[work.id] == null &&
        ['revision', 'knit', 'region', 'recolor'].contains(work.toolId)) {
      routeResultInput(work, destination.role, image);
      if (work.toolId == 'region') {
        work.params['annotations'] = '';
      }
      work.recipe = null;
      work.markEdited();
      markResultUsed();
      setState(() => revision++);
      nav(0);
      return;
    }

    final draft = WorkDraft(catalog!.tool(destination.tool));
    draft.selectRedesignMode(catalog!, draft.mode);
    final keep = file.preserveDetails ?? source?.params['_keepDetails'];
    if (keep is String) draft.params['_keepDetails'] = keep;
    final measuredSwatch =
        destination.tool == 'tryon' && destination.role == 'swatch';
    String? measured;
    if (measuredSwatch) {
      final key = '_samples:${file.galleryId}';
      final measurements =
          source?.params[key] ??
          pages.reversed
              .where((page) => page.toolId == 'swatch')
              .map((page) => page.params[key])
              .whereType<Map>()
              .firstOrNull;
      final origin =
          sourceJob ??
          (file.galleryId == null
              ? null
              : jobs.values
                    .expand((group) => group)
                    .where(
                      (job) =>
                          job['spec']?['toolId'] == 'swatch' &&
                          records(job['items']).any(
                            (item) =>
                                item['id'] == file.galleryId &&
                                !galleryImageRemoved(item),
                          ),
                    )
                    .firstOrNull);
      measured = attachMeasuredSwatch(
        draft,
        image,
        measurements,
        sourceSpec: origin?['spec'],
      );
    } else {
      routeResultInput(draft, destination.role, image);
    }
    draft.title = '${draft.tool['name']} · ${file.name}';
    openAttachedDraft(draft);
    if (measuredSwatch) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            measured == null ? '已带入布片，请添加款式图。' : '已带入布片和$measured，请添加款式图。',
          ),
        ),
      );
    }
  }

  void openAttachedDraft(WorkDraft draft) {
    requireTool(draft.toolId);
    draft.markEdited();
    setState(() {
      pages.add(draft);
      current = pages.length - 1;
      revision++;
    });
    nav(0);
  }

  Future<void> openLibraryResult(Json job, Json item) async {
    final summary = Json.from(
      await widget.api.get('/gallery/${item['id']}/summary'),
    );
    if (!mounted) return;
    PickedFileData? selected;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => GalleryDetail(
          api: widget.api,
          row: {'toolId': work.toolId, 'workInstanceId': work.id, ...summary},
          catalog: catalog,
          onContinue: (v) => selected = v,
        ),
      ),
    );
    if (mounted && selected != null) await importResult(selected!);
  }

  GlobalObjectKey<WorkbenchResultsState> get resultsKey =>
      GlobalObjectKey(work);

  Widget originalResultsCanvas() => WorkbenchResults(
    key: resultsKey,
    api: widget.api,
    work: work,
    jobs: jobs[work.id] ?? const [],
    busy: busy,
    onHistory: widget.onHistory,
    onDraftChanged: changed,
    run: run,
    open: result,
    detail: openLibraryResult,
    continueWith: continueWithResult,
    recommendation: resultRecommendation,
    useRecommended: (job, item, destination) async {
      final sourcePage = work.id;
      final file = await galleryImageFile(item);
      if (mounted)
        await applyResultDestination(destination, file, sourcePage: sourcePage);
    },
    progressOf: jobRevision,
    onTaskDetails: (job) => openWorkbenchTask(work, job),
    retryable: eligible,
    repeat: repeat,
    cancel: (j) async {
      await widget.api.post('/jobs/${j['id']}/cancel', {}, {
        'Idempotency-Key': 'cancel-${j['id']}',
      });
      await refresh();
    },
  );
  Json? workbenchJob(WorkDraft w) {
    final pageJobs = jobs[w.id] ?? const <Json>[];
    final active = pageJobs
        .where((j) => !terminalTaskStates.contains(j['status']))
        .firstOrNull;
    if (active != null) return active;
    final latest = pageJobs.firstOrNull;
    if (latest == null || latest['viewedStatus'] == latest['status'])
      return null;
    return latest;
  }

  Future<void> openWorkbenchTask(WorkDraft w, Json job) async {
    PickedFileData? selected;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TaskDetailPage(
          api: widget.api,
          catalog: catalogData,
          item: {
            ...job,
            'toolId': w.toolId,
            'workInstanceId': w.id,
            'items': records(job['items']),
          },
          draft: {'id': w.id, 'title': w.title, 'jobs': jobs[w.id]},
          openWorkspace: (id, {restoreJobId, resume = false}) =>
              openTaskWorkspace(id, restoreJobId, resume),
          onContinue: (file) => selected = file,
        ),
      ),
    );
    if (!mounted) return;
    if (selected != null) await run(() => importResult(selected!));
    await refresh();
  }

  Json? completedAnalysis(List<Json> items) => items
      .where(
        (i) =>
            i['kind'] == 'analysis' &&
            ['acknowledged', 'settled'].contains(i['status']),
      )
      .firstOrNull;

  Future<void> viewWorkbenchJob(WorkDraft w, Json job) async {
    final status = job['status'];
    final terminal = terminalTaskStates.contains(status);
    final items = records(job['items']);
    final images = items.where(hasResultImage);
    final analysis = completedAnalysis(items);
    if (terminal) {
      setState(() => job['viewedStatus'] = status);
      queueSave();
    }
    if (!terminal && images.isNotEmpty && resultsKey.currentState != null) {
      await resultsKey.currentState!.revealImage(images.first['id'] as String);
    } else if (images.isNotEmpty) {
      jump(resultAnchor);
    } else if (terminal && analysis != null) {
      await run(() => result(job, analysis));
    } else {
      await openWorkbenchTask(w, job);
    }
  }

  Widget execution({bool docked = false, VoidCallback? submitAction}) {
    final w = work, continuing = pending[w.id] != null;
    final operation = w.toolId == 'production' ? 'analyze' : 'generate';
    final job = continuing ? null : workbenchJob(w);
    final hold = continuing
        ? null
        : !visibleTool(w.submissionToolId)
        ? '工具已下架'
        : catalog?.submissionHold(w.submissionToolId, operation);
    final issue = job == null && hold == null ? validationIssue(w) : null;
    final reason = issue?.message;
    final missing = issue == null ? null : missingAction(w, issue);
    String label;
    IconData icon;
    VoidCallback? action;
    String caption;
    if (job != null) {
      final status = job['status'];
      final items = records(job['items']);
      final count = items.where(hasResultImage).length;
      final terminal = terminalTaskStates.contains(status);
      label = count > 0
          ? '查看 $count 张结果'
          : terminal && completedAnalysis(items) != null
          ? '查看识别结果'
          : '${taskStates[status] ?? '处理中'} · 查看任务';
      caption = !terminal && count > 0
          ? '已出图 $count / ${items.where((i) => i['kind'] == 'image').length} 张'
          : terminal
          ? (taskStates[status] ?? '任务已结束')
          : '可以离开本页';
      icon = terminal || count > 0 ? Icons.visibility_outlined : Icons.schedule;
      action = () => viewWorkbenchJob(w, job);
    } else if (hold != null) {
      label = hold;
      caption = hold == '待定价' ? '价格发布后可提交' : '暂未开放提交';
      icon = Icons.schedule_outlined;
    } else if (missing != null) {
      label = missing.label;
      icon = Icons.edit_outlined;
      caption = '提交前需补充';
      action = missing.action;
    } else {
      label = continuing
          ? '继续提交'
          : switch (w.toolId) {
              'production' => '识别款式与工艺',
              'elements' => '生成加元素效果',
              _ => w.tool['action'] as String,
            };
      icon = Icons.auto_awesome;
      caption =
          reason ??
          (w.toolId == 'production'
              ? '识别款式与工艺'
              : w.analysisOutput
              ? '提交前核对积分'
              : '选择张数与清晰度');
      if (reason == null) {
        action = submitAction ?? () => run(() => quote(operation));
      }
    }
    final button = FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: _lime,
        foregroundColor: _ink,
      ),
      icon: Icon(icon, size: 17),
      label: Text(label),
      onPressed: busy ? null : action,
    );
    final captionStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: StudioStyle.muted);
    if (!docked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!['production', 'elements'].contains(w.toolId) || reason != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(reason ?? caption, style: captionStyle),
            ),
          WorkbenchActions(children: [button]),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: captionStyle,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: ModuleButtons(children: [button])),
      ],
    );
  }

  Future<void> addLibraryModel(WorkDraft w, String role) async {
    final file = await pickLibraryModel(context, widget.api);
    if (file == null || !mounted || w != work) return;
    final multiple =
        w.slots.where((s) => s['id'] == role).firstOrNull?['multiple'] == true;
    acceptImages(w, role, multiple, [await WorkImage.read(file)]);
  }

  Future<void> addCloud(
    String slot,
    bool multi, {
    bool openMaterials = false,
  }) async {
    final w = work, list = w.files[slot] ?? [], limit = roomFor(w, slot, multi);
    if (limit <= 0) throw const FormatException('同一用途最多 6 张图片');
    if (!widget.api.signedIn &&
        guestAtMount &&
        widget.controller != null &&
        widget.api.onLoginRequired != null) {
      final ctrl = widget.controller!;
      rememberGuestPages(ctrl);
      ctrl._resumeCloud = (slot, multi, openMaterials);
      if (!await widget.api.onLoginRequired!()) ctrl._resumeCloud = null;
      return;
    }
    final selected = await pickCloudImages(
      context,
      widget.api,
      limit: limit,
      openMaterials: openMaterials,
    );
    if (!mounted || selected.isEmpty) return;
    final values = <WorkImage>[];
    for (final pick in selected.take(limit)) {
      if (multi &&
          pick.galleryId != null &&
          list.any((v) => v.file.galleryId == pick.galleryId))
        continue;
      values.add(await WorkImage.read(pick));
    }
    acceptImages(w, slot, multi, values);
  }

  Future<void> add(String role, bool multiple) async {
    final w = work, room = roomFor(w, role, multiple);
    if (room == 0) throw const FormatException('此用途已达到上限');
    if (!multiple) {
      final image = await pickImage();
      if (image != null) acceptImages(w, role, false, [image]);
      return;
    }
    final selected = await openFiles(acceptedTypeGroups: [imageGroup]);
    if (selected.length > room) throw FormatException('此用途还可添加 $room 张图片');
    final files = <WorkImage>[];
    for (final f in selected) files.add(await readFile(f));
    acceptImages(w, role, true, files);
  }

  Future<void> crop(WorkImage image, String slot) async {
    final w = work;
    String? view;
    dynamic existing;
    final views = w.params['viewRegions'] == null
        ? <String, dynamic>{}
        : jsonDecode(w.params['viewRegions']) as Json;
    if (['photo', 'angle-display'].contains(w.toolId)) {
      const options = photoStandardShots;
      const map = {
        '正面': 'front',
        '背面': 'back',
        '侧面': 'side',
        '领口': 'neck',
        '袖口': 'cuff',
        '下摆': 'hem',
        '面料': 'fabric',
      };
      view = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('选择视角的取景依据'),
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          children: [
            for (final label in options)
              StudioListRow(
                child: SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, map[label] ?? label),
                  child: Text(label),
                ),
              ),
          ],
        ),
      );
      if (view == null || !mounted) return;
      if (views[view]?['imageId'] == image.id) existing = views[view];
    } else if (slot == 'swatchBounds') {
      existing = w.params['swatchMeasurement']?['bounds'];
    } else {
      existing = w.params['_crop:$slot:${image.id}'];
    }
    final previous = <Selection>[];
    if (existing != null) {
      previous.add(
        Selection(
          Rect.fromLTWH(
            (existing['x'] as num).toDouble(),
            (existing['y'] as num).toDouble(),
            (existing['width'] as num).toDouble(),
            (existing['height'] as num).toDouble(),
          ),
          '',
        ),
      );
    }
    final result = await showImageEditor<List<Selection>>(
      context: context,
      builder: (c) => SelectionEditor(
        image: image,
        regions: previous,
        note: '',
        pick: pickSlotImage,
        allowReference: false,
        maxRegions: 1,
        title: slot == 'swatchBounds'
            ? '标定实物边界'
            : w.toolId == 'tryon' && slot == 'garment'
            ? '标记款式图的应用部位'
            : w.toolId == 'tryon'
            ? '截取面料区域'
            : '选择有效画面',
      ),
    );
    if (result == null || !mounted) return;
    final box = result.firstOrNull?.box;
    final area = box == null
        ? null
        : {
            'x': box.left,
            'y': box.top,
            'width': box.width,
            'height': box.height,
          };
    setState(() {
      if (view != null) {
        if (area == null) {
          views.remove(view);
        } else {
          views[view] = {
            'role': slot == 'garment' ? 'front' : slot,
            'imageId': image.id,
            ...area,
          };
        }
        w.params['viewRegions'] = jsonEncode(views);
      } else if (slot == 'swatchBounds') {
        final m = w.params['swatchMeasurement'];
        if (m is Map && m['imageId'] == image.id) {
          if (area == null) {
            m.remove('bounds');
          } else {
            m['bounds'] = area;
          }
        }
      } else if (area == null) {
        w.params.remove('_crop:$slot:${image.id}');
      } else {
        w.params['_crop:$slot:${image.id}'] = area;
      }
    });
    if (['pattern-extract', 'palette-extract'].contains(w.toolId) &&
        area != null &&
        w.files[slot]?.firstOrNull == image) {
      await transformSketch(w, slot, image, 0);
    }
  }

  Future<void> productionTemplate(bool saveTemplate) async {
    final w = work;
    const keys = [
      'category',
      'fit',
      'sleeve',
      'length',
      'chartId',
      'sizes',
      'referenceHeight',
      'bustEase',
      'waistEase',
      'hipEase',
      'shoulderEase',
    ];
    if (saveTemplate) {
      String name = '';
      final label = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('保存尺码模板'),
          content: TextFormField(
            autofocus: true,
            maxLength: 60,
            onChanged: (v) => name = v,
            decoration: const InputDecoration(labelText: '模板名称'),
          ),
          actions: [
            DialogButtons(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, name.trim()),
                  child: const Text('保存'),
                ),
              ],
            ),
          ],
        ),
      );
      if (label == null || !mounted) return;
      if (label.isEmpty) throw const FormatException('请填写模板名称');
      final repo = w.params['_templates'] as Json? ?? {};
      repo[label] = {for (final k in keys) k: w.params[k]};
      w.params['_templates'] = repo;
    } else {
      final templates = <String, dynamic>{
        for (final p in pages)
          if (p.toolId == 'production' && p.params['_templates'] != null)
            ...p.params['_templates'] as Json,
      };
      if (templates.isEmpty) throw const FormatException('尚未保存尺码模板');
      final label = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('选择尺码模板'),
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          children: [
            for (final k in templates.keys)
              StudioListRow(
                child: SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, k),
                  child: Text(k),
                ),
              ),
          ],
        ),
      );
      if (label == null || !mounted || work != w) return;
      final template = Json.from(templates[label]);
      final changes = <String, dynamic>{
        for (final k in keys)
          if (template[k] != null && template[k] != w.params[k]) k: template[k],
      };
      final labels = <String, String>{
        for (final field in records(w.tool['fields']))
          field['id'] as String: field['label'] as String,
      };
      final overwrites = changes.keys.where(
        (k) => w.params[k]?.toString().trim().isNotEmpty == true,
      );
      String templateValue(String key, Object? value) {
        if (key != 'chartId') return '$value';
        final chart = catalog?.sizeCharts[value];
        return chart?['name']?.toString() ?? '$value';
      }
      if (overwrites.isNotEmpty) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('确认应用尺码模板'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: StudioStyle.itemGap,
                children: [
                  for (final k in overwrites)
                    StudioListRow(
                      child: ListTile(
                        title: Text(labels[k] ?? k),
                        subtitle: Text(
                          '${templateValue(k, w.params[k])} → ${templateValue(k, changes[k])}',
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              DialogButtons(children: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('应用模板'),
                ),
              ]),
            ],
          ),
        );
        if (confirmed != true || !mounted || work != w) return;
      }
      if (changes.isEmpty) return;
      w.params.addAll(changes);
      markProductionManualFields(w, changes.keys);
      unconfirmProduction(w);
    }
    w.markEdited();
    if (mounted) setState(() => revision++);
    queueSave();
  }

  Widget compactSlot(WorkDraft w, Json slot) {
    final role = slot['id'] as String, label = slot['label'] as String;
    final image = role == w.primaryRole ? w.source : w.files[role]?.firstOrNull;
    final canvas =
        role == w.primaryRole &&
        ['elements', 'region', 'local-redesign'].contains(w.toolId);
    final acceptsLibraryModel =
        (w.usesSketchGarment && role == 'model') ||
        (w.toolId == 'look' && role == 'modelImage') ||
        slot['library'] == 'model';
    final cropAction = switch (w.toolId) {
      'sketch' when role != 'model' => '框选有效范围',
      'tryon' when role == 'swatch' => '框选有效范围',
      'photo' || 'angle-display' => '标记视角依据',
      'pattern-extract' => '裁剪图案区域',
      'palette-extract' => '框选服装取色范围',
      _ => null,
    };
    final comparison = image != null && role == w.primaryRole
        ? stageImages(w)
        : const <StageImage>[];
    final comparisonLabel = comparison.length > 1
        ? '对照已上传图片'
        : canvas && w.selections.isNotEmpty
        ? '查看部位标注'
        : null;
    final canAdd = !busy && roomFor(w, role, false) > 0;
    void remove() {
      if (image == null || !mounted) return;
      removeInput(w, role, image);
      changed();
    }

    return DropTarget(
      key: ValueKey('input-drop:$role'),
      enable: canAdd && ModalRoute.isCurrentOf(context) != false,
      onDragEntered: (_) => setState(() => draggingRole = role),
      onDragExited: (_) => setState(() => draggingRole = null),
      onDragDone: (event) {
        setState(() => draggingRole = null);
        run(() => receiveDrop(event.files, role, false));
      },
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        tileColor: draggingRole == role ? StudioStyle.lilacSoft : null,
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: image == null
              ? const ColoredBox(
                  color: StudioStyle.rowFill,
                  child: SizedBox(
                    width: 48 * StudioStyle.thumbnailAspect,
                    height: 48,
                    child: Icon(Icons.add_photo_alternate_outlined),
                  ),
                )
              : Image.memory(
                  image.file.bytes,
                  width: 48 * StudioStyle.thumbnailAspect,
                  height: 48,
                  fit: StudioStyle.thumbnailFit,
                  cacheWidth: 128,
                ),
        ),
        title: Text(role == 'detail' ? '局部实拍依据' : label),
        subtitle: Text(
          image?.file.name ?? (slot['required'] == true ? '待上传 · 必需' : '未添加'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: image == null
            ? (canAdd ? () => run(() => add(role, false)) : null)
            : () => previewWorkImage(
                context,
                image,
                onRemove: busy ? null : remove,
              ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (acceptsLibraryModel)
              IconButton(
                tooltip: '从模特库选择',
                icon: const Icon(Icons.portrait_outlined),
                onPressed: busy
                    ? null
                    : () => run(() => addLibraryModel(w, role)),
              ),
            if (image != null && cropAction != null)
              IconButton(
                tooltip: cropAction,
                icon: const Icon(Icons.crop),
                onPressed: busy ? null : () => run(() => crop(image, role)),
              ),
            PopupMenuButton<String>(
              key: inputLinks.menu(role),
              enabled: !busy,
              tooltip: canvas && image != null
                  ? '原图操作'
                  : '${image == null ? '添加' : '管理'}$label',
              icon: Icon(image == null ? Icons.add : Icons.more_horiz),
              itemBuilder: (_) => [
                StudioMenuItem(
                  enabled: canAdd,
                  value: 'device',
                  child: Text(image == null ? '从设备上传' : '更换图片'),
                ),
                StudioMenuItem(
                  enabled: canAdd,
                  value: 'cloud',
                  child: const Text('历史记录'),
                ),
                if (w.usesSketchGarment || w.tool['outputKind'] != null)
                  const StudioMenuItem(value: 'materials', child: Text('素材库')),
                if (acceptsLibraryModel)
                  const StudioMenuItem(value: 'models', child: Text('模特库')),
                if (comparisonLabel != null)
                  StudioMenuItem(
                    value: 'compare',
                    child: Text(comparisonLabel),
                  ),
                if (canvas && image?.assetKey != null)
                  const StudioMenuItem(value: 'sample', child: Text('换原款')),
                if (image != null &&
                    ['pattern-extract', 'palette-extract'].contains(w.toolId) &&
                    w.files['_original:$role']?.isNotEmpty == true)
                  const StudioMenuItem(value: 'restore', child: Text('恢复原图')),
                if (image != null && w.toolId == 'sketch') ...[
                  const StudioMenuItem(value: 'left', child: Text('左转 90°')),
                  const StudioMenuItem(value: 'right', child: Text('右转 90°')),
                  if (w.params['_crop:$role:${image.id}'] != null)
                    const StudioMenuItem(value: 'crop', child: Text('应用裁剪')),
                  if (w.files['_original:$role']?.isNotEmpty == true)
                    const StudioMenuItem(value: 'restore', child: Text('恢复原图')),
                ],
                if (image != null &&
                    (w.params['_crop:$role:${image.id}'] != null &&
                            w.toolId == 'sketch' ||
                        ['photo', 'angle-display'].contains(w.toolId) &&
                            w.params['viewRegions'] is String &&
                            (jsonDecode(w.params['viewRegions']) as Map).values
                                .any(
                                  (m) =>
                                      m['imageId'] == image.id &&
                                      m['role'] == role,
                                )))
                  const StudioMenuItem(value: 'scope', child: Text('查看已标记范围')),
                if (image != null)
                  const StudioMenuItem(value: 'remove', child: Text('移除图片')),
              ],
              onSelected: (action) {
                if (action == 'compare' && comparisonLabel != null) {
                  showImageEditor<void>(
                    context: context,
                    builder: (route) => ImageEditorPanel(
                      title: comparisonLabel,
                      child: CreationStage(
                        images: comparison,
                        work: w,
                        mobile: MediaQuery.sizeOf(route).width < 640,
                        upload: null,
                        cloud: null,
                        showRegions: canvas,
                        remove: (entry) => () {
                          final comparisonRoute = ModalRoute.of(route);
                          removeInput(w, entry.role, entry.image);
                          changed();
                          if (comparisonRoute?.isActive == true) {
                            Navigator.of(route).removeRoute(comparisonRoute!);
                          }
                        },
                        dragSurface: (_, child) => child,
                      ),
                    ),
                  );
                  return;
                }
                if (action == 'models') {
                  run(() => addLibraryModel(w, role));
                  return;
                }
                if (action == 'materials') {
                  run(() => addCloud(role, false, openMaterials: true));
                  return;
                }
                if (action == 'sample') {
                  run(changeSource);
                  return;
                }
                if (image != null &&
                    ['left', 'right', 'crop'].contains(action)) {
                  run(
                    () => transformSketch(
                      w,
                      role,
                      image,
                      action == 'left'
                          ? -90
                          : action == 'right'
                          ? 90
                          : 0,
                    ),
                  );
                  return;
                }
                if (action == 'restore') {
                  w.files[role] = w.files.remove('_original:$role')!;
                  w.params.remove('_confirmed');
                  changed();
                  return;
                }
                if (action == 'scope' && image != null) {
                  showDialog<void>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('已标记范围'),
                      content: SizedBox(
                        width: 360,
                        child: SingleChildScrollView(
                          child: InputScopeSummary(w, image, role),
                        ),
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
                  return;
                }
                if (action == 'remove') {
                  remove();
                  return;
                }
                run(
                  () => action == 'cloud'
                      ? addCloud(role, false)
                      : add(role, false),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget annotationInput(String role) {
    final w = work;
    final production = role == '_productionDetails';
    final partBrief = role == 'partReferences';
    return DetailReferenceInput(
      key: production ? ValueKey('${w.id}:$role') : inputLinks.details,
      work: w,
      role: role,
      label: production
          ? '工艺细节图'
          : partBrief
          ? '部位参考图'
          : '细节参考图',
      fieldLabel: production
          ? '工艺说明'
          : partBrief
          ? '部位与修改要求'
          : '对应部位',
      fieldHint: production
          ? '例如袖口的包缝宽度'
          : partBrief
          ? '例如：领口改成参考图中的方领'
          : '输入自定义部位',
      includeNotes: production,
      remaining: roomFor(w, role, true),
      enabled: !busy,
      onPickDevice: () => run(() => add(role, true)),
      onPickCloud: () => run(() => addCloud(role, true)),
      onDrop: (items) => run(() => receiveDrop(items, role, true)),
      onRemove: (im) {
        removeInput(w, role, im);
        if (production) unconfirmProduction(w);
        changed();
      },
      onPartChanged: (im, part) {
        im.description = part;
        if (production) unconfirmProduction(w);
        changed();
      },
    );
  }

  Widget multipleInput(Json slot, {bool locked = false}) {
    final w = work,
        role = slot['id'] as String,
        label = slot['label'] as String;
    final images = w.files[role] ?? <WorkImage>[];
    final enabled = !locked && !busy && roomFor(w, role, true) > 0;
    return ManagedImageInput(
      key: inputLinks.multiple(role),
      limit: slot['max'] as int? ?? 6,
      label: label,
      role: role,
      images: List.of(images),
      locked: locked,
      onDrop: enabled
          ? (items) => run(() => receiveDrop(items, role, true))
          : null,
      editor: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: StudioStyle.groupGap,
        children: [
          WorkbenchActions(
            children: [
              button(
                '从设备选择',
                Icons.add_photo_alternate_outlined,
                enabled ? () => run(() => add(role, true)) : null,
              ),
              button(
                '历史记录',
                Icons.cloud_outlined,
                enabled ? () => run(() => addCloud(role, true)) : null,
              ),
              if (slot['library'] == 'model')
                button(
                  '模特库',
                  Icons.portrait_outlined,
                  enabled ? () => run(() => addLibraryModel(w, role)) : null,
                ),
              if (w.tool['outputKind'] != null)
                button(
                  '素材库',
                  Icons.folder_open_outlined,
                  enabled
                      ? () =>
                            run(() => addCloud(role, true, openMaterials: true))
                      : null,
                ),
            ],
          ),
          for (final im in images)
            StudioPanel(
              key: ValueKey(im.id),
              padding: const EdgeInsets.all(12),
              child: Column(
                spacing: StudioStyle.itemGap,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Image.memory(
                      im.file.bytes,
                      width: 48 * StudioStyle.thumbnailAspect,
                      height: 48,
                      fit: StudioStyle.thumbnailFit,
                    ),
                    title: Text(
                      im.file.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => previewWorkImage(
                      context,
                      im,
                      onRemove: busy || locked
                          ? null
                          : () {
                              removeInput(w, role, im);
                              changed();
                            },
                    ),
                    trailing: IconButton(
                      tooltip: '移除$label',
                      icon: const Icon(Icons.close),
                      onPressed: busy || locked
                          ? null
                          : () {
                              removeInput(w, role, im);
                              changed();
                            },
                    ),
                  ),
                  if (role == 'yarns')
                    TextFormField(
                      readOnly: locked || busy,
                      initialValue: im.description,
                      maxLength: 100,
                      onChanged: (value) {
                        im.description = value;
                        changed();
                      },
                      decoration: const InputDecoration(
                        labelText: '纱线规格',
                        counterText: '',
                      ),
                    ),
                  if (role == 'yarns')
                    SwatchYarnTicket(
                      w,
                      im,
                      locked,
                      changed,
                      key: ValueKey('ticket-${im.id}'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void removeInput(WorkDraft w, String role, WorkImage image) {
    if (w.toolId == 'production' &&
        role == w.primaryRole &&
        w.source == image) {
      resetProductionPage(w);
      return;
    }
    if (role.isEmpty) {
      if (w.swatch == image) w.swatch = null;
      for (final selection in w.selections) {
        if (selection.reference == image) selection.reference = null;
      }
      return;
    }
    if (role == w.primaryRole &&
        w.original == image &&
        w.files[role]?.firstOrNull != image) {
      w.original = null;
      w.params['anchorMode'] = '当前版本';
    } else {
      w.files[role]?.remove(image);
    }
    if (w.usesSketchGarment) reconcileSketchReferenceRemoval(w, role);
    if (role == w.primaryRole) {
      if (w.toolId == 'single-design') w.clearSingleSketchLayers();
      if (['region', 'local-redesign'].contains(w.toolId))
        w.files.remove('mask');
      w.selections = [];
      w.original = null;
      w.recipe = null;
      w.params['_version'] = 0;
    }
    w.params.remove('_crop:$role:${image.id}');
    if (w.toolId == 'tryon' && role == 'swatch')
      w.params.remove('swatchMeasurement');
    if (['sketch', 'pattern-extract', 'palette-extract'].contains(w.toolId)) {
      w.files.remove('_original:$role');
      w.params.remove('_confirmed');
    }
    if (w.toolId == 'production') unconfirmProduction(w);
  }

  void forgetGalleryInputs(Set<String> ids) {
    bool removed(WorkImage? image) => ids.contains(image?.galleryId);
    for (final w in pages) {
      for (final entry in w.files.entries.toList()) {
        for (final image in entry.value.where(removed).toList()) {
          removeInput(w, entry.key, image);
        }
      }
      if (removed(w.original)) w.original = null;
      if (removed(w.swatch)) w.swatch = null;
      for (final box in w.selections) {
        if (removed(box.reference)) box.reference = null;
      }
      for (final job in jobs[w.id] ?? <Json>[]) {
        if (removed(job['before'])) job.remove('before');
        (job['files'] as Map<String, WorkImage>?)?.removeWhere(
          (_, image) => removed(image),
        );
      }
      final intent = pending[w.id];
      if (intent != null && intent.files.values.any(removed)) {
        if (intent.jobId == null) {
          clearPendingSubmission(w.id);
        } else {
          intent.files.removeWhere((_, image) => removed(image));
        }
      }
    }
  }

  void resetProductionPage(WorkDraft w) {
    final fresh = WorkDraft(w.tool, id: w.id);
    w.params
      ..clear()
      ..addAll(fresh.params);
    w.mode = fresh.mode;
    w.files.clear();
    w.selections.clear();
    w.original = null;
    w.swatch = null;
    w.recipe = null;
    jobs.remove(w.id);
    clearPendingSubmission(w.id);
    revision++;
  }

  void unconfirmProduction(WorkDraft w) {
    final d = w.params['_document'];
    if (d is Map) {
      d.remove('order');
      d['confirmed'] = false;
    }
  }

  Future<void> transformSketch(
    WorkDraft w,
    String role,
    WorkImage im,
    int degrees,
  ) async {
    final prepared = await prepareSketchInput(
      im,
      degrees,
      w.params['_crop:$role:${im.id}'],
    );
    if (!mounted || w.files[role]?.firstOrNull != im) return;
    w.files.putIfAbsent('_original:$role', () => [im]);
    w.files[role] = [prepared];
    w.params.remove('_confirmed');
    changed();
  }

  Widget posePicker(WorkDraft w) {
    final multi = w.toolId == 'pose-variants';
    final uploadCount = w.files['poseReference']?.length ?? 0;
    final ids =
        ((w.params['poseLibraryIds'] ?? w.params['poseLibraryId'] ?? '')
                as String)
            .split(',')
            .where((id) => id.isNotEmpty)
            .toList();
    final labels = ((w.params['poseLibraryLabel'] ?? '') as String).split('、');
    return StudioListRow(
      child: ListTile(
        leading: const Icon(Icons.accessibility_new),
        title: Text(w.usesUploadedPose ? '改用姿势库' : '姿势库'),
        subtitle: Text(
          w.usesUploadedPose
              ? '本次使用 $uploadCount 张上传的姿势参考'
              : multi
              ? (ids.isEmpty
                    ? '最多选 6 个动作，每个动作生成 1 张'
                    : '已选 ${ids.length} 个动作 · ${labels.join('、')}')
              : w.params['poseLibraryLabel'] as String? ?? '按动作和视角挑选参考图',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: w.usesUploadedPose || ids.isEmpty
            ? const Icon(Icons.chevron_right)
            : multi && uploadCount > 0
            ? TextButton(
                onPressed: busy
                    ? null
                    : () {
                        w.params.remove('_preferLibraryPoses');
                        changed();
                      },
                child: const Text('用上传图'),
              )
            : IconButton(
                tooltip: '移除姿势参考',
                icon: const Icon(Icons.close),
                onPressed: busy
                    ? null
                    : () {
                        w.params.remove('poseLibraryIds');
                        w.params.remove('poseLibraryId');
                        w.params.remove('poseLibraryLabel');
                        changed();
                      },
              ),
        onTap: busy
            ? null
            : () => run(() async {
                if (multi) {
                  final chosen =
                      await PoseLibraryPage.pickMultiple(context, widget.api, {
                        for (var i = 0; i < ids.length; i++)
                          ids[i]: i < labels.length ? labels[i] : ids[i],
                      });
                  if (!mounted || work != w || chosen == null) return;
                  w.params.remove('poseLibraryId');
                  if (chosen.isEmpty) {
                    w.params.remove('poseLibraryIds');
                    w.params.remove('poseLibraryLabel');
                    w.params.remove('_preferLibraryPoses');
                  } else {
                    if (uploadCount > 0) w.params['_preferLibraryPoses'] = true;
                    w.params['poseLibraryIds'] = chosen.keys.join(',');
                    w.params['poseLibraryLabel'] = chosen.values.join('、');
                  }
                  changed();
                  return;
                }
                final ref = await PoseLibraryPage.pick(
                  context,
                  widget.api,
                  selectedId: w.params['poseLibraryId'] as String?,
                );
                if (!mounted || work != w || ref == null) return;
                w.params['poseLibraryId'] = ref.id;
                w.params['poseLibraryLabel'] = ref.label;
                if (w.toolId == 'look') w.params['poseSource'] = '指定姿态';
                changed();
              }),
      ),
    );
  }

  Widget parameter(String id) {
    final w = work,
        f = records(w.tool['fields']).firstWhere((f) => f['id'] == id);
    if (w.toolId == 'series-design' && id == 'itemBriefs') {
      return SeriesItemBriefFields(
        (w.params['garments'] as String? ?? '')
            .split(',')
            .where((g) => g.isNotEmpty)
            .toList(),
        w.params[id] as String? ?? '',
        (value) {
          w.params[id] = value;
          changed();
        },
        key: ValueKey(w.id),
      );
    }
    if (w.toolId == 'photo' && id == 'views' ||
        w.toolId == 'angle-display' && id == 'angles') {
      final camera = catalog?.tools
          .where((t) => t['id'] == 'angle-display')
          .firstOrNull;
      final field = records(
        camera?['fields'],
      ).where((f) => f['id'] == 'angles').firstOrNull;
      return PhotoChecklist(
        w,
        List<String>.from(field?['options'] ?? []),
        inputLinks.field(id),
        (value) {
          w.params[id] = value;
          changed();
        },
      );
    }
    if (f['previewImages'] is Map) {
      return IllustratedChoiceField(
        key: ValueKey('${w.id}/$id'),
        api: widget.api,
        label: f['label'] as String,
        options: List<String>.from(f['options']),
        previewPaths: Map<String, String>.from(f['previewImages']),
        optionLabels: w.isModelFitting && id == 'bodyShape'
            ? {'自动匹配': w.params['modelMode'] == '使用模特照片' ? '沿用照片体型' : '自然体型'}
            : const {},
        value: w.params[id] as String?,
        focusNode: inputLinks.field(id),
        onChanged: (value) {
          w.params[id] = value;
          changed();
        },
      );
    }
    final brief = id == 'creativePrompt'
        ? switch (w.toolId) {
            'pose-variants' => ('动作描述', '例如身体微侧，一手整理袖口，重心移到后脚'),
            'pattern-recolor' when w.params['paletteDirection'] == '自定义' =>
              ('配色补充', '有色卡时用它指定主辅色；留空色卡也可用文字描述配色'),
            'pattern-recolor' => ('配色补充', '说明预设色系内的主色、辅色与底色分配'),
            'pattern-transfer' => ('风格细节', '补充当前风格的笔触、材质与留白'),
            'scene-swap' when w.files['background']?.isNotEmpty == true &&
                w.params['scene'] == '自定义' =>
              ('场景补充', '说明背景图中的站位、透视与前后关系'),
            'scene-swap' when w.params['scene'] == '自定义' =>
              ('自定义场景', '例如服装展厅的浅木地板与米灰墙面'),
            'scene-swap' => ('场景补充', '说明所选场景中的站位和前后关系'),
            'hero-optimize' when (w.params['optimizations'] ?? '')
                .toString().split(',').contains('场景展示') =>
              ('展示要求', '例如浅灰石材背景，衣物边缘清晰，保持面料原色'),
            'pattern-drape' when w.files['mask']?.isNotEmpty == true =>
              ('贴花补充', '在蒙版白区内指定对花位置或衣褶贴合要求'),
            'angle-display' => ('展示补充', '补充所选拍摄角度的裁切与构图'),
            'relight' => ('打光补充', '说明如何呈现原肤色、纹理与衣物高光'),
            'outpaint' => ('扩展区域要求', '描述新增区域，沿用原画面主体与透视'),
            'lineart-extract' => ('线条细节', '补充当前提取范围内需要保留的衣片或缝线'),
            'detail-page' when w.params['copyMode'] == '留白，后期排字' =>
              ('视觉要求', '说明商品画面、背景、留白与构图'),
            'local-redesign' || 'region' =>
              ('部位与修改描述', '描述已指定范围内的改动，例如给左侧口袋加藏蓝嵌条'),
            _ => null,
          }
        : null;
    final field = WorkField(
      {
        ...f,
        if (w.toolId == 'batch-tryon' && id == 'pairing')
          'options': ['自动配对', ...?f['options'] as List?],
        if (w.toolId == 'tryon' && id == 'customScope') 'label': '部位说明',
        if (w.toolId == 'swatch' && id == 'mix')
          'optionLabels': swatchMixLabels,
        if (w.toolId == 'swatch' && id == 'stripeSteps') 'label': '条纹换色间隔（行）',
        if ((w.toolId == 'style-blend' && id == 'blendMode') ||
            (w.isModelFitting && id == 'modelMode'))
          'inlineChoices': true,
        if (w.tool['outputKind'] != null) 'searchable': true,
        if (brief != null) ...{'label': brief.$1, 'hint': brief.$2},
        if (w.toolId == 'pattern-transfer' && id == 'style')
          'options': {
            ...?f['options'] as List?,
            '跟随风格参考图',
          }.toList(),
        if (w.toolId == 'palette-extract' && id == 'samplingArea')
          'optionLabels': {'包含整个画面': '包含当前画面'},
        if (w.toolId == 'cutout' && id == 'colorHint') ...{
          'label': '主体颜色提示',
          'hint': w.params['maskMode'] == '保留背景'
              ? '例如酒红色外套。该颜色用于识别要移除的主体'
              : '例如酒红色外套。该颜色用于识别要保留的主体',
        },
        if (w.toolId == 'detail-page' && id.startsWith('screenBrief') &&
            w.params['copyMode'] == '留白，后期排字')
          'hint': '填写本屏的主视觉、取景和留白位置',
        if (w.toolId == 'production' && id == 'sizes') ...{
          'type': 'multiselect',
          'options': catalog!.sizeCharts[w.params['chartId']]['sizes'],
        },
        if (w.toolId == 'outfit' &&
            w.mode == 'series' &&
            id == 'paletteDirection')
          'label': '系列配色方向',
        if (w.toolId == 'outfit' && w.mode == 'outfit' && id == 'targets')
          'type': 'select',
      },
      w.params[id],
      (v) {
        if (w.toolId == 'batch-tryon' && id == 'pairing' && v != w.params[id])
          w.params.remove('_omittedFittingPairs');
        if (w.toolId == 'hero-optimize' && id == 'optimizations') {
          final options = v.toString().split(',');
          if (options.contains('纯白背景') && options.contains('场景展示')) {
            final previous = w.params[id].toString().split(',');
            options.remove(previous.contains('场景展示') ? '场景展示' : '纯白背景');
          }
          v = options.join(',');
        }
        if (w.toolId == 'pattern-generate') {
          final incompatible = switch (id) {
            'texture' => [
              ('写实', ['线稿', '单线白描']),
            ],
            'palette' => [
              ('单色', ['双色撞色', '高饱和撞色', '白底彩花']),
              ('低饱和莫兰迪', ['高饱和撞色']),
            ],
            'layout' => [
              ('疏密紧凑', ['稀疏散点']),
            ],
            _ => <(String, List<String>)>[],
          };
          if (incompatible.isNotEmpty) {
            final selected = <String>{};
            for (final option in v.toString().split(',')) {
              for (final (choice, alternatives) in incompatible) {
                if (choice == option) selected.removeAll(alternatives);
                if (alternatives.contains(option)) selected.remove(choice);
              }
              if (option.isNotEmpty) selected.add(option);
            }
            v = selected.join(',');
          }
        }
        if (w.toolId == 'pattern-recolor' && id == 'paletteDirection')
          w.params['_paletteSourceChosen'] = true;
        if (w.toolId == 'pattern-transfer' && id == 'style')
          w.params['_styleSourceChosen'] = true;
        w.params[id] = v;
        if (w.usesSketchGarment && id == 'presentation') {
          reconcileSketchPresentation(w);
        }
        if (w.usesSketchGarment &&
            id == 'colorDetail' &&
            v != w.params['garmentColor']) {
          w.params.remove('garmentColor');
        }
        if (w.toolId == 'production') {
          markProductionManualFields(w, [id]);
          if (id == 'chartId')
            w.params['sizes'] = catalog!.sizeCharts[v]['base'];
          if (id == 'fit') {
            final ease = catalog!.easePresets[v] as Json;
            final manual = (w.params['_productionManualFields'] as List?) ?? [];
            for (final e in ease.entries) {
              final key = '${e.key}Ease';
              if (!manual.contains(key)) w.params[key] = e.value;
            }
            revision++;
          }
          unconfirmProduction(w);
        }
        changed();
      },
      key: ValueKey('${w.id}/$id/$revision'),
      expandMultiline: w.toolId == 'production',
      focusNode: inputLinks.field(id),
    );
    final fieldNote = switch ((w.toolId, id)) {
      ('hero-optimize', 'optimizations') when w.fixedHeroBackground =>
        '纯白背景固定，可用自然阴影和主体留白调整商品展示。',
      ('local-redesign' || 'region', 'preserve') => w.localScopeConflict,
      ('pattern-generate', 'transfer') when w.params['transfer'] == '线稿提取' =>
        '从参考图描出原有线条，上传图案后即可生成。',
      ('pattern-extract', 'extractMode') when
          ['去色线稿', '平面原稿描线'].contains(w.params['extractMode']) =>
        '点原图右侧的裁剪图标，可指定要描线的纹样区域。',
      ('lineart-extract', 'lineDetail') when w.params['lineDetail'] == '仅外轮廓' =>
        '用提取范围选择整套、上衣或下装。成图只描绘外轮廓。',
      ('scene-swap', 'lightingBlend') when w.params['lightingBlend'] == '保留原片光色' =>
        '只替换背景与接地阴影，保留主体的肤色、衣物原色和原片光向。',
      ('pattern-drape', 'density') when w.files['mask']?.isNotEmpty == true =>
        '花型只应用在蒙版白区。',
      ('series-design', 'inherit') => '锁定配色或材质后，沿用母款对应特征。',
      ('detail-page', 'copyMode') when w.params['copyMode'] == '留白，后期排字' =>
        '成图预留文字区域，提交的逐屏要求用于安排画面与排版。',
      ('palette-extract', 'samplingArea') =>
        '若已裁切原图，将在裁切后的画面中取色。',
      _ => null,
    };
    if (fieldNote != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: StudioStyle.itemGap,
        children: [
          field,
          Text(
            fieldNote,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: id == 'preserve' ? Theme.of(context).colorScheme.error : null,
            ),
          ),
        ],
      );
    }
    if (w.toolId == 'pattern-recolor' &&
        id == 'inkPairs' &&
        w.source?.loaded == true) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          field,
          TextButton.icon(
            icon: const Icon(Icons.colorize),
            label: const Text('从图案取色并指定替换色'),
            onPressed: busy
                ? null
                : () async {
                    final source = w.source!;
                    final ink = await sampleGarmentColor(
                      context,
                      source,
                      title: '在图案上点选原色',
                    );
                    if (ink == null ||
                        !mounted ||
                        work != w ||
                        w.source != source)
                      return;
                    final hex = await showDialog<String>(
                      context: context,
                      builder: (_) => RecolorPicker(
                        label: '替换为',
                        initial: ink,
                        presets: records(
                          catalog!.colors['MANUAL_COLOR_PRESETS'],
                        ),
                      ),
                    );
                    if (hex == null ||
                        !mounted ||
                        work != w ||
                        w.source != source)
                      return;
                    final lines = (w.params[id] ?? '')
                        .toString()
                        .split(RegExp(r'[\n,，;；]+'))
                        .map((line) => line.trim())
                        .where((line) => line.isNotEmpty)
                        .toList();
                    final index = lines.indexWhere(
                      (line) => RegExp(
                        '^${ink}\\s*(?:→|->)',
                        caseSensitive: false,
                      ).hasMatch(line),
                    );
                    if (index >= 0) {
                      lines[index] = '$ink → $hex';
                    } else {
                      if (lines.length >= 24) {
                        announce(context, '最多可替换 24 组颜色');
                        return;
                      }
                      lines.add('$ink → $hex');
                    }
                    w.params[id] = lines.join('\n');
                    revision++;
                    changed();
                  },
          ),
        ],
      );
    }
    if (w.toolId == 'tryon' && id == 'presentation' && w.params[id] == '模特上身') {
      final model = w.files['modelImage']?.firstOrNull;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: StudioStyle.itemGap,
        children: [
          field,
          StudioListRow(
            child: ListTile(
              leading: model == null
                  ? const Icon(Icons.person_outline)
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(
                        model.file.bytes,
                        width: 36,
                        height: 48,
                        fit: BoxFit.cover,
                      ),
                    ),
              title: const Text('模特库'),
              subtitle: Text(
                model?.file.name.replaceFirst(RegExp(r'\.webp$'), '') ??
                    '选择模特（可选）',
              ),
              onTap: busy
                  ? null
                  : () => run(() => addLibraryModel(w, 'modelImage')),
              trailing: model == null
                  ? const Icon(Icons.chevron_right)
                  : IconButton(
                      tooltip: '移除模特参考',
                      icon: const Icon(Icons.close),
                      onPressed: busy
                          ? null
                          : () {
                              w.files.remove('modelImage');
                              changed();
                            },
                    ),
            ),
          ),
          posePicker(w),
        ],
      );
    }
    if (w.toolId == 'tryon' && id == 'customScope') {
      final image = w.source;
      final cropKey = '_crop:garment:${image?.id}';
      final area = selectedArea(w.params[cropKey]);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: StudioStyle.itemGap,
        children: [
          Wrap(
            spacing: StudioStyle.itemGap,
            runSpacing: StudioStyle.itemGap,
            children: [
              for (final name in ['袖口与下摆', '口袋', '前片', '后片'])
                ChoiceChip(
                  label: Text(name),
                  selected: w.params[id] == name,
                  onSelected: busy
                      ? null
                      : (selected) {
                          w.params[id] = selected ? name : '';
                          w.params.remove(cropKey);
                          revision++;
                          changed();
                        },
                ),
            ],
          ),
          field,
          if (image != null)
            WorkbenchActions(
              children: [
                button(
                  area == null ? '在款式图上标出衣片' : '调整衣片选区',
                  Icons.crop_free,
                  busy ? null : () => run(() => crop(image, 'garment')),
                ),
                if (area != null)
                  button(
                    '清除选区',
                    Icons.clear,
                    busy
                        ? null
                        : () {
                            w.params.remove(cropKey);
                            changed();
                          },
                  ),
              ],
            ),
          if (area != null && image != null) InputCropPreview(image, area),
        ],
      );
    }
    if (w.tool['outputKind'] != null &&
        ['lightColor', 'colorHint', 'colors'].contains(id)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          field,
          TextButton.icon(
            icon: const Icon(Icons.palette_outlined),
            label: Text(id == 'colors' ? '添加颜色' : '打开选色板'),
            onPressed: () async {
              final current = w.params[id]?.toString().trim() ?? '';
              final hex = await showDialog<String>(
                context: context,
                builder: (_) => RecolorPicker(
                  label: f['label'],
                  initial: RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(current)
                      ? current
                      : '#FFFFFF',
                  presets: records(catalog!.colors['MANUAL_COLOR_PRESETS']),
                ),
              );
              if (hex == null || !mounted || work != w) return;
              w.params[id] = id == 'colors' && current.isNotEmpty
                  ? '$current、$hex'
                  : hex;
              revision++;
              changed();
            },
          ),
        ],
      );
    }
    if (id != 'creativePrompt' || w.tool['outputKind'] == null || brief != null)
      return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        field,
        StudioPromptActions(
          api: widget.api,
          text: w.params[id]?.toString() ?? '',
          apply: (text) {
            if (!mounted || w != work) return;
            w.params[id] = text;
            revision++;
            changed();
          },
        ),
      ],
    );
  }

  Widget catalogView() => ToolDirectory(
    api: widget.api,
    refresh: refreshVisibility,
    tools: catalog!.directoryTools,
    search: directorySearch,
    onManageFavorites: manageFavorites,
    icons: _icons,
    onOpen: busy
        ? null
        : (id) => run(() async {
            await ensureEditor();
            if (!mounted || !widget.visible || activeSection != 1) return;
            if (!workspaceLoaded) throw const FormatException('工作页暂时无法载入，请重试');
            await chooseTool(id);
          }),
  );
}

class _Wipe extends CustomClipper<Rect> {
  final double position;
  const _Wipe(this.position);
  @override
  Rect getClip(Size s) =>
      Rect.fromLTRB(s.width * position, 0, s.width, s.height);
  @override
  bool shouldReclip(_Wipe old) => old.position != position;
}
