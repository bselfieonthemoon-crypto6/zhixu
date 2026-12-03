const creationToolNames = {
  'revision': '全品类改款',
  'knit': '毛织改款',
  'sketch': '手绘融合',
  'recolor': '改色',
  'elements': '服装加元素',
  'region': '框选修改',
  'swatch': '纱线织样',
  'tryon': '面料试穿',
  'white': '3D白底图',
  'photo': '一键实拍图',
  'look': '模特LOOK',
  'outfit': '单品搭配',
  'production': '服装制单',
};
String? previewOperationName(Map job) => switch (job['operation']) {
  'preview_edit' => 'AI 文字编辑',
  'preview_hd' => 'AI 高清重绘',
  _ => null,
};

String? creationToolName(Map row) =>
    previewOperationName(row) ??
    row['toolName'] as String? ??
    creationToolNames[row['toolId']];

String galleryToolTitle(Map row) {
  final tool = creationToolName(row);
  if (tool != null) return tool;
  final name = (row['label'] ?? row['name'])?.toString().trim();
  return name != null && name.isNotEmpty && name != '生成结果' && name != '改款结果'
      ? name
      : '工具未记录';
}
