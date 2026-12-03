import 'dialog_buttons.dart';
import 'package:material_ui/material_ui.dart';
import 'account_controls.dart' show Json, hundredths;
import 'studio_theme.dart';

Future<void> showToolPrices(BuildContext context, Json prices) {
  final tools = (prices['tools'] as List? ?? []).whereType<Json>().toList();
  return showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('工具定价'),
      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: StudioStyle.itemGap,
            children: [
              if (tools.isEmpty) const Text('暂无已发布的工具定价'),
              for (final (index, tool) in tools.indexed)
                Material(
                  color: StudioStyle.rowFill,
                  borderRadius: BorderRadius.circular(
                    StudioStyle.controlRadius,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    initiallyExpanded: index == 0,
                    title: Text(
                      tool['name'],
                      style: Theme.of(dialog).textTheme.titleMedium,
                    ),
                    tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                    childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    children: [
                      for (final op
                          in (tool['operations'] as List).whereType<Json>())
                        _PriceRow(op),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        DialogButtons(
          children: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('关闭'),
            ),
          ],
        ),
      ],
    ),
  );
}

class _PriceRow extends StatelessWidget {
  const _PriceRow(this.operation);
  final Json operation;

  @override
  Widget build(BuildContext context) {
    final units = operation['unitPrice'];
    final amount = hundredths(units);
    final price = units == null
        ? '未定价'
        : amount == '0'
        ? '免费'
        : '$amount 积分 / ${operation['unit']}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(operation['label'])),
          const SizedBox(width: StudioStyle.groupGap),
          Expanded(
            child: Text(
              operation['enabled'] == false && units != null
                  ? '$price（已停用）'
                  : price,
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
