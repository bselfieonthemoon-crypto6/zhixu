import '../studio_select.dart';
import 'package:material_ui/material_ui.dart';
import 'option_section.dart';
import '../studio_theme.dart' show StudioListRow;
import 'draft.dart';
import 'swatch_sheet.dart';
import 'fabric_recipe.dart';
import 'garment_review.dart';

class ResultReview extends StatefulWidget {
  final WorkDraft work;
  final Json item, job;
  final VoidCallback changed;
  const ResultReview(
    this.work,
    this.item,
    this.changed, {
    required this.job,
    super.key,
  });
  @override
  State<ResultReview> createState() => _ReviewState();
}

class _ReviewState extends State<ResultReview> {
  Json get scores => widget.work.params.putIfAbsent(
    '_checks:${widget.item['id']}',
    () => <String, dynamic>{},
  );
  Json get samples => widget.work.params.putIfAbsent(
    '_samples:${widget.item['id']}',
    () => <String, dynamic>{},
  );
  void change(Json target, String key, String value) {
    setState(() => target[key] = value);
    widget.changed();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.item['metadata'], tool = widget.work.toolId;
    final checks = [
      ...records(m?['qualityReview']?['checks']),
      ...garmentReviewChecks(widget.job, widget.item),
    ];
    return OptionSection(
      title: tool == 'swatch' ? '配方与打样记录' : '人工核对',
      children: [
        if (checks.isEmpty)
          StudioSelect<String>.field(
            initialValue: scores['overall'] ?? 'pending',
            decoration: const InputDecoration(labelText: '整体要求'),
            items: reviewItems(),
            onChanged: (v) => change(scores, 'overall', v!),
          )
        else
          for (final check in checks)
            StudioListRow(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                title: Text(check['label']),
                subtitle: Text(check['expected']),
                trailing: StudioSelect<String>(
                  value: scores[check['id']] ?? 'pending',
                  items: reviewItems(),
                  onChanged: (v) => change(scores, check['id'], v!),
                ),
              ),
            ),
        if (tool == 'photo' && m?['observed'] != null)
          Text(m['observed'] == true ? '本视角依据实图参考' : '本视角由 AI 推测'),
        if (tool == 'swatch') ...[
          for (final line in swatchPlanLines(widget.item, widget.job))
            StudioListRow(child: ListTile(dense: true, title: Text(line))),
          const SizedBox(height: 10),
          SwatchMeasurements(
            samples,
            (key, value) => change(samples, key, value),
            woven:
                readFabricRecipe(
                  widget.job['spec']?['parameters']?['fabricRecipe'],
                )?['method'] ==
                '梭织',
          ),
        ],
      ],
    );
  }

  List<DropdownMenuItem<String>> reviewItems() => [
    for (final e in {'pending': '待核对', 'pass': '符合', 'revise': '需修正'}.entries)
      DropdownMenuItem(value: e.key, child: Text(e.value)),
  ];
}
