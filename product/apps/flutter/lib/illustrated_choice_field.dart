import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'studio_api.dart';
import 'studio_theme.dart';

/// The preview is display-only. Consumers receive the selected option text.
class IllustratedChoiceField extends StatefulWidget {
  const IllustratedChoiceField({
    super.key,
    required this.api,
    required this.label,
    required this.options,
    required this.previewPaths,
    required this.value,
    required this.onChanged,
    this.focusNode,
    this.optionLabels = const {},
  });

  final StudioApi api;
  final String label;
  final List<String> options;
  final Map<String, String> previewPaths, optionLabels;
  final String? value;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;

  @override
  State<IllustratedChoiceField> createState() => _IllustratedChoiceFieldState();
}

class _IllustratedChoiceFieldState extends State<IllustratedChoiceField> {
  final _previews = <String, Future<Uint8List>>{};

  @override
  void didUpdateWidget(IllustratedChoiceField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api) _previews.clear();
  }

  Widget _preview(String? path) {
    const placeholder = Center(
      child: Icon(Icons.accessibility_new_outlined, color: StudioStyle.muted),
    );
    if (path == null) return placeholder;
    return FutureBuilder<Uint8List>(
      future: _previews.putIfAbsent(
        path,
        () => widget.api.bytes(path, maxBytes: 256 * 1024),
      ),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: IconButton(
              tooltip: '重新加载示意图',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => _previews.remove(path)),
            ),
          );
        }
        final bytes = snapshot.data;
        if (bytes == null) return placeholder;
        return Image.memory(
          bytes,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
        );
      },
    );
  }

  Widget _card(String option, double width) {
    final selected = widget.value == option;
    return SizedBox(
      width: width,
      child: Semantics(
        selected: selected,
        button: true,
        inMutuallyExclusiveGroup: true,
        child: Material(
          color: selected ? StudioStyle.lime : StudioStyle.rowFill,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            focusNode: option == widget.options.first ? widget.focusNode : null,
            onTap: () => widget.onChanged(option),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: 2 / 3,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: StudioStyle.surface,
                        child: _preview(widget.previewPaths[option]),
                      ),
                      if (selected)
                        const Positioned(
                          top: 4,
                          right: 4,
                          child: CircleAvatar(
                            radius: 10,
                            backgroundColor: StudioStyle.lime,
                            child: Icon(
                              Icons.check,
                              size: 14,
                              color: StudioStyle.ink,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 2,
                  ),
                  child: Text(
                    widget.optionLabels[option] ?? option,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(widget.label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: StudioStyle.itemGap),
      LayoutBuilder(
        builder: (_, constraints) {
          const gap = StudioStyle.itemGap;
          final columns = ((constraints.maxWidth + gap) / (88 + gap))
              .floor()
              .clamp(1, 5);
          final width = ((constraints.maxWidth - gap * (columns - 1)) / columns)
              .clamp(0.0, 124.0);
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final option in widget.options) _card(option, width),
            ],
          );
        },
      ),
    ],
  );
}
