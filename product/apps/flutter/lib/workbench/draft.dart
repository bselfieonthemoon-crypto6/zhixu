import 'series_item_briefs.dart';
import 'single_design_prompt.dart';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../studio_api.dart';
import '../image_input.dart';
import '../task_policy.dart' show taskAllows, taskActionReason;
import 'yarn_ticket.dart';
import 'fabric_recipe.dart';

typedef Json = Map<String, dynamic>;

/// Identifies the control that can resolve an invalid submission.
const tryonMarkedPanel = '款式图中框选的衣片';

enum WorkInputTarget {
  image,
  imageChoice,
  field,
  region,
  elementReference,
  detailReference,
  colorRules,
  measurement,
  fabricBounds,
}

class WorkInputIssue extends FormatException {
  final WorkInputTarget target;
  final String control, action;
  const WorkInputIssue(String message, this.target, this.control, this.action)
    : super(message);
}

const workAssets = 'assets/workbench/';
List<Json> records(dynamic list) => List<Json>.from(list ?? const []);
bool galleryImageRemoved(Json item) =>
    item['galleryState'] == 'trashed' || item['galleryState'] == 'purged';

class WorkCatalog {
  final List<Json> _definitions;
  List<Json> _studioTools = [];
  Map<String, Json> _presentation = {};
  Map<String, String> _aliases = _legacyAliases;
  Map<String, String>? _publishedEntries;
  String _cardId(String id) => _aliases[id] ?? id;
  Json _displayTool(Json tool) {
    final named = _namedEditor(tool);
    final display = _presentation[_cardId(tool['id'])];
    return display == null ? named : {...named, ...display};
  }

  Map<(String, String), Json>? _operationPrices;
  String? submissionHold(String tool, String operation) {
    final prices = _operationPrices;
    if (prices == null) return null;
    final price = prices[(tool, operation)];
    if (price?['unitPrice'] == null) return '待定价';
    return price?['enabled'] == true ? null : '提交已暂停';
  }

  Set<String> hiddenToolIds = {};
  Iterable<Json> get allTools => _definitions.followedBy(_studioTools);
  List<Json> get tools =>
      allTools.where((t) => !hiddenToolIds.contains(t['id'])).toList();
  // Execution IDs remain addressable for pricing, old workspaces and task history.
  static const _legacyAliases = {
    'knit': 'revision',
    'local-redesign': 'region',
    'angle-display': 'photo',
    'virtual-fitting': 'dynamic-tryon',
  };
  static const _editorNames = {'region': '局部改款', 'photo': '商品多视角拍摄'};
  String directoryId(String id) {
    final published = _publishedEntries;
    if (published != null) return published[_cardId(id)] ?? id;
    final editor = _aliases[id];
    return editor != null &&
            !hiddenToolIds.contains(id) &&
            tools.any((t) => t['id'] == editor)
        ? editor
        : id;
  }

  List<Json> get directoryTools {
    final published = _publishedEntries;
    if (published != null) {
      final available = {for (final t in tools) t['id']: t};
      return [
        for (final id in published.values)
          if (available[id] case final entry?) _displayTool(entry),
      ];
    }
    final cards = [
      for (final tool in tools)
        if (directoryId(tool['id']) == tool['id']) _displayTool(tool),
    ];
    if (_presentation.isNotEmpty) {
      cards.sort(
        (a, b) => (a['directoryOrder'] as int? ?? _presentation.length)
            .compareTo(b['directoryOrder'] as int? ?? _presentation.length),
      );
    }
    return cards;
  }

  bool get hasBothRedesignTools =>
      ['revision', 'knit'].every((id) => tools.any((t) => t['id'] == id));

  Json _namedEditor(Json tool) {
    if (['revision', 'knit'].contains(tool['id']) && hasBothRedesignTools) {
      return {...tool, 'name': '服装改款', 'summary': '全品类 / 毛织改款'};
    }
    if (tool['id'] == 'region') {
      final local = _studioTools
          .where((t) => t['id'] == 'local-redesign')
          .firstOrNull;
      if (local != null && !hiddenToolIds.contains('local-redesign')) {
        tool = {
          ...tool,
          'inputs': [
            ...records(tool['inputs']),
            ...records(local['inputs']).where((s) => s['id'] != 'garment'),
          ],
          'fields': [...records(tool['fields']), ...records(local['fields'])],
        };
      }
    }
    final name = _editorNames[tool['id']] ?? _editorNames[_aliases[tool['id']]];
    return name == null ? tool : {...tool, 'name': name};
  }

  String? get defaultTool => hiddenToolIds.contains('elements')
      ? (tools.firstOrNull?['id'] as String?)
      : 'elements';
  final Json recipes, colors, sizeCharts, easePresets;
  WorkCatalog(Json data)
    : _definitions = records(data['tools']),
      recipes = data['recipes'],
      colors = data['colors'],
      sizeCharts = data['sizeCharts'],
      easePresets = data['easePresets'];
  static Future<WorkCatalog> load([StudioApi? api]) async {
    final catalog = WorkCatalog(
      jsonDecode(await rootBundle.loadString('${workAssets}catalog.json')),
    );
    if (api != null) await catalog.refresh(api);
    return catalog;
  }

  Future<void> refresh(StudioApi api) async {
    final response = await api
        .get('/catalog')
        .timeout(const Duration(seconds: 8));
    final groups = response['directory']?['categories'];
    if (groups is List) {
      final aliases = response['directory']?['aliases'];
      _aliases = aliases is Map
          ? Map<String, String>.from(aliases)
          : _legacyAliases;
      final published = <String, String>{};
      final entries = <String, Json>{};
      for (final group in records(groups)) {
        for (final entry in records(group['tools'])) {
          if (entry['entryId'] case final String executable)
            published[entry['id']] = executable;
          entries[entry['id']] = {
            'name': entry['name'],
            'summary': entry['summary'],
            'description': entry['description'],
            'category': group['name'],
            'directoryOrder': entries.length,
            if (entry['cover'] is String) 'cover': entry['cover'],
            if (entry['searchAliases'] is List)
              'searchAliases': entry['searchAliases'],
          };
        }
      }
      _presentation = entries;
      _publishedEntries = aliases is Map ? published : null;
    }
    final pages = response['studioTools'];
    if (pages is List) _studioTools = records(pages);
    if (response.containsKey('prices')) {
      _operationPrices = {
        for (final tool in records(response['prices']?['tools']))
          for (final price in records(tool['operations']))
            (tool['id'] as String, price['operation'] as String): price,
      };
    }
    final hidden = response['hiddenToolIds'];
    if (hidden is List) hiddenToolIds = hidden.whereType<String>().toSet();
  }

  Json tool(String id) =>
      _displayTool(allTools.firstWhere((v) => v['id'] == id));
}

typedef _ImagePixels = ({PickedFileData file, double aspect, String digest});

// Page-local image notes share one download and one decoded image descriptor.
class _ImageContent {
  _ImagePixels? pixels;
  Future<WorkImage?> Function()? loader;
  Future<bool>? loading;
  _ImageContent(this.pixels, this.loader);

  Future<bool> resolve() async {
    if (loader == null) return pixels != null;
    return loading ??= _load().whenComplete(() => loading = null);
  }

  Future<bool> _load() async {
    final image = await loader!();
    pixels = image?._content.pixels;
    loader = null;
    return pixels != null;
  }
}

class WorkImage {
  final String id, name, mime;
  final String? galleryId, assetKey;
  final String? _storedDigest;
  final _ImageContent _content;
  String description = '';

  PickedFileData get file => _content.pixels!.file;
  double get aspect => _content.pixels!.aspect;
  String get digest => _storedDigest ?? _content.pixels!.digest;
  bool get loaded => _content.pixels != null;
  Future<bool> load() => _content.resolve();

  WorkImage(PickedFileData file, double aspect, {String? id, this.assetKey})
    : id = id ?? const Uuid().v4(),
      name = file.name,
      mime = file.mime,
      galleryId = file.galleryId,
      _storedDigest = null,
      _content = _ImageContent((
        file: file,
        aspect: aspect,
        digest: sha256.convert(file.bytes).toString(),
      ), null);
  WorkImage.stored({
    required this.id,
    required this.name,
    required this.mime,
    this.assetKey,
    this.galleryId,
    String? digest,
    required Future<WorkImage?> Function() load,
  }) : _storedDigest = digest,
       _content = _ImageContent(null, load);

  WorkImage.withDescription(WorkImage image, String note)
    : id = image.id,
      name = image.name,
      mime = image.mime,
      galleryId = image.galleryId,
      _content = image._content,
      _storedDigest = image._storedDigest,
      assetKey = image.assetKey {
    description = note;
  }

  static Future<WorkImage> read(
    PickedFileData file, {
    String? id,
    String? assetKey,
  }) async {
    return WorkImage(
      file, await studioInputAspect(file.bytes), id: id, assetKey: assetKey,
    );
  }

