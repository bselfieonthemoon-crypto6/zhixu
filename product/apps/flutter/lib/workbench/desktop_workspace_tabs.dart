import 'package:material_ui/material_ui.dart';

import '../studio_theme.dart';
import 'draft.dart';

class DesktopWorkspaceTabs extends StatefulWidget {
  const DesktopWorkspaceTabs({
    super.key,
    required this.tabs,
    required this.activeId,
    required this.onOpen,
    required this.onClose,
    required this.onReorder,
  });

  final List<WorkDraft> tabs;
  final String activeId;
  final ValueChanged<WorkDraft> onOpen;
  final ValueChanged<WorkDraft>? onClose;
  final ReorderCallback onReorder;

  @override
  State<DesktopWorkspaceTabs> createState() => _DesktopWorkspaceTabsState();
}

class _DesktopWorkspaceTabsState extends State<DesktopWorkspaceTabs> {
  static const double tabExtent = 174;
  static const double arrowWidth = 36;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    revealActiveTab();
  }

  @override
  void didUpdateWidget(DesktopWorkspaceTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeId != oldWidget.activeId) revealActiveTab();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void revealActiveTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final index = widget.tabs.indexWhere((tab) => tab.id == widget.activeId);
      if (index < 0) return;
      final position = scroll.position;
      final leading = index * tabExtent;
      final trailing = leading + tabExtent;
      final visibleEnd = position.pixels + position.viewportDimension;
      final target = leading < position.pixels
          ? leading
          : trailing > visibleEnd
          ? trailing - position.viewportDimension
          : position.pixels;
      final offset = target.clamp(0.0, position.maxScrollExtent);
      if (offset != position.pixels) scroll.jumpTo(offset);
    });
  }

  void scrollByPage(int direction) {
    if (!scroll.hasClients) return;
    final position = scroll.position;
    final page = position.viewportDimension * 0.8;
    final offset = (position.pixels + direction * page).clamp(
      0.0,
      position.maxScrollExtent,
    );
    scroll.animateTo(
      offset,
      duration: const Duration(milliseconds: 210),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = widget.tabs.length * tabExtent;
        final overflow = contentWidth > constraints.maxWidth;
        final viewportWidth = constraints.maxWidth - 2 * arrowWidth;

        Widget arrow(int direction, IconData icon, String label) =>
            AnimatedBuilder(
              animation: scroll,
              builder: (context, _) {
                final offset = scroll.hasClients ? scroll.offset : 0.0;
                final canScroll = direction < 0
                    ? offset > 0.5
                    : offset < contentWidth - viewportWidth - 0.5;
                return SizedBox(
                  width: arrowWidth,
                  child: IconButton(
                    tooltip: label,
                    iconSize: 20,
                    icon: Icon(icon),
                    onPressed: canScroll ? () => scrollByPage(direction) : null,
                  ),
                );
              },
            );

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (overflow) arrow(-1, Icons.chevron_left, '向左浏览工作页'),
            Expanded(
              child: ReorderableListView.builder(
                scrollController: scroll,
                padding: const EdgeInsets.only(bottom: 4),
                buildDefaultDragHandles: false,
                scrollDirection: Axis.horizontal,
                itemExtent: tabExtent,
                itemCount: widget.tabs.length,
                onReorderItem: widget.onReorder,
                itemBuilder: (context, index) {
                  final tab = widget.tabs[index];
                  return Padding(
                    key: ValueKey(tab.id),
                    padding: const EdgeInsets.only(right: 8),
                    child: _DesktopWorkspaceTab(
                      tab: tab,
                      index: index,
                      active: widget.activeId == tab.id,
                      onOpen: () => widget.onOpen(tab),
                      onClose: widget.onClose == null
                          ? null
                          : () => widget.onClose!(tab),
                    ),
                  );
                },
              ),
            ),
            if (overflow) arrow(1, Icons.chevron_right, '向右浏览工作页'),
          ],
        );
      },
    ),
  );
}

class _DesktopWorkspaceTab extends StatefulWidget {
  const _DesktopWorkspaceTab({
    required this.tab,
    required this.index,
    required this.active,
    required this.onOpen,
    this.onClose,
  });

  final WorkDraft tab;
  final int index;
  final bool active;
  final VoidCallback onOpen;
  final VoidCallback? onClose;

  @override
  State<_DesktopWorkspaceTab> createState() => _DesktopWorkspaceTabState();
}

class _DesktopWorkspaceTabState extends State<_DesktopWorkspaceTab> {
  bool hovered = false;
  bool focused = false;

  @override
  Widget build(BuildContext context) {
    final showClose = (hovered || focused) && widget.onClose != null;
    final colors = Theme.of(context).colorScheme;
    return MouseRegion(
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Positioned.fill(
            child: ReorderableDelayedDragStartListener(
              index: widget.index,
              child: Semantics(
                selected: widget.active,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 35),
                    backgroundColor: widget.active
                        ? StudioStyle.lime
                        : StudioStyle.lilac,
                    foregroundColor: StudioStyle.ink,
                    elevation: 1,
                    shadowColor: StudioStyle.sheetShadow,
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: widget.onOpen,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.tab.pinned)
                          const Icon(Icons.push_pin, size: 14),
                        Text(widget.tab.title),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 6,
            child: Focus(
              canRequestFocus: false,
              onFocusChange: (value) => setState(() => focused = value),
              child: IgnorePointer(
                ignoring: !showClose,
                child: AnimatedOpacity(
                  opacity: showClose ? 1 : 0,
                  duration: const Duration(milliseconds: 100),
                  alwaysIncludeSemantics: true,
                  child: SizedBox.square(
                    dimension: 27,
                    child: IconButton(
                      key: ValueKey('desktop-close-workspace:${widget.tab.id}'),
                      tooltip: '关闭工作页「${widget.tab.title}」',
                      style: IconButton.styleFrom(
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: colors.error,
                        foregroundColor: colors.onError,
                      ),
                      iconSize: 17,
                      icon: const Icon(Icons.close),
                      onPressed: widget.onClose,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
