import 'draft.dart';

/// Attaches an already downloaded result to the requested use on a work page.
/// The full catalog includes roles revealed only after switching a tool's mode.
void routeResultInput(WorkDraft draft, String role, WorkImage image) {
  final slot = records(
    draft.tool['inputs'],
  ).where((s) => s['id'] == role).firstOrNull;
  if (slot == null) throw const FormatException('请选择图片在目标工具中的用途');
  final current = draft.files[role] ?? const <WorkImage>[];
  bool same(WorkImage other) =>
      other.id == image.id ||
      image.galleryId != null && image.galleryId == other.galleryId;
  if (draft.isModelFitting && draft.params.containsKey('modelMode') && role == 'model') draft.params['modelMode'] = '使用模特照片';
  if (draft.toolId == 'scene-swap' && role == 'background') draft.params['scene'] = '自定义';
  if (draft.toolId == 'single-design' && role == 'sketch') {
    draft.selectSingleDesignSource('sketch');
  }
  final multi = slot['multiple'] == true || (slot['max'] as int? ?? 1) > 1;
  if (multi && current.any(same)) return;
  if (role == 'elementReferenceImage' &&
      (image.digest == draft.source?.digest ||
          current.any((ref) => ref.digest == image.digest))) {
    throw const FormatException('元素参考图须区别于底稿和已有参考');
  }
  final legacyDetail = switch (draft.toolId) {
    'photo' => 'detail',
    'look' => 'garmentDetail',
    _ => null,
  };
  if (role == legacyDetail &&
      (draft.files['detailReferences']?.length ?? 0) >= 6) {
    throw const FormatException('细节参考图合计最多 6 张');
  }
  if (multi) {
    final legacyCount = role == 'detailReferences'
        ? draft.files[legacyDetail]?.length ?? 0
        : 0;
    final limit = slot['max'] as int? ?? 6;
    if (current.length + legacyCount >= limit)
      throw FormatException('此用途最多可放 $limit 张图');
  }

  final replaces = !multi && !current.any(same);
  if (['knit', 'revision'].contains(draft.toolId) &&
      (role == 'styleImage' || role == 'materialImage')) {
    draft.mode = 'silhouette';
    draft.params['silhouetteSource'] = '上传参考图';
  } else if (draft.usesSketchGarment && role == 'model') {
    draft.params['presentation'] = '模特上身 · 正面';
  } else if (draft.toolId == 'look' && role == 'modelImage') {
    draft.params['modelMode'] = '参考人物';
  } else if (draft.toolId == 'look' && role == 'sceneImage') {
    draft.params['sceneMode'] = '参考场景';
  } else if (draft.toolId == 'pose-variants' && role == 'poseReference') {
    draft.params['_poseRequestSource'] = 'reference';
    draft.params.remove('_preferLibraryPoses');
  } else if (draft.toolId == 'pattern-transfer' && role == 'styleReference') {
    draft.params['style'] = '跟随风格参考图';
    draft.params['_styleSourceChosen'] = true;
  }
  if (replaces && role == draft.primaryRole) {
    if (draft.toolId == 'single-design') draft.clearSingleSketchLayers();
    if (current.isNotEmpty &&
        ['region', 'local-redesign'].contains(draft.toolId))
      draft.files.remove('mask');
    draft.original = null;
    draft.selections.clear();
    if (draft.toolId == 'elements') {
      draft.params['anchorMode'] = '回到原稿';
      draft.params['_version'] = 0;
      draft.params.remove('_usedSuggestions');
    }
  }
  if (replaces && draft.toolId == 'sketch') {
    draft.files.remove('_original:$role');
    draft.params.remove('_confirmed');
  }
  draft.files[role] = multi ? [...current, image] : [image];
}