  static Future<WorkImage> sample(String key, String name, {String? id}) async {
    final data = await rootBundle.load('$workAssets$key.webp');
    return read(
      PickedFileData(
        name,
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        'image/webp',
      ),
      id: id,
      assetKey: key,
    );
  }

  Json describe(String role, int index) => {
    'inputId': id,
    'role': role,
    'ordinal': index,
    'sha256': digest,
    'bytes': file.bytes.length,
    'mime': file.mime,
  };
}

class Selection {
  final String id;
  ui.Rect box;
  String note;
  WorkImage? reference;
  Selection(this.box, this.note, {String? id, this.reference})
    : id = id ?? const Uuid().v4();
  Selection copy() => Selection(box, note, id: id, reference: reference);
  Json get json => {
    'id': id,
    'x': box.left,
    'y': box.top,
    'width': box.width,
    'height': box.height,
    'note': note,
    if (reference != null) 'referenceImageId': reference!.id,
  };
}

const photoStandardShots = ['正面', '背面', '侧面', '领口', '袖口', '下摆', '面料'];

class WorkDraft {
  static const sketchFabricPrompt = '沿线稿保留裁片结构，表现参考面料可见的织纹、厚薄与垂感。';
  List<String> get photoShots {
    const aliases = {
      'front': '正面',
      '正面图': '正面',
      'back': '背面',
      '背面图': '背面',
      'side': '侧面',
      '侧面图': '侧面',
      'neck': '领口',
      '领口细节': '领口',
      'cuff': '袖口',
      'hem': '下摆',
      'fabric': '面料',
    };
    final value = params[toolId == 'angle-display' ? 'angles' : 'views'];
    return (value ?? '')
        .toString()
        .split(RegExp('[,，]'))
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .map((v) => aliases[v] ?? v)
        .toSet()
        .toList();
  }

  String get photoSubmissionToolId =>
      toolId == 'photo' &&
          photoShots.any((s) => !photoStandardShots.contains(s))
      ? 'angle-display'
      : toolId;

  final String id;
  Json _tool;
  Json get tool => _tool;
  void refreshDirectory(WorkCatalog catalog) {
    if (!catalog.allTools.any((t) => t['id'] == toolId)) return;
    final next = catalog.tool(toolId);
    if (title == _tool['name']) title = next['name'];
    _tool = next;
    for (final field in records(next['fields'])) {
      params.putIfAbsent(field['id'] as String, () => field['defaultValue']);
    }
  }

  String mode;

  bool get usesRedesignMethod => mode == 'silhouette' || mode == 'creative';

  void selectRedesignMode(
    WorkCatalog catalog,
    String nextMode, {
    String? method,
  }) {
    if (!['revision', 'knit'].contains(toolId)) return;
    final previous = toolId;
    mode = nextMode;
    if (!catalog.hasBothRedesignTools) return;
    final preferred = method ?? params['_redesignMethod'] ?? previous;
    params['_redesignMethod'] = preferred;
    final route = usesRedesignMethod && preferred == 'knit'
        ? 'knit'
        : 'revision';
    if (route == previous) return;
    _tool = catalog.tool(route);
    for (final field in records(tool['fields'])) {
      final id = field['id'];
      if (!params.containsKey(id) ||
          id == 'silhouetteSource' && params[id] != '上传参考图') {
        params[id] = field['defaultValue'];
      }
    }
  }

  final Json params;
  final Map<String, List<WorkImage>> files = {};
  List<Selection> selections = [];
  String? recipe;
  WorkImage? swatch;
  String title;
  bool pinned = false;
  int editedAt = 0;

  void markEdited() => editedAt = DateTime.now().microsecondsSinceEpoch;

  WorkDraft duplicate() {
    final copy = WorkDraft(tool)
      ..title = '$title 副本'
      ..mode = mode
      ..recipe = recipe;
    copy.params.addAll(Json.from(jsonDecode(jsonEncode(params))));
    final images = <String, WorkImage>{};
    WorkImage clone(WorkImage i) => images.putIfAbsent(
      i.id,
      () => WorkImage.withDescription(i, i.description),
    );
    for (final entry in files.entries) {
      copy.files[entry.key] = entry.value.map(clone).toList();
    }
    if (original != null) copy.original = clone(original!);
    if (swatch != null) copy.swatch = clone(swatch!);
    copy.selections = [
      for (final s in selections)
        Selection(
          s.box,
          s.note,
          id: s.id,
          reference: s.reference == null ? null : clone(s.reference!),
        ),
    ];
    return copy;
  }

  String get toolId => tool['id'];
  String get submissionToolId => switch (toolId) {
    'region' || 'local-redesign' => localSubmissionToolId,
    'photo' || 'angle-display' => photoSubmissionToolId,
    _ => toolId,
  };

  String get localSubmissionToolId {
    if (toolId != 'region') return toolId;
    final extended = records(
      tool['fields'],
    ).where((field) => field['id'] != 'annotations');
    final configured = extended.any(
      (field) =>
          params[field['id']] != null &&
          params[field['id']] != field['defaultValue'],
    );
    final savedText = [
      'creativePrompt',
      'parts',
      'brand',
      'preserve',
    ].any((key) => (params[key] ?? '').toString().trim().isNotEmpty);
    return configured ||
            savedText ||
            [
              'mask',
              'reference',
              'partReferences',
            ].any((role) => files[role]?.isNotEmpty == true)
        ? 'local-redesign'
        : 'region';
  }

  String get primaryRole => records(tool['inputs']).firstOrNull?['id'] ?? '';
  bool get usesSingleDesignSketch =>
      toolId == 'single-design' &&
      (mode == 'sketch' || mode == 'default' && files['sketch']?.isNotEmpty == true);

  String get singleDesignSketchPrompt {
    if (params['_singleDesignSketchPrompt'] case final String saved) return saved;
    if (mode != 'default' || !usesSingleDesignSketch) return '';
    // Older pages stored the generated text and any handwritten notes together.
    return singleDesignManualPrompt(
      params['creativePrompt']?.toString() ?? '',
      singleDesignAutomaticPrompt(tool, params),
    );
  }

  set singleDesignSketchPrompt(String value) =>
      params['_singleDesignSketchPrompt'] = value;

  void selectSingleDesignSource(String value) {
    if (mode == 'default') singleDesignSketchPrompt = singleDesignSketchPrompt;
    mode = value;
  }

  void clearSingleSketchLayers() {
    files.remove('_singleSketchAssets');
    params.remove('_singleSketchDocument');
  }

  bool get analysisOutput => tool['outputKind'] == 'analysis';
  WorkImage? original;
  WorkImage? get source =>
      toolId == 'single-design' && !usesSingleDesignSketch
      ? null
      : toolId == 'elements' && params['anchorMode'] == '回到原稿' && original != null
      ? original
      : files[primaryRole]?.firstOrNull;
  bool get usesSketchGarment =>
      toolId == 'sketch' && params['sketchWorkflow'] == 'garment-v1';
  void setSketchGarment(bool enabled) {
    if (toolId == 'sketch') {
      params['sketchWorkflow'] = enabled ? 'garment-v1' : 'legacy';
    }
  }

  String get noteKey => usesSketchGarment
      ? 'creativePrompt'
      : const {
              'elements': 'inputText',
              'region': 'annotations',
              'recolor': 'customPrompt',
              'revision': 'creativePrompt',
              'knit': 'creativePrompt',
            }[toolId] ??
            'notes';
  String get note => params[noteKey]?.toString() ?? '';
  WorkDraft(Json tool, {String? id})
    : _tool = tool,
      id = id ?? const Uuid().v4(),
      mode = tool['id'] == 'single-design'
          ? 'text'
          : (records(tool['modes']).firstOrNull?['id'] ?? 'default'),
      params = {
        for (final f in records(tool['fields'])) f['id']: f['defaultValue'],
        if (tool['id'] == 'batch-tryon' &&
            records(tool['fields']).any((f) =>
                f['id'] == 'pairing' && f['defaultValue'] == '顺序一对一'))
          'pairing': '自动配对',
        if (tool['id'] == 'sketch') ...{
          'sketchWorkflow': 'garment-v1',
          '_unifiedSketch': true,
          'analyzeStructure': false,
          'creativePrompt': '',
          'garmentColor': '',
          'sketchView': '自动判断',
          'referenceSubject': '面料特写',
        },
      },
      title = tool['name'];

  static final _legacyHomeTitle = RegExp(r'^新改款工作页( [0-9]+)?$');

  static String restoredTitle(String toolName, String savedTitle) {
    final match = _legacyHomeTitle.firstMatch(savedTitle);
    if (match != null) return '$toolName${match[1] ?? ''}';
    return savedTitle == '${toolName}工作页' ? toolName : savedTitle;
  }

