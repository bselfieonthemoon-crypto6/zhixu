import 'package:material_ui/material_ui.dart';
import '../studio_theme.dart';
import 'draft.dart';
import 'option_section.dart';

class BatchPairReview extends StatelessWidget {
  const BatchPairReview(this.draft, {super.key, required this.onChanged});
  final WorkDraft draft;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final plan = draft.fittingPlan;
    if (plan.issue != null)
      return StudioListRow(
        child: ListTile(
          leading: const Icon(Icons.checklist),
          title: const Text('配对清单'),
          subtitle: Text(plan.issue!),
        ),
      );
    final omitted = draft.omittedFittingPairs;
    final selectedCount = plan.pairs
        .where((pair) => !omitted.contains(WorkDraft.fittingPairKey(pair)))
        .length;
    Widget thumb(WorkImage image, IconData placeholder) => ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 28,
        height: 38,
        child: image.loaded
            ? Image.memory(
                image.file.bytes,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              )
            : Icon(placeholder, size: 20),
      ),
    );
    return OptionSection(
      title: '配对清单',
      summary:
          '${draft.fittingPairing} · 已选 $selectedCount / ${plan.pairs.length} 组',
      childSpacing: StudioStyle.itemGap,
      children: [
        if (plan.pairs.length > 2)
          Row(
            spacing: StudioStyle.itemGap,
            children: [
              Expanded(
                child: TextButton(
                  onPressed: selectedCount == plan.pairs.length
                      ? null
                      : () {
                          draft.params.remove('_omittedFittingPairs');
                          onChanged();
                        },
                  child: const Text('全选'),
                ),
              ),
              Expanded(
                child: TextButton(
                  onPressed: selectedCount == 0
                      ? null
                      : () {
                          draft.params['_omittedFittingPairs'] = plan.pairs
                              .map(WorkDraft.fittingPairKey)
                              .toList();
                          onChanged();
                        },
                  child: const Text('清空选择'),
                ),
              ),
            ],
          ),
        for (final (i, pair) in plan.pairs.indexed)
          StudioListRow(
            child: CheckboxListTile(
              key: ValueKey(WorkDraft.fittingPairKey(pair)),
              value: !omitted.contains(WorkDraft.fittingPairKey(pair)),
              onChanged: (selected) {
                draft.selectFittingPair(pair, selected ?? false);
                onChanged();
              },
              secondary: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  thumb(pair.$1, Icons.checkroom),
                  thumb(pair.$2, Icons.person_outline),
                ],
              ),
              title: Text(
                '${i + 1}. ${pair.$1.name}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                pair.$2.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
      ],
    );
  }
}
