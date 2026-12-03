import 'package:material_ui/material_ui.dart';
import '../dialog_buttons.dart';
import '../studio_theme.dart';
import 'draft.dart' show Json;

class RecolorPicker extends StatefulWidget {
  const RecolorPicker({
    super.key,
    required this.label,
    required this.initial,
    required this.presets,
  });
  final String label, initial;
  final List<Json> presets;

  @override
  State<RecolorPicker> createState() => _RecolorPickerState();
}

class _RecolorPickerState extends State<RecolorPicker> {
  static final validHex = RegExp(r'^#[0-9a-fA-F]{6}$');
  late final field = TextEditingController(text: widget.initial);
  late HSVColor color = validHex.hasMatch(widget.initial)
      ? fromHex(widget.initial)
      : HSVColor.fromAHSV(1, 0, 0, 1);
  HSVColor fromHex(String hex) => HSVColor.fromColor(
    Color(0xff000000 | int.parse(hex.substring(1), radix: 16)),
  );

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void select(HSVColor next) {
    final rgb = next.toColor().toARGB32() & 0xffffff;
    final text = '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
    setState(() {
      color = next;
      field.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
  }

  HSVColor parseSelection(String hex) {
    final next = fromHex(hex);
    return next.saturation == 0 ? next.withHue(color.hue) : next;
  }

  Widget palette() => SizedBox(
    height: 144,
    child: LayoutBuilder(
      builder: (_, box) {
        void pick(Offset point) => select(
          color
              .withSaturation((point.dx / box.maxWidth).clamp(0, 1))
              .withValue((1 - point.dy / box.maxHeight).clamp(0, 1)),
        );
        return Semantics(
          label: '饱和度与明度选色板',
          value:
              '饱和度 ${(color.saturation * 100).round()}%，明度 ${(color.value * 100).round()}%',
          child: GestureDetector(
            key: const ValueKey('recolor-palette'),
            onTapUp: (e) => pick(e.localPosition),
            onPanStart: (e) => pick(e.localPosition),
            onPanUpdate: (e) => pick(e.localPosition),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.white,
                      HSVColor.fromAHSV(1, color.hue, 1, 1).toColor(),
                    ],
                  ),
                ),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black],
                    ),
                  ),
                  child: Align(
                    alignment: Alignment(
                      2 * color.saturation - 1,
                      1 - 2 * color.value,
                    ),
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color.toColor(),
                        border: Border.all(color: Colors.white, width: 2.5),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 3),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final valid = validHex.hasMatch(field.text);
    return AlertDialog(
      title: Text(widget.label),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              palette(),
              Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    height: 12,
                    margin: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xffff0000),
                          Color(0xffffff00),
                          Color(0xff00ff00),
                          Color(0xff00ffff),
                          Color(0xff0000ff),
                          Color(0xffff00ff),
                          Color(0xffff0000),
                        ],
                      ),
                    ),
                  ),
                  Semantics(
                    label: '色相',
                    child: Slider(
                      value: color.hue,
                      max: 360,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 16,
                      ),
                      activeColor: Colors.transparent,
                      inactiveColor: Colors.transparent,
                      thumbColor: StudioStyle.ink,
                      semanticFormatterCallback: (v) => '${v.round()} 度',
                      onChanged: (v) => select(color.withHue(v)),
                    ),
                  ),
                ],
              ),
              TextFormField(
                controller: field,
                maxLength: 7,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'HEX 色值',
                  hintText: '#RRGGBB',
                  counterText: '',
                  errorText: valid ? null : '请输入 # 和六位十六进制色值',
                  prefixIcon: Icon(
                    Icons.circle,
                    color: color.toColor(),
                    shadows: const [
                      Shadow(color: Colors.black26, blurRadius: 2),
                    ],
                  ),
                ),
                onChanged: (text) => setState(() {
                  if (validHex.hasMatch(text)) color = parseSelection(text);
                }),
              ),
              const SizedBox(height: 16),
              Text('预设色', style: Theme.of(context).textTheme.labelLarge),
              Wrap(
                children: [
                  for (final p in widget.presets)
                    IconButton(
                      tooltip: p['name'],
                      onPressed: () => select(parseSelection(p['hex'])),
                      icon: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: fromHex(p['hex']).toColor(),
                          borderRadius: BorderRadius.circular(5),
                          boxShadow: const [
                            BoxShadow(color: Colors.black26, blurRadius: 3),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        DialogButtons(
          children: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: valid
                  ? () => Navigator.pop(context, field.text.toUpperCase())
                  : null,
              child: const Text('使用色值'),
            ),
          ],
        ),
      ],
    );
  }
}
