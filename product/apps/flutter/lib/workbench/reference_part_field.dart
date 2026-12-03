import 'package:material_ui/material_ui.dart';
import '../studio_theme.dart' show StudioMenuItem;

/// Edits the per-image text that is stored in the draft and sent with the image.
class ReferencePartField extends StatefulWidget {
  const ReferencePartField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = '对应部位',
    this.hint = '输入或选择部位',
    this.includeNotes = false,
    this.enabled = true,
    this.maxLength = 100,
    this.onPreset,
    this.onSubmitted,
    this.focusNode,
  });

  final String value, label, hint;
  final bool includeNotes, enabled;
  final FocusNode? focusNode;
  final VoidCallback? onPreset, onSubmitted;
  final int maxLength;
  final ValueChanged<String> onChanged;

  @override
  State<ReferencePartField> createState() => _PartFieldState();
}

class _PartFieldState extends State<ReferencePartField> {
  static const parts = ['领口', '肩部', '袖口', '门襟', '口袋', '下摆', '背部', '面料纹理'];
  late final field = TextEditingController(text: widget.value);

  String withPart(String part) {
    if (!widget.includeNotes) return part;
    final text = field.text.trim();
    final split = text.indexOf(' · ');
    final note = parts.contains(text)
        ? ''
        : split > 0 && parts.contains(text.substring(0, split))
        ? text.substring(split + 3)
        : text;
    return note.isEmpty ? part : '$part · $note';
  }

  void setText(String value) {
    field.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  @override
  void didUpdateWidget(ReferencePartField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != field.text && widget.value != oldWidget.value) {
      setText(widget.value);
    }
  }

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void selectPart(String part) {
    final value = withPart(part);
    setText(value);
    widget.onChanged(value);
    widget.onPreset?.call();
  }

  @override
  Widget build(BuildContext context) {
    final inline = widget.onPreset != null;
    final input = TextField(
      controller: field,
      enabled: widget.enabled,
      focusNode: widget.focusNode,
      maxLength: widget.maxLength,
      onChanged: widget.onChanged,
      textInputAction: TextInputAction.done,
      onSubmitted: widget.onSubmitted == null
          ? null
          : (_) => widget.onSubmitted!(),
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        counterText: '',
        suffixIcon: inline
            ? null
            : PopupMenuButton<String>(
                tooltip: '选择常用部位',
                enabled: widget.enabled,
                icon: const Icon(Icons.arrow_drop_down),
                itemBuilder: (_) => [
                  for (final part in parts)
                    StudioMenuItem(
                      value: part,
                      enabled:
                          withPart(part).characters.length <= widget.maxLength,
                      child: Text(part),
                    ),
                ],
                onSelected: selectPart,
              ),
      ),
    );
    if (!inline) return input;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final part in parts)
              ActionChip(
                label: Text(part),
                onPressed:
                    widget.enabled &&
                        withPart(part).characters.length <= widget.maxLength
                    ? () => selectPart(part)
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 12),
        input,
      ],
    );
  }
}