  bool get usesGarmentReferences =>
      ['revision', 'knit'].contains(toolId) &&
      mode == 'silhouette' &&
      params['silhouetteSource'] == '上传参考图';

  void restoreParameters(Json saved) {
    params.addAll(saved);
    if (toolId == 'pattern-recolor' &&
        saved['_paletteSourceChosen'] != true &&
        params['paletteDirection'] != '精确色值替换' &&
        (saved['colors'] ?? '').toString().trim().isNotEmpty) {
      params['paletteDirection'] = '自定义';
    }
    if (toolId == 'dynamic-tryon' &&
        params.containsKey('modelMode') &&
        !saved.containsKey('modelMode')) {
      params['modelMode'] = '使用模特照片';
    }
    if (toolId == 'swatch' &&
        (saved['_fabricMethod'] ?? '探索') == '探索' &&
        !saved.containsKey('_compareGoal') &&
        records(tool['fields']).any(
          (f) =>
              !['notes', 'sampleSize'].contains(f['id']) &&
              saved.containsKey(f['id']) &&
              saved[f['id']] != f['defaultValue'],
        )) {
      params['_legacySwatch'] = true;
      params['_fabricMethod'] = '原探索';
    }
    if (toolId == 'photo' && saved['views'] is String)
      params['views'] = photoShots.join(',');
    if (toolId == 'sketch') {
      setSketchGarment(true);
      if (saved['sketchWorkflow'] != 'garment-v1') {
        params['creativePrompt'] = (saved['notes'] ?? '').toString().isNotEmpty
            ? saved['notes']
            : saved['creativePrompt'] ?? '';
        params['analyzeStructure'] = true;
        params['sketchView'] = saved['sketchView'] ?? '半幅前片 · 对称补全';
        params['referenceSubject'] = saved['referenceSubject'] ?? '只取上装';
      }
      const legacyFabricLine = '按面料参考还原颜色、纹理、光泽与垂感，沿线稿的衣片裁切并缝合，保留原版型。';
      final prompt = (params['creativePrompt'] ?? '').toString();
      final lines = prompt.split('\n');
      if (lines.any((line) => line.trim() == legacyFabricLine)) {
        final usePreset = params['_garmentPreset'] == '面料填充服装';
        params['creativePrompt'] = [
          if (usePreset) sketchFabricPrompt,
          ...lines.where((line) => line.trim() != legacyFabricLine),
        ].join('\n').trim();
      }
      if ((saved['garmentColor'] ?? '').toString().isNotEmpty &&
          !saved.containsKey('colorSource')) {
        params['colorSource'] = '自定义';
        params['colorDetail'] = saved['garmentColor'];
      }
    }
    if (['revision', 'knit'].contains(toolId)) {
      if (params['silhouetteSource'] == 'reference') {
        params['silhouetteSource'] = '上传参考图';
      } else if (params['silhouetteSource'] == 'preset') {
        final sourceField = records(
          tool['fields'],
        ).firstWhere((f) => f['id'] == 'silhouetteSource');
        params['silhouetteSource'] = sourceField['defaultValue'];
      }
    }
  }

  void importSeriesSettings(WorkDraft old) {
    const keys = {
      'garments': 'targets',
      'inherit': 'locks',
      'direction': 'strength',
      'styling': 'style',
      'season': 'season',
      'paletteDirection': 'paletteDirection',
      'presentation': 'presentation',
      'backgroundTheme': 'backgroundTheme',
      'backgroundMode': 'backgroundMode',
      'backgroundDensity': 'backgroundDensity',
      'backgroundNotes': 'backgroundNotes',
      'creativePrompt': 'notes',
    };
    for (final field in records(tool['fields'])) {
      final key = field['id'] as String;
      final value = old.params[keys[key]];
      if (value == null || value.toString().isEmpty) continue;
      final options = field['options'] as List?;
      if (options == null ||
          value.toString().split(',').every(options.contains))
        params[key] = value;
    }
  }

  bool matchesCondition(Json? definition) {
    final modes = definition?['modes'];
    if (modes is List && modes.isNotEmpty && !modes.contains(mode))
      return false;
    final when = definition?['when'];
    return when is! Map || when.entries.every((e) => params[e.key] == e.value);
  }

  bool get isModelFitting =>
      toolId == 'virtual-fitting' || toolId == 'dynamic-tryon';

  bool showInput(String k) {
    if (toolId == 'single-design' && k == 'sketch') return usesSingleDesignSketch;
    if (isModelFitting && params.containsKey('modelMode') && k == 'model')
      return params['modelMode'] == '使用模特照片';
    if (toolId == 'scene-swap' && k == 'background')
      return params['scene'] == '自定义';
    if (toolId == 'pattern-transfer' && k == 'styleReference')
      return params['style'] == '跟随风格参考图';
    if (toolId == 'pose-variants' && k == 'poseReference')
      return !usesTextPose;
    if (toolId == 'sketch' && k == 'model')
      return usesSketchGarment && params['presentation'] == '模特上身 · 正面';
    if (['knit', 'revision'].contains(toolId) &&
        ['styleImage', 'materialImage'].contains(k))
      return usesGarmentReferences;
    if (toolId == 'look' && k == 'modelImage')
      return params['modelMode'] == '参考人物';
    if (toolId == 'look' && k == 'sceneImage')
      return params['sceneMode'] == '参考场景';
    return matchesCondition(
      records(tool['inputs']).where((slot) => slot['id'] == k).firstOrNull,
    );
  }

  bool showField(String k) {
    if (usesSingleDesignSketch) return k == 'creativePrompt';
    if (toolId == 'detail-page' && k == 'productInfo' &&
        params['copyMode'] == '留白，后期排字') {
      return false;
    }
    if (toolId == 'elements' && k == 'elementPlacement' && selections.isNotEmpty)
      return false;
    if (toolId == 'hero-optimize' && k == 'creativePrompt' && fixedHeroBackground)
      return false;
    if (toolId == 'hero-optimize' && k == 'framing')
      return (params['optimizations'] ?? '')
          .toString()
          .split(',')
          .contains('居中构图');
    if (toolId == 'swatch' && fabricMethod != '原探索')
      return ['sampleSize', 'notes'].contains(k);
    if (toolId == 'pattern-generate' && params['transfer'] == '线稿提取')
      return k == 'transfer';
    if (k == 'creativePrompt' &&
        (toolId == 'pose-variants' && !usesTextPose ||
            isModelFitting && params['poseLibraryId'] != null ||
            toolId == 'lineart-extract' && params['lineDetail'] == '仅外轮廓' ||
            toolId == 'print-placement' && params['technique'] == '平面定位校样' ||
            toolId == 'seamless-repeat' && params['repeatType'] == '镜像四方连续' ||
            toolId == 'pattern-extract' &&
                ['平面原稿描线', '去色线稿'].contains(params['extractMode']))) {
      return false;
    }
    if (toolId == 'pattern-recolor') {
      if (k == 'colors') return params['paletteDirection'] == '自定义';
      if (k == 'creativePrompt' && params['paletteDirection'] == '精确色值替换')
        return false;
    }
    if (toolId == 'series-design') {
      final inherited = (params['inherit'] ?? '').toString().split(',');
      if (['paletteDirection', 'palettePlan'].contains(k) &&
          inherited.contains('配色')) {
        return false;
      }
      if (k == 'fabrics' && inherited.contains('材质')) return false;
    }
    if (usesSketchGarment && k == 'notes') return false;
    if (usesSketchGarment &&
        (files['reference'] ?? []).isEmpty &&
        (k == 'referenceSubject' ||
            k.startsWith('material') ||
            k.startsWith('pattern') ||
            k.startsWith('color')))
      return false;
    if (toolId == 'swatch' &&
        params['explorationMode'] == '粗细对照' &&
        k == 'gauge')
      return false;
    if (['knit', 'revision'].contains(toolId))
      return k == 'silhouetteSource'
          ? mode == 'silhouette'
          : k == 'creativePrompt'
          ? mode == 'creative'
          : true;
    if (toolId == 'sketch') {
      for (final d in ['material', 'pattern', 'color']) {
        if (k == '${d}Strength')
          return ['参考图', '自定义'].contains(params['${d}Source']);
        if (k == '${d}Detail') return params['${d}Source'] == '自定义';
      }
      if (k == 'patternScale')
        return ['参考图', '自定义'].contains(params['patternSource']);
    }
    if (toolId == 'recolor' && mode == 'manual' && k == 'colorStrategy')
      return false;
    if (toolId == 'recolor' &&
        ['useToneOverride', 'deepTone', 'lightTone'].contains(k))
      return mode == 'family' &&
          params['colorStrategy'] == '协调双色' &&
          (k == 'useToneOverride' || params['useToneOverride'] == true);
    if (toolId == 'tryon' && k == 'customScope')
      return params['scope'] == '指定部位';
    if (toolId == 'photo' && k == 'detailType')
      return (files['detail'] ?? []).isNotEmpty;
    if (toolId == 'white' && k == 'brightness' ||
        toolId == 'photo' && k == 'ratio' ||
        toolId == 'look' && k == 'aspectRatio')
      return false;
    if (toolId == 'look') {
      if (params['poseLibraryId'] != null && ['pose', 'poseSource'].contains(k))
        return false;
      if (k == 'modelType') return params['modelMode'] != '参考人物';
      if (['scene', 'time', 'lighting'].contains(k))
        return params['sceneMode'] != '参考场景';
      if (k == 'poseSource')
        return mode == 'single' && params['modelMode'] == '参考人物';
      if (k == 'pose')
        return mode == 'single' &&
            !(params['modelMode'] == '参考人物' &&
                params['poseSource'] == '保持参考人物原姿势');
      if (k == 'lookbookPreset') return mode == 'lookbook';
    }
    if (toolId == 'outfit') {
      if (k == 'strength') return mode == 'series';
      if (k == 'backgroundMode') return params['backgroundTheme'] != '默认白底';
      if (k == 'backgroundDensity')
        return params['backgroundTheme'] != '默认白底' &&
            params['backgroundMode'] == '白底点缀';
      if (k == 'backgroundNotes') return params['backgroundTheme'] == '自定义';
    }
    return matchesCondition(
      records(tool['fields']).where((field) => field['id'] == k).firstOrNull,
    );
  }

