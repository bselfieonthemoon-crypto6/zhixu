import 'detail_reference_input.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';
import 'draft.dart';

class ElementReferenceInput extends StatelessWidget {
  const ElementReferenceInput({
    super.key,
    required this.work,
    required this.busy,
    required this.pick,
    required this.changed,
    this.addFromDevice,
    this.addFromCloud,
    this.onDrop,
    this.annotationKey,
  });

  static const role = 'elementReferenceImage', limit = 6;
  final GlobalKey<DetailReferenceInputState>? annotationKey;
  final WorkDraft work;
  final bool busy;
  final Future<WorkImage?> Function()? pick;
  final Future<void> Function()? addFromDevice, addFromCloud;
  final Future<void> Function(List<DropItem> files)? onDrop;
  final VoidCallback changed;
  List<WorkImage> get images => work.files[role] ?? const [];

  void save(List<WorkImage> updated) {
    work.files[role] = updated;
    changed();
  }

  void move(WorkImage image, int offset) {
    final current = [...images];
    final index = current.indexOf(image);
    if (index < 0 || index + offset < 0 || index + offset >= current.length)
      return;
    current.removeAt(index);
    current.insert(index + offset, image);
    save(current);
  }

  Future<void> pickOne(BuildContext context, [WorkImage? replacing]) async {
    final image = await pick?.call();
    if (!context.mounted ||
        image == null ||
        (context.widget as ElementReferenceInput).busy)
      return;
    final current = [...images],
        index = replacing == null ? -1 : images.indexOf(replacing);
    if (replacing != null && index < 0) return;
    if (replacing == null && current.length >= limit)
      throw const FormatException('每页最多 6 张元素参考图');
    if (image.digest == work.source?.digest ||
        current.indexed.any(
          (entry) => entry.$1 != index && entry.$2.digest == image.digest,
        )) {
      throw const FormatException('请选择不同于底稿和已有参考的图片');
    }
    if (replacing == null) {
      current.add(WorkImage.withDescription(image, image.description));
    } else {
      current[index] = WorkImage.withDescription(image, replacing.description);
    }
    save(current);
  }

  @override
  Widget build(BuildContext context) => DetailReferenceInput(
    key: annotationKey ?? ValueKey('element-references:${work.id}'),
    role: role,
    label: '元素参考图',
    fieldLabel: '元素 {n} 的工艺或用途',
    fieldHint: '取这张图的盘扣造型，用于前襟',
    includeNotes: true,
    maxLength: 300,
    work: work,
    remaining: (limit - images.length).clamp(0, limit),
    enabled: !busy,
    deviceLabel: addFromDevice == null ? '添加元素参考图' : '从设备选择',
    onPickDevice:
        addFromDevice ?? (pick == null ? null : () => pickOne(context)),
    onPickCloud: addFromCloud,
    onDrop: onDrop,
    onReplace: pick == null ? null : (im) => pickOne(context, im),
    onMove: move,
    onRemove: (im) => save([...images]..remove(im)),
    onPartChanged: (im, value) {
      im.description = value;
      changed();
    },
  );
}
