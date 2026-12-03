import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../module_buttons.dart';
import '../studio_theme.dart';

/// Keep a short action group close to its inputs on larger editing surfaces.
class WorkbenchActions extends StatelessWidget {
  final List<Widget> children;
  final double minWidth, height;
  final int maxColumns;
  const WorkbenchActions({
    super.key,
    required this.children,
    this.minWidth = 110,
    this.maxColumns = 4,
    this.height = StudioStyle.controlHeight,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final count = math.min(maxColumns, children.length);
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(14) / 14,
    );
    final maxWidth =
        math.max(176.0, minWidth) * count * scale + 8 * (count - 1);
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ModuleButtons(
          minWidth: minWidth,
          height: height,
          maxColumns: maxColumns,
          children: children,
        ),
      ),
    );
  }
}
