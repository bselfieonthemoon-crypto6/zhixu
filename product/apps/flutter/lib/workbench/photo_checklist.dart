import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../studio_theme.dart';
import 'draft.dart';
import 'workbench_actions.dart';

class PhotoChecklist extends StatelessWidget {
  const PhotoChecklist(
    this.draft,
    this.angles,
    this.focus,
    this.onChanged, {
    super.key,
  });
  final WorkDraft draft;
  final List<String> angles;
  final FocusNode focus;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = draft.photoShots.toSet();
    Widget choices(Iterable<String> values) => WorkbenchActions(
      children: [
        for (final shot in values)
          FilterChip(
            label: Text(shot),
            focusNode: shot == photoStandardShots.first ? focus : null,
            selected: selected.contains(shot),
            onSelected: (add) {
              final next = {...selected};
              add ? next.add(shot) : next.remove(shot);
              onChanged(next.join(','));
            },
          ),
      ],
    );
    final extra = {
      ...angles,
      ...selected,
    }.difference(photoStandardShots.toSet());
    final hasBack = draft.files['back']?.isNotEmpty == true;
    final hasFront =
        draft
            .files[draft.toolId == 'angle-display' ? 'garment' : 'front']
            ?.isNotEmpty ==
        true;
    final rawRegions = draft.params['viewRegions'];
    final regions = rawRegions is String
        ? jsonDecode(rawRegions) as Map
        : const {};
    const viewKeys = {
      '正面': 'front',
      '背面': 'back',
      '侧面': 'side',
      '领口': 'neck',
      '袖口': 'cuff',
      '下摆': 'hem',
      '面料': 'fabric',
    };
    bool referenced(String shot) {
      final crop = regions[viewKeys[shot]] ?? regions[shot];
      if (crop is Map &&
          draft.files.values
              .expand((imgs) => imgs)
              .any((im) => im.id == crop['imageId']))
        return true;
      if (shot == '正背面') return hasFront && hasBack;
      if ((shot.contains('背') || shot.contains('后')) && hasBack) return true;
      if (shot.contains('正面') && hasFront) return true;
      return (draft.files['detailReferences'] ?? []).any(
            (im) => im.description.contains(shot),
          ) ||
          draft.files['detail']?.isNotEmpty == true &&
              draft.params['detailType'] == shot;
    }

    final supported = selected.where(referenced).join('、');
    final inferred = selected.where((shot) => !referenced(shot)).join('、');
    final observedShots = photoStandardShots.where(referenced).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: StudioStyle.itemGap,
      children: [
        if (observedShots.isNotEmpty &&
            (selected.length != observedShots.length ||
                !selected.containsAll(observedShots)))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => onChanged(observedShots.join(',')),
              icon: const Icon(Icons.photo_library_outlined),
              label: Text('只选有实图的机位（${observedShots.length}）'),
            ),
          ),
        choices(photoStandardShots),
        if (extra.isNotEmpty)
          ExpansionTile(
            key: PageStorageKey('photo-cameras-${draft.id}'),
            title: const Text('更多机位'),
            initiallyExpanded: selected.any(extra.contains),
            children: [choices(extra)],
          ),
        if (supported.isNotEmpty) Text('实图参考 · $supported'),
        if (inferred.isNotEmpty) Text('按现有图片推断 · $inferred'),
        if (!hasBack && selected.any((s) => s.contains('背') || s.contains('后')))
          const Text('缺少背面实拍，后背结构需以实物核对。'),
        if (!hasFront &&
            selected.any((shot) => shot == '正背面' || shot.contains('正面')))
          const Text('缺少正面实拍，前片细节需以实物核对。'),
        if (draft.photoSubmissionToolId == 'angle-display')
          const Text('本次清单按多角度展示报价。'),
      ],
    );
  }
}
