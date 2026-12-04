const _structures = {
  'pants': ['pantsShape', 'waist', 'pantsLength', 'pantsOpening'],
  'skirt': ['skirtShape', 'waist', 'skirtLength', 'skirtOpening'],
  'top': ['topShape', 'collar', 'sleeve', 'topOpening'],
};

Set<String> get singleDesignStructureIds =>
    _structures.values.expand((ids) => ids).toSet();

List<String> singleDesignStructureFields(
  Map<String, dynamic> tool,
  Object? category,
) {
  final categories = tool['shapeCategories'] as Map? ?? {};
  for (final group in ['pants', 'skirt']) {
    if ((categories[group] as List? ?? []).contains(category)) {
      return _structures[group]!;
    }
  }
  return _structures['top']!;
}

String singleDesignAutomaticPrompt(
  Map<String, dynamic> tool,
  Map<String, dynamic> params,
) {
  final structure = singleDesignStructureFields(tool, params['category']);
  final structureIds = singleDesignStructureIds;
  final selected = <String>[];
  for (final field in tool['fields'] as List? ?? const []) {
    final id = field['id'] as String;
    if (id == 'creativePrompt' ||
        structureIds.contains(id) && !structure.contains(id)) {
      continue;
    }
    final value = params[id]?.toString().trim() ?? '';
    if (value.isNotEmpty) selected.add('${field['label']}：$value');
  }
  if (selected.isEmpty) return '';
  return [
    selected.join('；'),
    for (final note in [
      tool['categoryGuidance']?[params['category']],
      tool['brandGuidance']?[params['brand']],
      tool['presentationGuidance'],
    ])
      if (note is String && note.isNotEmpty) note,
  ].join('\n');
}

String singleDesignManualPrompt(String current, String generated) {
  if (generated.isEmpty) return current.trim();
  if (current.contains(generated)) {
    return current.replaceFirst(generated, '').trim();
  }
  // Keep edited lines from older drafts, while excluding intact generated text.
  final generatedLines = generated.split('\n').toSet();
  return current
      .split('\n')
      .where((line) => !generatedLines.contains(line))
      .join('\n')
      .trim();
}