  Iterable<Json> get fields =>
      records(tool['fields']).where((f) => showField(f['id']));
  Iterable<Json> get slots => records(tool['inputs'])
      .where((v) => showInput(v['id']))
      .map(
        (v) => {
          ...v,
          if (usesSingleDesignSketch && v['id'] == 'sketch' ||
              toolId == 'pattern-transfer' && v['id'] == 'styleReference')
            'required': true,
          if (v['requiredWhen'] case final Map conditions
              when conditions.isNotEmpty &&
                  conditions.entries.every(
                    (e) =>
                        e.value is List &&
                        (e.value as List).contains(params[e.key]),
                  ))
            'required': true,
          if ((v['max'] as int? ?? 1) > 1) 'multiple': true,
          if (usesSketchGarment && v['id'] == 'sketch') 'label': '线稿图片',
          if (usesSketchGarment && v['id'] == 'reference') ...{
            'required': false,
            'hint': '参考面料颜色、纹理与垂感',
          },
          if (toolId == 'look' &&
              ['sceneImage', 'modelImage'].contains(v['id']))
            'required': true,
        },
      );
  WorkImage? get refImage => switch (toolId) {
    'region' => selections.firstOrNull?.reference,
    'elements' => files['elementReferenceImage']?.firstOrNull,
    'recolor' => swatch,
    _ => null,
  };
  Future<void> applyRecipe(String key, Json r) async {
    final reference = await WorkImage.sample(r['ref'], r['refname']);
    recipe = key;
    params[noteKey] = r['note'];
    selections = [
      for (final a in r['boxes'])
        Selection(
          ui.Rect.fromLTWH(
            (a[0] as num).toDouble(),
            (a[1] as num).toDouble(),
            (a[2] as num).toDouble(),
            (a[3] as num).toDouble(),
          ),
          r['note'],
        ),
    ];
    if (toolId == 'region') {
      for (final box in selections) {
        box.reference = reference;
      }
    }
    if (toolId == 'elements') {
      reference.description = r['refname'];
      files['elementReferenceImage'] = [reference];
    }
    if (toolId == 'revision') {
      mode = 'silhouette';
      params['silhouetteSource'] = '上传参考图';
      files['styleImage'] = [reference];
    }
    if (toolId == 'recolor') {
      swatch = reference;
      mode = 'manual';
      params['replacements'] = jsonEncode([
        {'sourceColor': '#E9E1D0', 'targetColor': r['color']},
      ]);
    }
  }

  int get outputCount {
    if (['revision', 'knit'].contains(toolId))
      return usesGarmentReferences ? 1 : 6;
    if (toolId == 'photo' || toolId == 'angle-display')
      return photoShots.length;
    if (toolId == 'look' && mode == 'lookbook')
      return '${params['lookbookPreset']}'.startsWith('秀场走秀') ? 3 : 4;
    return tool['outputCount'] ?? 1;
  }

  Json get yarnSpecs {
    final output = <String, dynamic>{};
    final tickets = params['_yarnTickets'] as Map? ?? {};
    for (final yarn in files['yarns'] ?? <WorkImage>[]) {
      final text = yarnSpecification(yarn.description, tickets[yarn.id]);
      if (text.isNotEmpty) output[yarn.id] = text;
    }
    return output;
  }

  String get fabricMethod => params['_fabricMethod'] ?? '探索';
  Json get fabricSettings =>
      params.putIfAbsent('_fabric:$fabricMethod', () => <String, dynamic>{});
  String get compareGoal {
    final requested = params['_compareGoal'] ?? '比较织法';
    return requested == '比较配纱' && (files['yarns'] ?? []).length < 2
        ? '比较织法'
        : requested;
  }

  Json get fixedFabric =>
      buildFabricRecipe(fabricMethod == '探索' ? '针织' : fabricMethod, {
        ...fabricSettings,
        if (fabricMethod == '探索' &&
            (compareGoal == '比较配纱' || (files['yarns'] ?? []).length < 2))
          'pattern': '一起织',
      }, (files['yarns'] ?? []).map((im) => im.id).toList());

  bool sameYarns(dynamic spec) {
    if (spec == null || spec['toolId'] != 'swatch') return false;
    final previous = records(
      spec['inputs'],
    ).where((i) => i['role'] == 'yarns').map((i) => i['inputId']).join('|');
    final raw = spec['parameters']['fabricRecipe'];
    final saved = readFabricRecipe(raw);
    final matchesRecipe = fabricMethod == '原探索'
        ? raw == null
        : saved != null &&
              jsonEncode(
                    buildFabricRecipe(
                      saved['method'],
                      editFabricRecipe(saved),
                      [
                        for (final yarn in records(saved['yarns']))
                          yarn['id'] as String,
                      ],
                    ),
                  ) ==
                  jsonEncode(fixedFabric);
    return matchesRecipe &&
        spec['parameters']['compareGoal'] ==
            (fabricMethod == '探索' ? compareGoal : null) &&
        previous.isNotEmpty &&
        previous == (files['yarns'] ?? []).map((i) => i.id).join('|') &&
        spec['parameters']['yarnSpecs'] == jsonEncode(yarnSpecs);
  }

  bool get usesTextPose =>
      toolId == 'pose-variants' &&
      (params['_poseRequestSource'] == 'text' ||
          params['_poseRequestSource'] == null &&
              !hasPoseReference &&
              (params['creativePrompt'] ?? '').toString().trim().isNotEmpty);

  bool get hasPoseReference =>
      files['poseReference']?.isNotEmpty == true ||
      ((params['poseLibraryIds'] ?? params['poseLibraryId'] ?? '') as String)
          .isNotEmpty;

  bool get fixedHeroBackground =>
      (params['optimizations'] ?? '').toString().split(',').contains('纯白背景');

  bool get usesUploadedPose =>
      toolId == 'pose-variants' &&
      !usesTextPose &&
      files['poseReference']?.isNotEmpty == true &&
      !(params['_preferLibraryPoses'] == true &&
          (params['poseLibraryIds'] ?? params['poseLibraryId'] ?? '') != '');

  String? get localScopeConflict {
    final parts = (params['parts'] ?? '').toString().split(',');
    final preserve = (params['preserve'] ?? '').toString().split(',');
    final clashes = [
      if (parts.contains('领口') && preserve.contains('领型')) '领口与领型',
      if (parts.contains('口袋') && preserve.contains('口袋')) '口袋',
    ];
    return clashes.isEmpty
        ? null
        : '${clashes.join('、')}同时被设为改款与保留，请调整选项。';
  }

  String get fittingPairing {
    final choice = params['pairing'] as String? ?? '自动配对';
    if (choice != '自动配对') return choice;
    final garments = files['garment']?.length ?? 0;
    final models = files['model']?.length ?? 0;
    if (garments == 1 && models > 1) return '一件服装×多模特';
    if (models == 1 && garments > 1) return '多服装×一个模特';
    return '顺序一对一';
  }

