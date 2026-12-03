import 'draft.dart';
import 'result_input.dart';

String designResultTitle(String tool, Json item) {
  final meta = item['metadata'];
  final candidate = meta is Map
      ? (tool == 'outfit'
            ? meta['title']
            : ['revision', 'knit', 'swatch'].contains(tool)
            ? meta['label']
            : null)
      : null;
  if (candidate is String &&
      candidate.trim().isNotEmpty &&
      candidate != item['key'])
    return candidate.trim();
  return (item['label'] ?? '生成结果').toString();
}

List<String> outfitHandoffLines(Json job, Json item, WorkDraft draft) {
  final meta = item['metadata'] is Map ? item['metadata'] as Map : const {};
  final parameters = job['spec']?['parameters'] ?? const {};
  final lines = <String>[];
  void add(String key, dynamic v) {
    if (v is String && v.trim().isNotEmpty) lines.add('$key　${v.trim()}');
  }

  add('目标品类', meta['category'] ?? parameters['targets']);
  add('造型方案', meta['outfitBrief'] ?? meta['brief']);
  add('风格', parameters['style']);
  add('季节', parameters['season']);
  add('呈现方式', parameters['presentation']);
  add('搭配备注', draft.params['_outfitNote:${item['id']}']);
  return lines;
}

// A virtual design size is editable. Only an actual measurement calibrates the sample.
String? attachMeasuredSwatch(
  WorkDraft target,
  WorkImage image,
  dynamic sample, {
  Json? sourceSpec,
}) {
  routeResultInput(target, 'swatch', image);
  target.params.remove('swatchMeasurement');
  final planned = sourceSpec?['toolId'] == 'swatch'
      ? sourceSpec?['parameters']?['sampleSize']
      : null;
  final sizes = records(target.tool['fields'])
      .where((f) => f['id'] == 'swatchSize').firstOrNull?['options'];
  final usePlanned = planned is String && sizes is List && sizes.contains(planned);
  if (usePlanned) target.params['swatchSize'] = planned;
  final virtualSize = usePlanned ? '设计尺寸 $planned' : null;
  if (sample is! Map) return virtualSize;
  for (final (widthKey, heightKey, stage) in [
    ('afterWidth', 'afterLength', '洗后实测'),
    ('beforeWidth', 'beforeLength', '洗前实测'),
    ('width', 'length', '实测'),
  ]) {
    final width = double.tryParse('${sample[widthKey] ?? ''}');
    final height = double.tryParse('${sample[heightKey] ?? ''}');
    if (width == null ||
        height == null ||
        !width.isFinite ||
        !height.isFinite ||
        width <= 0 ||
        height <= 0 ||
        width > 1000 ||
        height > 1000)
      continue;
    target.params['swatchMeasurement'] = {
      'imageId': image.id,
      'widthCm': width,
      'heightCm': height,
    };
    return '$stage ${width.toString()} × ${height.toString()} cm';
  }
  return virtualSize;
}
