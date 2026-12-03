import '../dialog_buttons.dart';
import 'package:material_ui/material_ui.dart';
import 'option_section.dart';
import '../studio_theme.dart' show StudioListRow, StudioStyle;
import 'package:uuid/uuid.dart';
import 'draft.dart';

const _keys = {
  'look': [
    'modelType',
    'modelMode',
    'sceneMode',
    'poseSource',
    'poseLibraryId',
    'poseLibraryLabel',
    'scene',
    'time',
    'lighting',
    'pose',
    'expression',
    'accessories',
    'aspectRatio',
    'composition',
    'dof',
    'lookbookPreset',
  ],
  'recolor': [
    'targetScope',
    'colorStrategy',
    'useToneOverride',
    'deepTone',
    'lightTone',
    'selectedFamilyId',
    'selectedFamilyColorId',
    'smartCategory',
    'smartThemeId',
    'replacements',
  ],
  'elements': ['inputText'],
};
const _labels = {'look': '常用人物与场景', 'recolor': '收藏色组', 'elements': '常用短语'};
List<String> _roles(Json params) => [
  if (params['modelMode'] == '参考人物') 'modelImage',
  if (params['sceneMode'] == '参考场景') 'sceneImage',
];
Map<String, dynamic> personalPresets(WorkDraft w) =>
    w.params.putIfAbsent('_personal', () => <String, dynamic>{});

String savePersonalPreset(WorkDraft w, String label) {
  if (w.toolId == 'elements' && w.note.trim().isEmpty)
    throw const FormatException('先填写设计想法');
  final roles = w.toolId == 'look' ? _roles(w.params) : <String>[];
  for (final role in roles) {
    if ((w.files[role] ?? []).isEmpty)
      throw const FormatException('请先添加人物或场景参考图');
  }
  final id = const Uuid().v4();
  personalPresets(w)[id] = {
    'name': label,
    'mode': w.mode,
    'params': {
      for (final k in _keys[w.toolId]!)
        if (w.params[k] != null) k: w.params[k],
    },
  };
  for (final role in roles) {
    w.files['_preset:$id:$role'] = [...w.files[role]!];
  }
  return id;
}

void applyPersonalPreset(WorkDraft to, WorkDraft owner, String id) {
  final p = personalPresets(owner)[id], params = p['params'] as Json;
  if (owner.toolId != to.toolId) throw const FormatException('预设用途不同');
  if (to.toolId == 'look') {
    final roles = _roles(params);
    for (final role in roles) {
      if ((owner.files['_preset:$id:$role'] ?? []).isEmpty)
        throw const FormatException('预设缺少参考图');
    }
    for (final role in ['modelImage', 'sceneImage']) {
      to.files[role] = roles.contains(role)
          ? List.of(owner.files['_preset:$id:$role']!)
          : [];
    }
  }
  for (final k in _keys[to.toolId]!) {
    if (params.containsKey(k)) {
      to.params[k] = params[k];
    } else {
      to.params.remove(k);
    }
  }
  if (to.toolId != 'elements') {
    to.mode = p['mode'];
    to.recipe = null;
  }
}

void removePersonalPreset(WorkDraft owner, String id) {
  personalPresets(owner).remove(id);
  for (final role in ['modelImage', 'sceneImage']) {
    owner.files.remove('_preset:$id:$role');
  }
}

class PersonalPresets extends StatefulWidget {
  final WorkDraft work;
  final List<WorkDraft> pages;
  final VoidCallback changed;
  final Future<void> Function(WorkDraft)? prepareOwner;
  const PersonalPresets(
    this.work,
    this.pages,
    this.changed, {
    this.prepareOwner,
    super.key,
  });
  @override
  State<PersonalPresets> createState() => _PresetsState();
}

class _PresetsState extends State<PersonalPresets> {
  String error = '';
  Future<void> save() async {
    final w = widget.work;
    String value = '';
    final label = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_labels[w.toolId]!),
        content: TextFormField(
          maxLength: 80,
          autofocus: true,
          decoration: const InputDecoration(labelText: '名称'),
          onChanged: (v) => value = v,
        ),
        actions: [
          DialogButtons(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, value.trim()),
                child: const Text('保存当前设置'),
              ),
            ],
          ),
        ],
      ),
    );
    if (label == null || !mounted) return;
    final total = widget.pages
        .where((p) => p.toolId == w.toolId)
        .fold(0, (n, p) => n + personalPresets(p).length);
    try {
      savePersonalPreset(
        w,
        label.isEmpty ? '${_labels[w.toolId]} ${total + 1}' : label,
      );
      widget.changed();
    } catch (e) {
      setState(() => error = '$e');
    }
  }

  Future<void> apply(WorkDraft owner, String id) async {
    final p = personalPresets(owner)[id], w = widget.work;
    if (w.toolId == 'look') {
      try {
        await widget.prepareOwner?.call(owner);
      } catch (e) {
        if (mounted) setState(() => error = '$e');
        return;
      }
      if (!mounted || widget.work != w) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: Text(p['name']),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p['mode'] == 'lookbook' ? 'Lookbook 套图' : '单张生成'),
              for (final f in records(w.tool['fields']))
                if (p['params'][f['id']] != null)
                  StudioListRow(
                    child: ListTile(
                      dense: true,
                      title: Text('${f['label']}　${p['params'][f['id']]}'),
                    ),
                  ),
              for (final role in _roles(p['params']))
                for (final im
                    in owner.files['_preset:$id:$role'] ?? <WorkImage>[])
                  Image.memory(
                    im.file.bytes,
                    width: 90 * StudioStyle.thumbnailAspect,
                    height: 90,
                    fit: StudioStyle.thumbnailFit,
                    semanticLabel: im.file.name,
                  ),
            ],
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
                  child: const Text('应用预设'),
                ),
              ],
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    try {
      applyPersonalPreset(w, owner, id);
      widget.changed();
    } catch (e) {
      setState(() => error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.work;
    return OptionSection(
      title: _labels[w.toolId]!,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: StudioStyle.itemGap),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: save,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('保存当前设置'),
            ),
          ),
        ),
        if (error != '') Text(error),
        for (final p in widget.pages.where((page) => page.toolId == w.toolId))
          for (final e in personalPresets(p).entries)
            StudioListRow(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                title: Text(e.value['name']),
                onTap: () => apply(p, e.key),
                trailing: IconButton(
                  tooltip: '删除预设',
                  onPressed: () {
                    removePersonalPreset(p, e.key);
                    widget.changed();
                  },
                  icon: const Icon(Icons.close, size: 18),
                ),
              ),
            ),
      ],
    );
  }
}
