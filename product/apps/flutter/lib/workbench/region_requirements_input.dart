import 'package:material_ui/material_ui.dart';
import '../studio_theme.dart';
import 'draft.dart';
import 'image_editor_surface.dart';

/// Keeps the full annotation canvas off the work page while retaining a
/// direct edit target for each saved region.
class RegionRequirementsInput extends StatelessWidget {
  const RegionRequirementsInput({super.key, required this.work, this.onEdit});

  final WorkDraft work;
  final ValueChanged<int?>? onEdit;

  Future<void> open(BuildContext context) async {
    if (work.selections.isEmpty) {
      onEdit?.call(null);
      return;
    }
    final source = work.source;
    final regions = List.of(work.selections);
    final selected = await showImageEditor<String>(
      context: context,
      builder: (route) => ImageEditorPanel(
        title: '修改部位',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, region) in regions.indexed)
              StudioListRow(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: StudioStyle.lilacSoft,
                    foregroundColor: StudioStyle.ink,
                    radius: 16,
                    child: Text('${index + 1}'),
                  ),
                  title: Text(
                    region.note.trim().isEmpty ? '填写区域修改要求' : region.note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: region.reference == null
                      ? null
                      : Text(
                          '参考图 · ${region.reference!.file.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(route, region.id),
                ),
              ),
          ],
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(route, ''),
            icon: const Icon(Icons.crop_free),
            label: const Text('编辑选区'),
          ),
        ],
      ),
    );
    if (!context.mounted || selected == null) return;
    final active = context.widget;
    if (active is! RegionRequirementsInput ||
        active.work != work ||
        work.source != source)
      return;
    if (selected.isEmpty) {
      active.onEdit?.call(null);
      return;
    }
    final index = work.selections.indexWhere((region) => region.id == selected);
    if (index >= 0) active.onEdit?.call(index);
  }

  @override
  Widget build(BuildContext context) {
    final integrated = work.params.containsKey('creativePrompt');
    final count = work.selections.length;
    final combinesTargets =
        integrated &&
        count > 0 &&
        work.files['mask']?.isNotEmpty != true &&
        ((work.params['parts'] ?? '').toString().trim().isNotEmpty ||
            work.files['partReferences']?.isNotEmpty == true);
    final pending = work.selections
        .where((region) => region.note.trim().isEmpty)
        .length;
    final status = count == 0
        ? (work.source == null ? '先添加款式图' : '框出需要修改的部位')
        : '已选 $count 处${pending == 0 ? '' : ' · $pending 处待说明'}';
    return StudioListRow(
      child: ListTile(
        leading: const Icon(Icons.crop_free),
        title: Text(integrated ? '框选修改范围' : '区域修改要求'),
        subtitle: Text(
          combinesTargets
              ? '$status\n同时应用其他部位设置，框外也可能变化。若要锁定框外，请清除独立部位设置或上传蒙版。'
              : status,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onEdit == null ? null : () => open(context),
      ),
    );
  }
}
