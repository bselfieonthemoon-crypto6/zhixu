import 'package:material_ui/material_ui.dart';

import '../studio_theme.dart';

class DesktopToolColumns extends StatelessWidget {
  const DesktopToolColumns({
    super.key,
    required this.editing,
    required this.generation,
  });

  final List<Widget> editing;
  final List<Widget> generation;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        flex: 11,
        child: Padding(
          padding: const EdgeInsets.only(top: StudioStyle.groupGap),
          child: Column(
            key: const ValueKey('tool-editing-column'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: StudioStyle.groupGap,
            children: editing,
          ),
        ),
      ),
      const SizedBox(width: 24),
      Expanded(
        flex: 9,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: StudioStyle.lilacSoft,
            borderRadius: BorderRadius.circular(StudioStyle.panelRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.all(StudioStyle.groupGap),
            child: Column(
              key: const ValueKey('tool-generation-column'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: StudioStyle.groupGap,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    '生成与结果',
                    style: StudioStyle.sectionTitle(context),
                  ),
                ),
                ...generation,
              ],
            ),
          ),
        ),
      ),
    ],
  );
}
