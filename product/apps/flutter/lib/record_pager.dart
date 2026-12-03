import 'package:material_ui/material_ui.dart';
import 'studio_theme.dart';

const recordPageSize = 20;

class RecordPager extends StatelessWidget {
  const RecordPager({
    super.key,
    required this.page,
    required this.hasNext,
    required this.onPrevious,
    required this.onNext,
    this.busy = false,
  });

  final int page;
  final bool hasNext, busy;
  final VoidCallback? onPrevious, onNext;

  @override
  Widget build(BuildContext context) {
    if (page == 0 && !hasNext) return const SizedBox.shrink();
    final textStyle = Theme.of(context).textTheme.labelLarge;
    final scaledSize = MediaQuery.textScalerOf(
      context,
    ).scale(textStyle?.fontSize ?? 14);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: StudioStyle.itemGap),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: StudioStyle.surface,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(
                color: Color(0x10000000),
                blurRadius: 12,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: SizedBox(
              width: 304,
              height: StudioStyle.controlHeight,
              child: LayoutBuilder(
                builder: (_, constraints) {
                  final showLabels =
                      constraints.maxWidth >= 152 + scaledSize * 8;
                  return Row(
                    spacing: StudioStyle.itemGap,
                    children: [
                      Expanded(
                        child: _turn(previous: true, showLabel: showLabels),
                      ),
                      Flexible(
                        child: Semantics(
                          liveRegion: true,
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: StudioStyle.lime,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '第 ${page + 1} 页',
                                style: textStyle?.copyWith(
                                  color: StudioStyle.ink,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: _turn(previous: false, showLabel: showLabels),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _turn({required bool previous, required bool showLabel}) {
    final label = previous ? '上一页' : '下一页';
    final arrow = Icon(
      previous ? Icons.chevron_left : Icons.chevron_right,
      size: 20,
    );
    final action = busy || (previous ? page == 0 : !hasNext)
        ? null
        : (previous ? onPrevious : onNext);
    const disabledInk = Color(0xff8b928d);
    return SizedBox.expand(
      child: IconButton(
        tooltip: label,
        onPressed: action,
        style: IconButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          backgroundColor: StudioStyle.controlFill,
          foregroundColor: StudioStyle.ink,
          disabledBackgroundColor: const Color(0xfff6f7f7),
          disabledForegroundColor: disabledInk,
        ),
        icon: showLabel
            ? ExcludeSemantics(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (previous) arrow,
                      Text(
                        label,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: action == null ? disabledInk : StudioStyle.ink,
                        ),
                      ),
                      if (!previous) arrow,
                    ],
                  ),
                ),
              )
            : arrow,
      ),
    );
  }
}

/// Each boundary is returned by the server, including the one after page one.
class RecordCursor {
  final _starts = <String?>[null];
  int page = 0;
  bool get hasNext => _starts.length > page + 1;
  String? start(int index) => _starts[index];
  void reset() {
    _starts.removeRange(1, _starts.length);
    page = 0;
  }

  void accept(int index, String? next) {
    _starts.removeRange(index + 1, _starts.length);
    if (next != null) _starts.add(next);
    page = index;
  }

  Widget controls(bool busy, void Function(int) load) => RecordPager(
    page: page,
    hasNext: hasNext,
    busy: busy,
    onPrevious: () => load(page - 1),
    onNext: () => load(page + 1),
  );
}
