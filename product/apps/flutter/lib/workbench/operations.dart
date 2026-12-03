import 'dart:convert';
import 'draft.dart';

const additionalOperations = {
  'revision': ['append', 'retry'],
  'knit': ['append', 'retry'],
  'sketch': ['replace', 'redraw'],
  'elements': ['refresh', 'hd'],
  'region': ['redraw', 'retry'],
  'recolor': ['retry'],
  'swatch': ['append', 'retry', 'fill'],
  'tryon': ['retry'],
  'white': ['retry'],
  'photo': ['append', 'replace', 'retry'],
  'look': ['append', 'pose', 'extend', 'redraw', 'replace', 'hd', 'retry'],
  'outfit': ['append', 'retry'],
};
const labels = {
  'append': '追加一批',
  'fill': '补齐缺项',
  'retry': '重试此项',
  'replace': '重新生成',
  'redraw': '按说明重绘',
  'pose': '指定姿态',
  'extend': '延展姿态',
  'hd': '高清重绘',
  'refresh': '刷新设计建议',
};

Json sketchBinding(Json spec) {
  final p = spec['parameters'];
  return {
    'promptPolicy': 'original-page-prompts-v1',
    'inputs': [
      for (final role in ['sketch', 'reference'])
        for (final i in records(spec['inputs']).where((v) => v['role'] == role))
          {'role': role, 'inputId': i['inputId'], 'sha256': i['sha256']},
    ],
    for (final k in ['sketchCrop', 'referenceCrop'])
      k: p[k] == null ? null : jsonDecode(p[k]),
    'sketchView': p['sketchView'],
    'referenceSubject': p['referenceSubject'],
  };
}

int nextComparisonOffset(Json job, Iterable<Json> jobs) {
  final spec = job['spec'], params = spec['parameters'];
  int end(dynamic s, Json j) =>
      (s['parameters']['compareOffset'] as int? ?? 0) +
      (s['outputSettings']?['count'] as int? ?? records(j['items']).length);
  var next = end(spec, job);
  for (final other in jobs) {
    final s = other['spec'];
    if (s == null ||
        s['workInstanceId'] != spec['workInstanceId'] ||
        s['toolId'] != 'swatch' ||
        !['generate', 'append'].contains(s['operation']))
      continue;
    final p = s['parameters'];
    if ([
      'compareGoal',
      'fabricRecipe',
      'yarnSpecs',
      'sampleSize',
      'notes',
    ].any((key) => p[key] != params[key]))
      continue;
    final n = end(s, other);
    if (n > next) next = n;
  }
  return next;
}

bool comparisonExhausted(Json job, Iterable<Json> jobs) {
  if (job['spec']?['parameters']?['compareGoal'] == null) return false;
  final total = records(job['items'])
      .map((i) => i['metadata']?['plan']?['comparisonTotal'])
      .whereType<int>()
      .firstOrNull;
  return total != null && nextComparisonOffset(job, jobs) >= total;
}

void addHistory(Json spec, Iterable<Json> jobs) {
  final tool = spec['toolId'], p = spec['parameters'];
  final inputs = records(spec['inputs']);
  final relevant = jobs
      .where((j) {
        final src = j['spec'];
        if (src == null || src['mode'] != spec['mode'] || src['toolId'] != tool)
          return false;
        final original = records(src['inputs']);
        final sig = (List<Json> v) => v
            .where(
              (i) => tool == 'swatch'
                  ? i['role'] == 'yarns'
                  : i['role'] == inputs.first['role'],
            )
            .map((i) => i['inputId'])
            .join(',');
        return sig(original) == sig(inputs) &&
            (tool != 'swatch' ||
                src['parameters']['fabricRecipe'] == p['fabricRecipe'] &&
                    src['parameters']['yarnSpecs'] == p['yarnSpecs']);
      })
      .toList()
      .reversed;
  final items = relevant.expand((j) => records(j['items']));
  if (['revision', 'knit'].contains(tool))
    p['history'] = jsonEncode([
      for (final i in items)
        if (i['metadata']?['label'] != null) {'label': i['metadata']['label']},
    ]);
  if (tool == 'swatch' && p['fabricRecipe'] == null)
    p['history'] = jsonEncode([
      for (final i in items)
        if (i['metadata']?['plan'] != null) i['metadata']['plan'],
    ]);
  if (tool == 'outfit') {
    final history = <Json>[], accepted = <Json>[];
    for (final i in items) {
      final m = i['metadata'];
      if (m?['schemeKey'] == null) continue;
      final r = <String, dynamic>{
        for (final k in [
          'id',
          'title',
          'kind',
          'category',
          'schemeKey',
          'brief',
          'outfitBrief',
          'sequence',
          'summary',
          'imageKey',
          'presentation',
          'label',
        ])
          if (m[k] != null) k: m[k],
      };
      history.add(r);
      if (i['status'] == 'settled') accepted.add(r);
    }
    p['history'] = jsonEncode(history);
    p['acceptedHistory'] = jsonEncode(accepted);
  }
}

