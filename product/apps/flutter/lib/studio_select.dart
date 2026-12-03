import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'studio_theme.dart';

/// A single-choice field whose options use the client action-menu surface.
class StudioSelect<T> extends FormField<T> {
  StudioSelect({
    super.key,
    T? value,
    this.isExpanded = false,
    this.wrapLongMenu = false,
    required this.items,
    required this.onChanged,
  }) : rowLabel = null,
       decoration = null,
       focusNode = null,
       super(
         initialValue: value,
         enabled: onChanged != null,
         builder: _build<T>,
       );

  StudioSelect.field({
    super.key,
    super.initialValue,
    this.isExpanded = true,
    this.decoration = const InputDecoration(),
    this.focusNode,
    this.wrapLongMenu = false,
    required this.items,
    required this.onChanged,
  }) : rowLabel = null,
       super(enabled: onChanged != null, builder: _build<T>);

  /// A full-width settings row with a persistent label and a trailing value.
  StudioSelect.row({
    super.key,
    super.initialValue,
    required String label,
    this.wrapLongMenu = false,
    required this.items,
    required this.onChanged,
  }) : rowLabel = label,
       decoration = null,
       isExpanded = true,
       focusNode = null,
       super(enabled: onChanged != null, builder: _build<T>);

  final String? rowLabel;
  final InputDecoration? decoration;
  final FocusNode? focusNode;
  final bool isExpanded;
  final bool wrapLongMenu;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;

  static Widget _build<T>(FormFieldState<T> field) =>
      (field as _StudioSelectState<T>).buildTrigger();

  @override
  FormFieldState<T> createState() => _StudioSelectState<T>();
}

class _StudioSelectState<T> extends FormFieldState<T> {
  @override
  StudioSelect<T> get widget => super.widget as StudioSelect<T>;
  bool focused = false;

  @override
  void didUpdateWidget(StudioSelect<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialValue != oldWidget.initialValue) {
      setValue(widget.initialValue);
    }
  }

  Future<void> open() async {
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final anchor = context.findRenderObject() as RenderBox;
    var lastPosition = RelativeRect.fill;
    const maxRows = 6;
    final useGrid = widget.wrapLongMenu && widget.items.length > maxRows;
    final media = MediaQuery.of(context);
    final minCellWidth = math.max(112.0, media.textScaler.scale(14) * 8);
    final targetColumns = (widget.items.length / maxRows).ceil().clamp(2, 4);
    const gap = 6.0, horizontalInset = 12.0;
    final gridWidth =
        targetColumns * minCellWidth +
        (targetColumns - 1) * gap +
        horizontalInset;
    final menuItems = [
      for (final item in widget.items)
        StudioMenuItem<T>(
          value: item.value,
          enabled: item.enabled,
          child: Semantics(
            selected: item.value == value,
            child: Row(
              children: [
                Expanded(
                  child: item.value == value && StudioStyle.isClient(context)
                      ? DefaultTextStyle.merge(
                          style: const TextStyle(fontWeight: FontWeight.w600),
                          child: item.child,
                        )
                      : item.child,
                ),
                if (item.value == value) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.check, size: 18),
                ],
              ],
            ),
          ),
        ),
    ];
    final selected = await showMenu<T>(
      context: context,
      requestFocus: true,
      positionBuilder: (_, _) {
        if (!anchor.attached || !overlay.attached) return lastPosition;
        final bottom = anchor.localToGlobal(
          Offset(0, anchor.size.height),
          ancestor: overlay,
        );
        return lastPosition = RelativeRect.fromRect(
          bottom & Size(anchor.size.width, 0),
          Offset.zero & overlay.size,
        );
      },
      constraints: useGrid
          ? BoxConstraints(
              minWidth: gridWidth,
              maxWidth: gridWidth,
              maxHeight: math
                  .min(
                    maxRows * (kMinInteractiveDimension + 4) + 8,
                    (media.size.height -
                            media.padding.vertical -
                            media.viewInsets.vertical) *
                        .52,
                  )
                  .clamp(0.0, double.infinity),
            )
          : null,
      menuPadding: useGrid
          ? const EdgeInsets.symmetric(
              horizontal: horizontalInset / 2,
              vertical: 4,
            )
          : null,
      clipBehavior: useGrid ? Clip.antiAlias : Clip.none,
      items: useGrid
          ? [_SelectGrid<T>(menuItems, minCellWidth, gap, targetColumns)]
          : menuItems,
    );
    if (!mounted || selected == null || !widget.enabled) return;
    didChange(selected);
    widget.onChanged?.call(selected);
  }

  Widget buildTrigger() {
    final selected = widget.items
        .where((item) => item.value == value)
        .firstOrNull;
    final type = Theme.of(context).textTheme;
    final label = DefaultTextStyle.merge(
      style: StudioStyle.isClient(context)
          ? (widget.decoration == null ? type.bodyMedium : type.bodyLarge)
          : null,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      child: selected?.child ?? const SizedBox.shrink(),
    );
    final enabled = widget.enabled && widget.items.any((item) => item.enabled);
    final decoration = widget.decoration;
    final rowLabel = widget.rowLabel;
    final row = rowLabel != null
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    rowLabel,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: StudioStyle.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: label,
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.expand_more_rounded,
                  size: 18,
                  color: StudioStyle.muted,
                ),
              ],
            ),
          )
        : Row(
            mainAxisSize: widget.isExpanded
                ? MainAxisSize.max
                : MainAxisSize.min,
            children: [
              if (widget.isExpanded)
                Expanded(child: label)
              else
                Flexible(child: label),
              const SizedBox(width: 4),
              const Icon(Icons.arrow_drop_down),
            ],
          );
    return Semantics(
      button: true,
      enabled: enabled,
      child: InkWell(
        focusNode: widget.focusNode,
        canRequestFocus: enabled,
        onFocusChange: (v) => setState(() => focused = v),
        onTap: enabled ? open : null,
        borderRadius: BorderRadius.circular(StudioStyle.controlRadius),
        child: decoration == null
            ? ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: kMinInteractiveDimension,
                ),
                child: row,
              )
            : InputDecorator(
                decoration: decoration.copyWith(enabled: enabled),
                isFocused: focused,
                isEmpty: selected == null,
                child: row,
              ),
      ),
    );
  }
}

/// The popup route owns the scroll view. Cells retain the same keyboard,
/// semantics and selection behavior as the single-column menu.
class _SelectGrid<T> extends PopupMenuEntry<T> {
  const _SelectGrid(this.cells, this.minCellWidth, this.gap, this.maxColumns);
  final List<StudioMenuItem<T>> cells;
  final double minCellWidth, gap;
  final int maxColumns;

  @override
  double get height => kMinInteractiveDimension;
  @override
  bool represents(T? value) => cells.any((cell) => cell.represents(value));
  @override
  State<_SelectGrid<T>> createState() => _SelectGridState<T>();
}

class _SelectGridState<T> extends State<_SelectGrid<T>> {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final gap = widget.gap;
      final columns =
          ((constraints.maxWidth + gap) / (widget.minCellWidth + gap))
              .floor()
              .clamp(1, widget.maxColumns);
      return Column(
        children: [
          for (int i = 0; i < widget.cells.length; i += columns)
            Row(
              spacing: gap,
              children: [
                for (int j = 0; j < columns; j++)
                  Expanded(
                    child: i + j < widget.cells.length
                        ? widget.cells[i + j]
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      );
    },
  );
}