  /// The sequence matches the batch workflow's quoted output order.
  ({List<(WorkImage, WorkImage)> pairs, String? issue}) get fittingPlan {
    final garments = files['garment'] ?? <WorkImage>[];
    final models = files['model'] ?? <WorkImage>[];
    final pairing = fittingPairing;
    if (garments.isEmpty || models.isEmpty) {
      return (pairs: [], issue: garments.isEmpty ? '请添加服装图' : '请添加模特照片');
    }
    if (pairing == '顺序一对一') {
      if (garments.length != models.length) {
        return (pairs: [], issue: params['pairing'] == '自动配对'
            ? '服装与模特数量不同。可调整数量以按顺序配对，或选择全部组合后勾选所需配对。'
            : '顺序配对需要相同数量的服装和模特');
      }
      return (
        pairs: [
          for (var i = 0; i < garments.length; i++) (garments[i], models[i]),
        ],
        issue: null,
      );
    }
    if (pairing == '一件服装×多模特' && garments.length != 1)
      return (pairs: [], issue: '此配对方式只使用一件服装');
    if (pairing == '多服装×一个模特' && models.length != 1)
      return (pairs: [], issue: '此配对方式只使用一位模特');
    return (
      pairs: [
        for (final g in garments)
          for (final m in models) (g, m),
      ],
      issue: null,
    );
  }

  static String fittingPairKey((WorkImage, WorkImage) pair) =>
      jsonEncode([pair.$1.id, pair.$2.id]);

  Set<String> get omittedFittingPairs =>
      (params['_omittedFittingPairs'] as List? ?? [])
          .whereType<String>()
          .toSet();

  void selectFittingPair((WorkImage, WorkImage) pair, bool selected) {
    final omitted = omittedFittingPairs;
    selected
        ? omitted.remove(fittingPairKey(pair))
        : omitted.add(fittingPairKey(pair));
    params['_omittedFittingPairs'] = omitted.toList();
  }

