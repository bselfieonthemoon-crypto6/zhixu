import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'studio_theme.dart';

/// Lays out one related set of actions. An incomplete last row uses the same
/// cells as the first row, and narrow screens drop columns before fitting text.
class ModuleButtons extends StatelessWidget {
  final List<Widget> children;
  final double minWidth, height, spacing;
  final int maxColumns;
  final bool reserveColumns;

  const ModuleButtons({
    super.key,
    required this.children,
    this.minWidth = 110,
    this.maxColumns = 4,
    this.reserveColumns = false,
    this.height = StudioStyle.controlHeight,
    this.spacing = StudioStyle.itemGap,
  }) : assert(minWidth > 0),
       assert(maxColumns > 0),
       assert(height > 0),
       assert(spacing >= 0);

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(14) / 14,
    );
    final style = ButtonStyle(
      alignment: Alignment.center,
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundBuilder: (_, _, child) =>
          FittedBox(fit: BoxFit.scaleDown, child: child),
    );
    ButtonStyle fit(ButtonStyle? original) => style.merge(original);
    return Theme(
      data: theme.copyWith(
        textButtonTheme: TextButtonThemeData(
          style: fit(theme.textButtonTheme.style),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: fit(theme.filledButtonTheme.style),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: fit(theme.outlinedButtonTheme.style),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: fit(theme.elevatedButtonTheme.style),
        ),
      ),
      child: SizedBox(
        width: double.maxFinite,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns =
                ((constraints.maxWidth + spacing) /
                        (minWidth * scale + spacing))
                    .floor()
                    .clamp(
                      1,
                      reserveColumns
                          ? maxColumns
                          : math.min(maxColumns, children.length),
                    )
                    .toInt();
            final cellHeight = math.max(
              StudioStyle.controlHeight,
              height + 16 * (scale - 1),
            );
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int start = 0; start < children.length; start += columns)
                  Padding(
                    padding: EdgeInsets.only(top: start == 0 ? 0 : spacing),
                    child: Row(
                      children: [
                        for (int col = 0; col < columns; col++) ...[
                          if (col > 0) SizedBox(width: spacing),
                          Expanded(
                            child: SizedBox(
                              height: cellHeight,
                              child: start + col < children.length
                                  ? _cell(children[start + col])
                                  : null,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _cell(Widget child) {
    if (child is ChoiceChip) {
      return _option(
        child.label,
        child.avatar,
        child.selected,
        child.onSelected,
        child.selectedColor,
        child.backgroundColor,
        child.labelStyle,
        child.focusNode,
        child.autofocus,
        child.tooltip,
        child.key,
        showCheck: child.showCheckmark == true,
      );
    }
    if (child is FilterChip && child.onDeleted == null) {
      return _option(
        child.label,
        child.avatar,
        child.selected,
        child.onSelected,
        child.selectedColor,
        child.backgroundColor,
        child.labelStyle,
        child.focusNode,
        child.autofocus,
        child.tooltip,
        child.key,
        showCheck: child.showCheckmark != false,
      );
    }
    if (child is ActionChip) {
      final button = OutlinedButton(
        key: child.key,
        onPressed: child.onPressed,
        focusNode: child.focusNode,
        autofocus: child.autofocus,
        child: _label(child.label, child.avatar),
      );
      return child.tooltip == null
          ? button
          : Tooltip(message: child.tooltip!, child: button);
    }
    return child;
  }

  Widget _label(Widget label, Widget? icon) => icon == null
      ? label
      : Row(
          mainAxisSize: MainAxisSize.min,
          children: [icon, const SizedBox(width: 6), label],
        );

  Widget _option(
    Widget label,
    Widget? avatar,
    bool selected,
    ValueChanged<bool>? select,
    Color? active,
    Color? background,
    TextStyle? labelStyle,
    FocusNode? focus,
    bool autofocus,
    String? tooltip,
    Key? key, {
    required bool showCheck,
  }) {
    return Builder(
      builder: (context) {
        final palette = Theme.of(context).colorScheme;
        final button = OutlinedButton(
          key: key,
          focusNode: focus,
          autofocus: autofocus,
          onPressed: select == null ? null : () => select(!selected),
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(StudioStyle.controlRadius),
            ),
            side: StudioStyle.isClient(context)
                ? BorderSide.none
                : BorderSide(
                    color: selected
                        ? palette.secondary
                        : palette.outlineVariant,
                  ),
            backgroundColor: selected
                ? (active ?? palette.secondaryContainer)
                : background ??
                      (StudioStyle.isClient(context)
                          ? StudioStyle.controlFill
                          : null),
            foregroundColor:
                labelStyle?.color ??
                (selected ? palette.onSecondaryContainer : palette.onSurface),
            textStyle: labelStyle,
          ),
          child: _label(
            label,
            selected && showCheck ? const Icon(Icons.check, size: 16) : avatar,
          ),
        );
        return Semantics(
          selected: selected,
          child: tooltip == null
              ? button
              : Tooltip(message: tooltip, child: button),
        );
      },
    );
  }
}