Json repeatJob(
  Json parent,
  String operation,
  List<Json> chosen, {
  WorkImage? base,
  String? instruction,
  Iterable<Json> siblings = const [],
}) {
  if (parent['spec'] == null) throw const FormatException('此记录缺少原始输入，无法复用');
  final spec = Map<String, dynamic>.from(
    jsonDecode(jsonEncode(parent['spec'])),
  );
  spec.remove('followUp');
  if (['append', 'retry', 'fill'].contains(operation)) {
    if (parent['id'] is! String ||
        chosen.any((item) => item['id'] is! String)) {
      throw const FormatException('原任务或交付项缺少编号，请刷新任务记录');
    }
    spec['followUp'] = {
      'jobId': parent['id'],
      'action': operation,
      'itemIds': [for (final item in chosen) item['id']],
    };
  }
  spec['operation'] = operation;
  if (operation == 'append' && spec['parameters']['compareGoal'] != null) {
    spec['parameters']['compareOffset'] = nextComparisonOffset(
      parent,
      siblings,
    );
  }
  spec.remove('outputSelection');
  if (!['retry', 'fill'].contains(operation) &&
      !(spec['toolId'] == 'photo' && operation == 'replace'))
    spec.remove('outputSettings');
  final tool = spec['toolId'],
      p = spec['parameters'] as Json,
      inputs = records(spec['inputs']);
  if (operation == 'retry' ||
      operation == 'fill' ||
      tool == 'photo' && operation == 'replace') {
    if (chosen.isEmpty) throw const FormatException('请选择要重试的原始输出');
    spec['outputSelection'] = [for (final i in chosen) i['key']];
    if (tool == 'look' && spec['mode'] == 'lookbook' && base == null) {
      // The workflow planner only exposes original lookbook slots for generate/append.
      spec['operation'] = 'generate';
    }
    if (tool == 'outfit') {
      final plans = <String, dynamic>{};
      for (final item in chosen) {
        final m = item['metadata'];
        if (m?['schemeKey'] != null)
          plans[item['key']] = {
            for (final k in [
              'id',
              'title',
              'kind',
              'category',
              'schemeKey',
              'brief',
              'outfitBrief',
              'sequence',
            ])
              if (m[k] != null) k: m[k],
          };
      }
      p['retryPlans'] = jsonEncode(plans);
      p['retryOriginalHistory'] ??= p['history'] ?? '[]';
    }
    if (tool == 'swatch' && p['fabricRecipe'] == null) {
      final plans = <String, dynamic>{};
      List materials = [];
      if (p['plans'] != null) plans.addAll(jsonDecode(p['plans']));
      if (p['materials'] != null) materials = jsonDecode(p['materials']);
      for (final item in records(parent['items'])) {
        final m = item['metadata'];
        if (m == null) continue;
        if (m['batchPlans'] is Map)
          plans.addAll(Map<String, dynamic>.from(m['batchPlans']));
        if (m['plan'] != null) plans[item['key']] = m['plan'];
        if (m['materials'] is List && m['materials'].isNotEmpty)
          materials = m['materials'];
      }
      p['plans'] = jsonEncode(plans);
      p['materials'] = jsonEncode(materials);
    }
  }
  if (tool == 'look' && operation != 'retry') {
    p.remove('poseLibraryId');
    p.remove('poseLibraryLabel');
  }
  if (base != null && tool == 'look') {
    inputs.removeWhere(
      (i) => i['role'] == 'base' || i['role'] == 'parentResult',
    );
    spec['mode'] = 'single';
    p['parentResultId'] = base.id;
    inputs.add(base.describe('parentResult', inputs.length));
    if (operation == 'redraw') p['resultInstruction'] = instruction;
    if (['pose', 'extend'].contains(operation)) {
      p['pose'] = instruction;
      p['extendPose'] = instruction;
      p['poseSource'] = '指定姿态';
    }
  }
  if (base != null && tool == 'elements') {
    for (final i in inputs) {
      if (i['role'] == 'originalImage')
        i.addAll(base.describe('originalImage', i['ordinal']));
    }
    p['baseImageId'] = base.id;
    p['parentResultId'] = base.id;
    p.remove('elementPlacementPoint');
  }
  if (tool == 'sketch' &&
      p['sketchWorkflow'] == 'garment-v1' &&
      ['replace', 'redraw'].contains(operation)) {
    if (base == null) throw const FormatException('请选择要修改的成衣图');
    inputs
      ..clear()
      ..add(base.describe('base', 0));
    p.clear();
    if (instruction != null) p['editInstruction'] = instruction;
  } else if (operation == 'redraw' && tool == 'sketch') {
    p['editInstruction'] = instruction;
  }
  if (operation == 'redraw' && tool == 'region')
    for (final r in records(spec['regions'])) {
      r['note'] = instruction;
    }
  spec['inputs'] = [
    for (final (n, i) in inputs.indexed) {...i, 'ordinal': n},
  ];
  return spec;
}