  Json spec(String operation) {
    final localId = localSubmissionToolId;
    final local = localId == 'local-redesign';
    final boxed = toolId == 'region' && !local;
    final baseOnly =
        toolId == 'elements' &&
        [
          'analyze',
          'refresh',
          'hd',
          'preview_hd',
          'preview_edit',
        ].contains(operation);
    final tryonModel = toolId == 'tryon' && params['presentation'] == '模特上身';
    final activeSlots =
        <Json>[
          ...slots,
          if (tryonModel) {'id': 'modelImage', 'label': '模特'},
        ].where(
          (s) =>
              !(usesSketchGarment &&
                  operation == 'analyze' &&
                  s['id'] == 'model') &&
              !(toolId == 'pose-variants' &&
                  s['id'] == 'poseReference' &&
                  !usesUploadedPose) &&
              !(baseOnly && s['id'] == 'elementReferenceImage'),
        );
    for (final slot in activeSlots) {
      if (slot['required'] == true && (files[slot['id']] ?? []).isEmpty)
        throw WorkInputIssue(
          '请添加${slot['label']}',
          WorkInputTarget.image,
          slot['id'],
          '添加${slot['label']}',
        );
    }
    final p = <String, dynamic>{
      for (final f in fields)
        if (toolId != 'single-design' &&
            (!boxed || f['id'] == 'annotations') &&
            (!local || f['id'] != 'annotations'))
          f['id']: params[f['id']],
    };
    if (toolId == 'single-design') {
      final text = params['creativePrompt']?.toString().trim() ?? '';
      p['creativePrompt'] = usesSingleDesignSketch
          ? singleDesignSketchPrompt.trim()
          : text.isEmpty && mode == 'default'
          ? singleDesignAutomaticPrompt(tool, params)
          : text;
    }
    if (toolId == 'series-design' && p.containsKey('itemBriefs')) {
      final selected = (p['garments'] as String? ?? '').split(',');
      final entries = readSeriesItemBriefs(p['itemBriefs'] as String? ?? '');
      entries.removeWhere((key, _) => !selected.contains(key));
      p['itemBriefs'] = writeSeriesItemBriefs(entries);
    }
    if (toolId == 'pose-variants' &&
        !usesTextPose &&
        !usesUploadedPose &&
        params['poseLibraryIds'] != null) {
      p['poseLibraryIds'] = params['poseLibraryIds'];
      p['poseLibraryLabel'] = params['poseLibraryLabel'] ?? '';
    }
    if ((toolId == 'look' && mode == 'single' ||
            tryonModel ||
            tool['poseLibrary'] == true) &&
        !usesTextPose &&
        !usesUploadedPose &&
        params['poseLibraryId'] != null &&
        ['generate', 'retry'].contains(operation)) {
      p['poseLibraryId'] = params['poseLibraryId'];
      if (params['poseLibraryLabel'] != null)
        p['poseLibraryLabel'] = params['poseLibraryLabel'];
    }
    if (local && files['partReferences']?.isNotEmpty == true) {
      final refs = files['partReferences']!;
      if (refs.any((ref) => ref.description.trim().isEmpty))
        throw const WorkInputIssue(
          '请注明每张参考图对应的部位和要求',
          WorkInputTarget.detailReference,
          'note',
          '填写部位说明',
        );
      p['partBriefs'] = jsonEncode([
        for (final ref in refs)
          {'imageId': ref.id, 'description': ref.description.trim()},
      ]);
    }
    if (local && selections.isNotEmpty) {
      for (final (firstIndex, first) in selections.indexed) {
        for (final (secondIndex, second) in selections.indexed.skip(firstIndex + 1)) {
          if (first.note.trim() == second.note.trim() &&
              first.reference?.id == second.reference?.id) {
            continue;
          }
          final overlap = first.box.intersect(second.box);
          if (overlap.width > .00001 && overlap.height > .00001) {
            throw WorkInputIssue(
              '选区 ${firstIndex + 1} 和 ${secondIndex + 1} 重叠，且修改要求不同。',
              WorkInputTarget.region,
              second.id,
              '调整选区或统一说明',
            );
          }
        }
      }
      p['regionNotes'] = jsonEncode([
        for (final selection in selections)
          {
            'x': selection.box.left,
            'y': selection.box.top,
            'width': selection.box.width,
            'height': selection.box.height,
            'note': selection.note,
            if (selection.reference != null)
              'referenceImageId': selection.reference!.id,
          },
      ]);
    }
    if (toolId == 'single-design' &&
        !usesSingleDesignSketch &&
        p['creativePrompt'] == '') {
      throw const WorkInputIssue(
        '请输入创作描述，或选择服装品类自动生成',
        WorkInputTarget.field,
        'creativePrompt',
        '填写创作描述',
      );
    }
    if (toolId == 'outpaint' &&
        p['scale'] == '自定义' &&
        const [
          'top',
          'bottom',
          'left',
          'right',
        ].every((edge) => p[edge] == 0)) {
      throw const WorkInputIssue(
        '请至少延展一侧，或选择扩图倍率',
        WorkInputTarget.field,
        'scale',
        '设置扩图范围',
      );
    }
    if (toolId == 'batch-tryon') {
      final plan = fittingPlan;
      if (plan.issue case final issue?) {
        throw WorkInputIssue(issue, WorkInputTarget.field, 'pairing', '调整配对方式');
      }
      p['pairing'] = fittingPairing;
      final omitted = omittedFittingPairs;
      final selected = plan.pairs
          .where((pair) => !omitted.contains(fittingPairKey(pair)))
          .toList();
      if (selected.isEmpty) {
        throw const WorkInputIssue(
          '请至少选择一组试穿配对',
          WorkInputTarget.field,
          'pairing',
          '检查配对清单',
        );
      }
      if (selected.length != plan.pairs.length)
        p['pairSelection'] = jsonEncode([
          for (final pair in selected) [pair.$1.id, pair.$2.id],
        ]);
    }
    final noBrief = (p['creativePrompt'] ?? '').toString().trim().isEmpty;
    if (localScopeConflict case final String conflict when local) {
      throw WorkInputIssue(
        conflict,
        WorkInputTarget.field,
        'preserve',
        '调整保留特征',
      );
    }
    if (usesTextPose && noBrief) {
      throw const WorkInputIssue(
        '请填写希望模特采用的动作',
        WorkInputTarget.field,
        'creativePrompt',
        '填写动作描述',
      );
    }
    if (local &&
        noBrief &&
        (p['parts'] ?? '').toString().trim().isEmpty &&
        selections.isEmpty &&
        ![
          'mask',
          'reference',
          'partReferences',
        ].any((role) => files[role]?.isNotEmpty == true)) {
      throw const WorkInputIssue(
        '请选择改款部位、框选区域或填写修改要求',
        WorkInputTarget.field,
        'creativePrompt',
        '填写修改要求',
      );
    }
    if (toolId == 'pattern-recolor' &&
        p['paletteDirection'] == '自定义' &&
        (p['colors'] ?? '').toString().trim().isEmpty &&
        noBrief) {
      throw const WorkInputIssue(
        '请输入目标色卡，或描述想要的配色',
        WorkInputTarget.field,
        'colors',
        '填写目标色卡',
      );
    }
    if (toolId == 'hero-optimize' &&
        (p['optimizations'] ?? '').toString().trim().isEmpty &&
        noBrief) {
      throw const WorkInputIssue(
        '请选择优化方向或填写展示要求',
        WorkInputTarget.field,
        'optimizations',
        '选择优化方向',
      );
    }
    if (toolId == 'scene-swap' &&
        p['scene'] == '自定义' &&
        files['background']?.isNotEmpty != true &&
        noBrief) {
      throw const WorkInputIssue(
        '请上传背景参考或描述自定义场景',
        WorkInputTarget.field,
        'creativePrompt',
        '描述自定义场景',
      );
    }
    if (isModelFitting &&
        p['modelMode'] == '使用模特照片' &&
        files['model']?.isNotEmpty != true) {
      throw const WorkInputIssue(
        '请选择模特照片',
        WorkInputTarget.image,
        'model',
        '添加模特照片',
      );
    }
    if (toolId == 'pattern-generate' &&
        noBrief &&
        activeSlots.every((slot) => (files[slot['id']] ?? []).isEmpty)) {
      throw const WorkInputIssue(
        '请描述想要生成的图案，或添加一张参考图案',
        WorkInputTarget.field,
        'creativePrompt',
        '填写创作描述',
      );
    }
    if (usesSketchGarment) {
      final fabric = (files['reference'] ?? []).isNotEmpty;
      if (operation == 'analyze' && !fabric) {
        throw const WorkInputIssue(
          '结构与面料识别需要面料参考图',
          WorkInputTarget.image,
          'reference',
          '添加面料参考',
        );
      }
      if (operation != 'analyze') {
        p['sketchWorkflow'] = 'garment-v1';
        if (fabric && params['analyzeStructure'] == true)
          p['analyzeStructure'] = true;
        final prompt = (params['creativePrompt'] ?? '').toString();
        p['creativePrompt'] = fabric
            ? prompt.trim()
            : prompt.replaceFirst(sketchFabricPrompt, '').trim();
        if (!fabric || params['colorSource'] == '自定义') {
          final color = (params['garmentColor'] ?? '').toString();
          if (color.isNotEmpty && (!fabric || color == params['colorDetail']))
            p['garmentColor'] = color;
        }
        p.removeWhere((k, v) => v == null || v == '');
      }
    }
    if (toolId == 'elements' &&
        !baseOnly &&
        (p['inputText'] ?? '').toString().trim().isEmpty) {
      final text = [
        p['elementCategory'],
        p['elementDetail'],
      ].whereType<String>().where((v) => v.trim().isNotEmpty).join('：');
      if (text.isEmpty)
        throw const WorkInputIssue(
          '请选择元素或填写设计想法',
          WorkInputTarget.field,
          'inputText',
          '填写本轮指令',
        );
      p['inputText'] = text;
    }
    if (toolId == 'tryon' &&
        p['scope'] == '指定部位' &&
        (p['customScope'] ?? '').toString().trim().isEmpty &&
        source != null &&
        params['_crop:garment:${source!.id}'] is Map) {
      p['customScope'] = tryonMarkedPanel;
    }
    for (final f in fields) {
      final v = p[f['id']], blank = (v ?? '').toString().trim().isEmpty;
      if ((f['required'] == true ||
              toolId == 'tryon' && f['id'] == 'customScope') &&
          blank &&
          !(toolId == 'sketch' &&
              (operation == 'analyze' ||
                  usesSketchGarment && f['type'] == 'number')) &&
          !baseOnly &&
          toolId != 'region')
        throw WorkInputIssue(
          '请填写${f['label']}',
          WorkInputTarget.field,
          f['id'],
          "${['select', 'multiselect'].contains(f['type']) ? '选择' : '填写'}${f['label']}",
        );
      if (f['type'] == 'number' && !blank) {
        final n = double.tryParse('$v');
        if (n == null ||
            !n.isFinite ||
            f['min'] != null && n < (f['min'] as num) ||
            f['max'] != null && n > (f['max'] as num))
          throw WorkInputIssue(
            '${f['label']}超出有效范围',
            WorkInputTarget.field,
            f['id'],
            '修改${f['label']}',
          );
      }
    }
    if (usesGarmentReferences &&
        (files['styleImage'] ?? []).isEmpty &&
        (files['materialImage'] ?? []).isEmpty)
      throw WorkInputIssue(
        toolId == 'revision' ? '请添加参考版型或参考面料' : '款式参考图和材质参考图至少添加一张',
        WorkInputTarget.imageChoice,
        'garmentReferences',
        '添加参考图',
      );
    if (['photo', 'angle-display'].contains(toolId) &&
        slots.every((s) => (files[s['id']] ?? []).isEmpty))
      throw const WorkInputIssue(
        '正面、背面、细节参考至少添加一张',
        WorkInputTarget.imageChoice,
        'photoSources',
        '添加拍摄参考',
      );
    if (['photo', 'angle-display'].contains(toolId) && photoShots.isEmpty)
      throw WorkInputIssue(
        '至少选择一个补图视角',
        WorkInputTarget.field,
        toolId == 'angle-display' ? 'angles' : 'views',
        '选择补图视角',
      );
    if (toolId == 'swatch' && fabricMethod != '原探索') {
      final recipe = fixedFabric;
      final assignment = fabricAssignmentIssue(recipe);
      if (assignment != null) throw FormatException(assignment);
      for (final (axis, label, unit) in [
        ('warpDensity', '经密', '根/cm'),
        ('weftDensity', '纬密', '根/cm'),
        ('stitchesPer10Cm', '横密', '针/10 cm'),
        ('rowsPer10Cm', '纵密', '行/10 cm'),
      ]) {
        final value = recipe[axis];
        if (value != null && (value is! num || value <= 0 || value > 1000)) {
          throw FormatException('$label需大于 0 且不超过 1000 $unit');
        }
      }
      p['fabricRecipe'] = jsonEncode(recipe);
      if (fabricMethod == '探索') p['compareGoal'] = compareGoal;
    } else if (toolId == 'swatch') {
      if ((p['stitches'] ?? '').toString().trim().isEmpty)
        throw const WorkInputIssue(
          '至少选择一种针法或组织',
          WorkInputTarget.field,
          'stitches',
          '选择针法或组织',
        );
      if ((p['mix'] ?? '').toString().startsWith('仅多纱') &&
          (files['yarns'] ?? []).length < 2)
        throw const WorkInputIssue(
          '仅多纱模式至少需要两种纱线',
          WorkInputTarget.image,
          'yarns',
          '添加纱线图片',
        );
      if (p['explorationMode'] == '粗细对照') p['gauge'] = '自动探索';
    }
    if (toolId == 'recolor' && mode == 'manual') {
      final rules = records(jsonDecode(params['replacements'] ?? '[]'));
      if (rules.isEmpty)
        throw const WorkInputIssue(
          '请添加至少一条颜色替换规则',
          WorkInputTarget.colorRules,
          '',
          '设置替换规则',
        );
      final targets = <String, String>{};
      for (final rule in rules) {
        final source = rule['sourceColor'].toString().toUpperCase(),
            target = rule['targetColor'].toString().toUpperCase();
        if (targets.containsKey(source) && targets[source] != target)
          throw WorkInputIssue(
            '原色 $source 有两个目标色，请调整替换规则',
            WorkInputTarget.colorRules,
            source,
            '调整替换规则',
          );
        targets[source] = target;
      }
    }
    if (toolId == 'sketch' || toolId == 'tryon') {
      for (final role
          in toolId == 'sketch' ? ['sketch', 'reference'] : ['swatch']) {
        final f = files[role]?.firstOrNull;
        if (f != null && params['_crop:$role:${f.id}'] != null)
          p[role + 'Crop'] = jsonEncode(params['_crop:$role:${f.id}']);
      }
    }
    if (toolId == 'tryon' && params['swatchMeasurement'] is Map) {
      final m = params['swatchMeasurement'] as Map;
      if (m['imageId'] == files['swatch']?.firstOrNull?.id) {
        final width = double.tryParse('${m['widthCm']}'),
            height = double.tryParse('${m['heightCm']}');
        if (width == null ||
            height == null ||
            !width.isFinite ||
            !height.isFinite ||
            width <= 0 ||
            height <= 0 ||
            width > 1000 ||
            height > 1000)
          throw WorkInputIssue(
            '请填写布块实际横宽与纵高，单位 cm',
            WorkInputTarget.measurement,
            width == null || !width.isFinite || width <= 0 || width > 1000
                ? 'widthCm'
                : 'heightCm',
            '填写实测尺寸',
          );
        final b = m['bounds'],
            im = files['swatch']!.first,
            c = params['_crop:swatch:${im.id}'];
        if (b != null &&
            c != null &&
            ((c['x'] < b['x'] - 0.00001) ||
                (c['y'] < b['y'] - 0.00001) ||
                (c['x'] + c['width'] > b['x'] + b['width'] + 0.00001) ||
                (c['y'] + c['height'] > b['y'] + b['height'] + 0.00001)))
          throw const WorkInputIssue(
            '面料取样区应位于实物边界内',
            WorkInputTarget.fabricBounds,
            'swatch',
            '调整取样范围',
          );
        p['swatchMeasurement'] = jsonEncode({
          'imageId': im.id,
          'widthCm': width,
          'heightCm': height,
          if (b != null) 'bounds': b,
        });
        if (b != null && c == null) p['swatchCrop'] = jsonEncode(b);
      }
    }
    if (toolId == 'tryon' && p['scope'] == '指定部位' && source != null) {
      final region = params['_crop:garment:${source!.id}'];
      if (region is Map)
        p['garmentRegion'] = jsonEncode({'imageId': source!.id, ...region});
    }
    if (['photo', 'angle-display'].contains(toolId) &&
        params['viewRegions'] != null) {
      final regions = (jsonDecode(params['viewRegions']) as Json)
        ..removeWhere(
          (k, v) =>
              files[toolId == 'angle-display' && v['role'] == 'front'
                      ? 'garment'
                      : v['role']]
                  ?.any((f) => f.id == v['imageId']) !=
              true,
        );
      if (regions.isNotEmpty) p['viewRegions'] = jsonEncode(regions);
    }
    if (toolId == 'production' && operation == 'analyze') {
      p.clear();
    }
    if (toolId == 'recolor') {
      for (final k in switch (mode) {
        'family' => ['selectedFamilyId', 'selectedFamilyColorId'],
        'smart' => ['smartCategory', 'smartThemeId'],
        _ => ['replacements'],
      }) {
        if (params[k] != null) p[k] = params[k];
      }
    }
    if (toolId == 'look') p['aspectRatio'] = '3:4';
    if (toolId == 'photo') p['ratio'] = '3:4';
    if (toolId == 'angle-display' && params['detailType'] != null)
      p['detailType'] = params['detailType'];
    if (toolId == 'elements') {
      if (source != null) {
        final src = source!;
        final selectedId = src.file.galleryId ?? src.id;
        p['originalBaseId'] =
            original?.file.galleryId ?? original?.id ?? selectedId;
        p['baseVersion'] = params['anchorMode'] == '回到原稿'
            ? 0
            : params['_version'] ?? 0;
        if (original != null && params['anchorMode'] != '回到原稿') {
          p['baseImageId'] = selectedId;
          p['parentResultId'] = selectedId;
        }
        p['usedSuggestions'] = jsonEncode(params['_usedSuggestions'] ?? []);
      }
      final refs = baseOnly
          ? <WorkImage>[]
          : files['elementReferenceImage'] ?? [];
      if (refs.any((im) => im.digest == source?.digest))
        throw const WorkInputIssue(
          '元素参考图不能是当前原款',
          WorkInputTarget.elementReference,
          '',
          '更换元素参考图',
        );
      if (refs.map((i) => i.digest).toSet().length != refs.length)
        throw const WorkInputIssue(
          '请移除重复的元素参考图',
          WorkInputTarget.elementReference,
          '',
          '管理元素参考图',
        );
      if (refs.any((i) => i.description.trim().isEmpty))
        throw const WorkInputIssue(
          '请填写每张元素参考图的元素说明',
          WorkInputTarget.elementReference,
          'note',
          '补充元素说明',
        );
      if (refs.isNotEmpty)
        p['elementReferences'] = jsonEncode([
          for (final ref in refs)
            {'imageId': ref.id, 'description': ref.description},
        ]);
      if (selections.isNotEmpty && source != null) {
        // The dedicated locator accepts one point. Existing multi-box recipes
        // also describe every additional location in the design instruction.
        if (!baseOnly && selections.length > 1) {
          final additional = selections
              .skip(1)
              .map(
                (s) =>
                    '从左 ${(s.box.center.dx * 100).round()}%，从上 ${(s.box.center.dy * 100).round()}%',
              );
          p['inputText'] = '${p['inputText']}\n另外的标记位置：${additional.join('；')}';
        }
        p['elementPlacementPoint'] = jsonEncode({
          'imageId': source!.file.galleryId ?? source!.id,
          'x': selections.first.box.center.dx,
          'y': selections.first.box.center.dy,
        });
      }
    }
    if (['white', 'photo', 'angle-display', 'look'].contains(toolId) &&
        files['detailReferences']?.isNotEmpty == true) {
      if (files['detailReferences']!.any((i) => i.description.trim().isEmpty))
        throw const WorkInputIssue(
          '请填写每张细节参考图的部位',
          WorkInputTarget.detailReference,
          'note',
          '标注参考部位',
        );
      p['detailReferences'] = jsonEncode([
        for (final ref in files['detailReferences']!)
          {'imageId': ref.id, 'part': ref.description},
      ]);
    }
    if (toolId == 'swatch' && files['yarns']?.isNotEmpty == true) {
      p['yarnSpecs'] = jsonEncode(yarnSpecs);
    }
    if (boxed && source?.file.galleryId != null)
      p['parentResultId'] = source!.file.galleryId;
    if (boxed || local && selections.isNotEmpty) {
      if (selections.isEmpty) {
        if (params.containsKey('creativePrompt'))
          throw const WorkInputIssue(
            '请描述要改的部位，或在图上框选',
            WorkInputTarget.field,
            'creativePrompt',
            '填写修改要求',
          );
        throw const WorkInputIssue(
          '请框选修改区域并填写修改要求',
          WorkInputTarget.region,
          '',
          '框选修改区域',
        );
      }
      final index = selections.indexWhere((r) => r.note.trim().isEmpty);
      if (index >= 0) {
        throw WorkInputIssue(
          '请填写选区 ${index + 1} 的修改要求',
          WorkInputTarget.region,
          selections[index].id,
          '填写选区 ${index + 1} 的要求',
        );
      }
    }
    final inputs = <Json>[];
    for (final slot in activeSlots) {
      for (final image
          in toolId == 'elements' && slot['id'] == primaryRole && source != null
              ? [source!]
              : files[slot['id']] ?? <WorkImage>[]) {
        inputs.add({
          ...image.describe(
            local && slot['id'] == 'image' ? 'garment' : slot['id'],
            inputs.length,
          ),
          if (toolId == 'elements' &&
              slot['id'] == primaryRole &&
              image.file.galleryId != null)
            'inputId': image.file.galleryId,
        });
      }
    }
    if (boxed || local) {
      for (final region in selections) {
        final image = region.reference;
        if (image != null && !inputs.any((i) => i['inputId'] == image.id)) {
          inputs.add(image.describe('regionReference', inputs.length));
        }
      }
    }
    if (toolId == 'photo' &&
        photoSubmissionToolId == 'angle-display' &&
        operation == 'generate') {
      return {
        'toolId': 'angle-display',
        'mode': 'default',
        'operation': operation,
        if ((params['_keepDetails'] as String? ?? '').isNotEmpty)
          'keepDetails': params['_keepDetails'],
        'workInstanceId': id,
        'inputs': [
          for (final input in inputs)
            {...input, if (input['role'] == 'front') 'role': 'garment'},
        ],
        'regions': [],
        'parameters': {
          'angles': photoShots.join(','),
          'creativePrompt': p['notes'] ?? '',
          'background': p['background'] ?? '纯白',
          for (final key in ['detailReferences', 'viewRegions', 'detailType'])
            if (p[key] != null) key: p[key],
        },
      };
    }
    return {
      'toolId': local ? localId : toolId,
      'mode': toolId == 'single-design'
          ? (usesSingleDesignSketch ? 'sketch' : 'text')
          : mode,
      'operation': operation,
      if ((params['_keepDetails'] as String? ?? '').isNotEmpty)
        'keepDetails': params['_keepDetails'],
      'workInstanceId': id,
      'parameters': p,
      'inputs': inputs,
      'regions': [
        if (boxed)
          for (final box in selections) box.json,
      ],
    };
  }

