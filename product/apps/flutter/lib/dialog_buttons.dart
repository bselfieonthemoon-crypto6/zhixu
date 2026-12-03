import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'module_buttons.dart';
import 'studio_theme.dart';

class DialogButtons extends StatelessWidget {
  const DialogButtons({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final client = StudioStyle.isClient(context);
    final width = (MediaQuery.sizeOf(context).width - (client ? 80 : 128))
        .clamp(1.0, 360.0);
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(14) / 14,
    );
    final columns = ((width + 8) / (88 * scale + 8)).floor().clamp(
      1,
      math.min(3, children.length),
    );
    final rows = (children.length / columns).ceil();
    // AlertDialog queries both intrinsic dimensions before laying out its actions.
    final buttons = SizedBox(
      width: width,
      height: rows * (48 + 16 * (scale - 1)) + (rows - 1) * 8,
      child: ModuleButtons(
        minWidth: 1,
        maxColumns: columns.toInt(),
        children: children,
      ),
    );
    if (client) {
      // Keep a preferred width for intrinsic sizing, then fill the actual footer.
      return FractionallySizedBox(
        widthFactor: 1,
        child: DialogActionTheme(child: buttons),
      );
    }
    // Material Dialog supplies action insets; the adaptive Apple action bar doesn't.
    if (context.findAncestorWidgetOfExactType<Dialog>() == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: StudioStyle.groupGap,
          vertical: StudioStyle.itemGap,
        ),
        child: buttons,
      );
    }
    return buttons;
  }
}

/// Give secondary dialog actions their own surface without changing page buttons.
class DialogActionTheme extends StatelessWidget {
  const DialogActionTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textButtonTheme: TextButtonThemeData(
          style: theme.textButtonTheme.style?.merge(
            TextButton.styleFrom(
              backgroundColor: StudioStyle.controlFill,
              disabledBackgroundColor: StudioStyle.rowFill,
            ),
          ),
        ),
      ),
      child: child,
    );
  }
}
