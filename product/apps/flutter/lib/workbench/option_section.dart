import 'package:material_ui/material_ui.dart';
import '../studio_theme.dart';

/// Collapsible settings and reviews share the same surface as other list rows.
class OptionSection extends StatelessWidget {
  const OptionSection({
    super.key,
    required this.title,
    this.controller,
    this.summary = '',
    this.childSpacing = 0,
    required this.children,
  });

  final String title, summary;
  final double childSpacing;
  final ExpansibleController? controller;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => StudioListRow(
    child: ExpansionTile(
      controller: controller,
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      title: Text(title, style: Theme.of(context).textTheme.titleSmall),
      subtitle: summary.isEmpty
          ? null
          : Text(
              summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: StudioStyle.muted),
            ),
      children: [
        for (final (index, child) in children.indexed) ...[
          if (index > 0 && childSpacing > 0) SizedBox(height: childSpacing),
          child,
        ],
      ],
    ),
  );
}