  Map<String, WorkImage> get uploadFiles => {
    if (original != null) original!.id: original!,
    if (toolId == 'elements' && source?.file.galleryId != null)
      source!.file.galleryId!: source!,
    for (final e in files.entries.where((e) =>
      !e.key.startsWith('_') &&
      (toolId != 'single-design' || e.key != 'sketch' || usesSingleDesignSketch),
    ))
      for (final image in e.value) image.id: image,
    for (final region in selections)
      if (region.reference != null) region.reference!.id: region.reference!,
  };
}

class PendingSubmission {
  final Json spec, quote;
  final Map<String, WorkImage> files;
  String? jobId;
  Json? queue;
  String? overrideToken;
  Json? productionBaseline;
  PendingSubmission(this.spec, this.quote, this.files);
  Future<String> start(StudioApi api) async {
    final job = jobId == null
        ? await api.post(
            '/jobs',
            {'quoteId': quote['id'], 'spec': spec},
            {'Idempotency-Key': 'submit-${quote['id']}'},
          )
        : await api.get('/jobs/$jobId');
    jobId = job['id'];
    if (job['queue'] is Map) queue = Json.from(job['queue']);
    final requiresUpload = ['awaiting_upload', 'ready'].contains(job['status']);
    if (!taskAllows(job, 'resume', fallback: requiresUpload)) {
      if (!requiresUpload) return jobId!;
      throw FormatException(taskActionReason(job, 'resume') ?? '此任务暂时无法继续提交');
    }
    final original = await api.get('/jobs/$jobId/submission');
    final uploaded = <String>{
      if (original['uploadedInputIds'] case final List ids) ...ids.whereType<String>(),
    };
    for (final descriptor in records(original['spec']['inputs'])) {
      final id = descriptor['inputId'] as String;
      if (!uploaded.add(id)) continue;
      final file = files[id];
      if (file == null || file.digest != descriptor['sha256'])
        throw const FormatException('输入图已更换，请取消任务后重新提交');
      await upload(api, id, file, original['uploadGrant'] as String);
    }
    final started = await api.post('/jobs/$jobId/start', {}, {
      'Idempotency-Key': 'start-$jobId',
    });
    if (started is Map && started['queue'] is Map) {
      queue = Json.from(started['queue']);
    }
    return jobId!;
  }

  Future<void> upload(StudioApi api, String id, WorkImage file, String grant) async {
    final random = Random();
    for (var attempt = 0; ; attempt++) {
      try {
        await api.putBytes(
          '/jobs/$jobId/inputs/$id',
          file.file.bytes,
          mime: file.file.mime,
          headers: {'X-Upload-Grant': grant},
        );
        return;
      } on ApiFailure catch (failure) {
        if (attempt >= 11 ||
            !['UPLOAD_CAPACITY', 'MEMORY_RELAY_BUSY'].contains(failure.code)) {
          rethrow;
        }
        final seconds = (failure.retryAfterSeconds ?? 5).clamp(1, 15).toInt();
        await Future<void>.delayed(
          Duration(milliseconds: seconds * 1000 + random.nextInt(1200)),
        );
      }
    }
  }
}

/// Reopens a job's pinned inputs and parameters as a new editable work page.
WorkDraft? restoreJobDraft(Json job, WorkCatalog catalog) {
  final spec = job['spec'] as Json?, files = job['files'];
  if (spec == null || files is! Map) return null;
  final descriptors = records(spec['inputs']);
  if ((descriptors.isEmpty &&
          ![
            'pattern-generate',
            'moodboard',
            'single-design',
          ].contains(spec['toolId'])) ||
      descriptors.any(
        (d) =>
            files[d['inputId']] is! WorkImage ||
            (files[d['inputId']] as WorkImage).digest != d['sha256'],
      ))
    return null;
  final draft = WorkDraft(catalog.tool(spec['toolId']))..mode = spec['mode'];
  draft.title = '${draft.tool['name']} · 恢复任务';
  final p = spec['parameters'] as Json;
  final sketchOnly = draft.toolId == 'single-design' && draft.mode == 'sketch';
  draft.restoreParameters({
    for (final k in [
      ...draft.params.keys,
      'replacements',
      'smartCategory',
      'smartThemeId',
      'selectedFamilyId',
      'selectedFamilyColorId',
      'poseLibraryId',
      'poseLibraryIds',
      'poseLibraryLabel',
      'viewRegions',
      if (draft.toolId == 'angle-display') 'detailType',
    ])
      if (p.containsKey(k) && !(sketchOnly && k == 'creativePrompt')) k: p[k],
  });
  if (sketchOnly) {
    draft.singleDesignSketchPrompt = p['creativePrompt']?.toString() ?? '';
  }
  final fixedFabric = readFabricRecipe(p['fabricRecipe']);
  if (draft.toolId == 'swatch' && fixedFabric != null) {
    draft.params['_fabricMethod'] = p['compareGoal'] != null
        ? '探索'
        : fixedFabric['method'];
    if (p['compareGoal'] != null)
      draft.params['_compareGoal'] = p['compareGoal'];
    draft.fabricSettings.addAll(editFabricRecipe(fixedFabric));
  } else if (draft.toolId == 'swatch') {
    draft.params['_legacySwatch'] = true;
    draft.params['_fabricMethod'] = '原探索';
  }
  final refs = {
    for (final name in ['elementReferences', 'detailReferences', 'partBriefs'])
      if (p[name] is String)
        for (final r in records(jsonDecode(p[name])))
          r['imageId']: r['description'] ?? r['part'],
  };
  final yarns = p['yarnSpecs'] is String
      ? jsonDecode(p['yarnSpecs']) as Json
      : {};
  final roles = records(draft.tool['inputs']).map((s) => s['id']).toSet();
  if (draft.toolId == 'tryon' && p['presentation'] == '模特上身')
    roles.add('modelImage');
  final byId = <String, WorkImage>{};
  for (final d in descriptors) {
    final id = d['inputId'] as String, role = d['role'] as String;
    final old = files[id] as WorkImage;
    final priorYarn = yarns[id];
    final image = byId.putIfAbsent(
      id,
      () => WorkImage(old.file, old.aspect, id: id, assetKey: old.assetKey)
        ..description =
            refs[id] ??
            (priorYarn is Map ? priorYarn['spec'] : priorYarn) ??
            old.description,
    );
    if (roles.contains(role)) (draft.files[role] ??= []).add(image);
    if (p['${role}Crop'] is String)
      draft.params['_crop:$role:$id'] = jsonDecode(p['${role}Crop']);
  }
  if (draft.toolId == 'pattern-transfer' &&
      draft.files['styleReference']?.isNotEmpty == true) {
    draft.params['style'] = '跟随风格参考图';
  }
  if (draft.toolId == 'batch-tryon' && p['pairSelection'] is String) {
    final selected = (jsonDecode(p['pairSelection']) as List)
        .map(jsonEncode)
        .toSet();
    draft.params['_omittedFittingPairs'] = [
      for (final pair in draft.fittingPlan.pairs)
        if (!selected.contains(WorkDraft.fittingPairKey(pair)))
          WorkDraft.fittingPairKey(pair),
    ];
  }
  if (draft.usesSketchGarment &&
      (draft.files['model'] ?? []).isNotEmpty &&
      !p.containsKey('presentation')) {
    draft.params['presentation'] = '模特上身 · 正面';
  }
  final restoredRegions =
      draft.toolId == 'local-redesign' && p['regionNotes'] is String
      ? records(jsonDecode(p['regionNotes']))
      : records(spec['regions']);
  for (final r in restoredRegions) {
    draft.selections.add(
      Selection(
        ui.Rect.fromLTWH(
          (r['x'] as num).toDouble(),
          (r['y'] as num).toDouble(),
          (r['width'] as num).toDouble(),
          (r['height'] as num).toDouble(),
        ),
        r['note'],
        id: r['id'],
        reference: byId[r['referenceImageId']],
      ),
    );
  }
  if (draft.toolId == 'tryon' && p['swatchMeasurement'] is String)
    draft.params['swatchMeasurement'] = jsonDecode(p['swatchMeasurement']);
  if (draft.toolId == 'tryon' && p['garmentRegion'] is String) {
    final rect = jsonDecode(p['garmentRegion']) as Json;
    if (rect.remove('imageId') == draft.source?.id) {
      draft.params['_crop:garment:${draft.source!.id}'] = rect;
      if (p['customScope'] == tryonMarkedPanel)
        draft.params['customScope'] = '';
    }
  }
  if (draft.toolId == 'elements') {
    if (p['parentResultId'] != null || p['anchorMode'] == '回到原稿') {
      draft.original = files[p['originalBaseId']] as WorkImage?;
    }
    draft.params['_version'] = p['baseVersion'] ?? 0;
    if (p['usedSuggestions'] is String) {
      final used = jsonDecode(p['usedSuggestions']);
      if (used is List)
        draft.params['_usedSuggestions'] = used.whereType<String>().toList();
    }
    if (p['elementPlacementPoint'] is String) {
      final point = jsonDecode(p['elementPlacementPoint']);
      if (point is Map &&
          point['imageId'] ==
              (draft.source?.file.galleryId ?? draft.source?.id) &&
          point['x'] is num &&
          point['y'] is num) {
        draft.selections.add(
          Selection(
            ui.Rect.fromLTWH(
              (point['x'] as num).toDouble(),
              (point['y'] as num).toDouble(),
              0,
              0,
            ),
            '',
          ),
        );
      }
    }
  }
  if (draft.toolId == 'sketch' && p['confirmedAnalysis'] is String)
    draft.params['_confirmed'] = jsonDecode(p['confirmedAnalysis']);
  return draft;
}
