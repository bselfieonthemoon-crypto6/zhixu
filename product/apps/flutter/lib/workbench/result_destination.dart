import 'package:material_ui/material_ui.dart';
import '../module_buttons.dart';
import '../studio_api.dart';
import 'draft.dart';

typedef ResultDestination = ({String tool, String role});
typedef ResultRecommendation = ({ResultDestination destination, String label});

ResultRecommendation? recommendedResultUse(String? source) => switch (source) {
  'revision' ||
  'knit' => (destination: (tool: source!, role: 'refImage'), label: '继续改这版'),
  'elements' => (
    destination: (tool: 'elements', role: 'originalImage'),
    label: '继续改这版',
  ),
  'region' => (destination: (tool: 'region', role: 'image'), label: '继续改这版'),
  'single-design' || 'style-blend' || 'category-transfer' => (
    destination: (tool: 'series-design', role: 'master'),
    label: '用作系列母款',
  ),
  'lineart-extract' => (
    destination: (tool: 'sketch', role: 'sketch'),
    label: '用线稿做成衣效果',
  ),
  'series-design' => (destination: (tool: 'recolor', role: 'originalImage'), label: '开发单品配色'),
  'white' => (
    destination: (tool: 'look', role: 'garmentFront'),
    label: '生成模特 LOOK',
  ),
  'swatch' => (destination: (tool: 'tryon', role: 'swatch'), label: '用这块布看上身'),
  'pattern-generate' ||
  'pattern-extract' ||
  'pattern-transfer' ||
  'pattern-recolor' ||
  'pattern-upscale' ||
  'seamless-repeat' => (
    destination: (tool: 'pattern-drape', role: 'pattern'),
    label: '把花型用到服装上',
  ),
  'virtual-fitting' || 'dynamic-tryon' => (
    destination: (tool: 'pose-variants', role: 'model'),
    label: '用这张试衣图换姿势',
  ),
  'hero-optimize' => (
    destination: (tool: 'detail-page', role: 'product'),
    label: '用主图做详情页',
  ),
  'recolor' => (
    destination: (tool: 'recolor', role: 'originalImage'),
    label: '继续改色',
  ),
  'sketch' ||
  'tryon' ||
  'photo' ||
  'look' ||
  'outfit' => (destination: (tool: 'region', role: 'image'), label: '框选修改'),
  _ => null,
};

/// Carries the chosen destination through the app shell to the workbench.
class RoutedResult extends PickedFileData {
  final ResultDestination destination;
  final String? sourcePage, sourceJob;
  const RoutedResult(
    super.name,
    super.bytes,
    super.mime, {
    required super.galleryId,
    required this.destination,
    this.sourcePage,
    this.sourceJob,
  });
}

Future<ResultDestination?> selectResultDestination(
  BuildContext context,
  WorkCatalog catalog, {
  bool primaryGarment = false,
}) async {
  Future<String?> select(String title, List<Json> choices, String label) =>
      showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(sheet).textTheme.titleMedium),
                const SizedBox(height: 12),
                ModuleButtons(
                  minWidth: 120,
                  children: [
                    for (final choice in choices)
                      OutlinedButton(
                        onPressed: () => Navigator.pop(sheet, choice['id']),
                        child: Text(choice[label]),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

  final available = catalog.directoryTools
      .where((t) => records(t['inputs']).isNotEmpty)
      .toList();
  if (available.isEmpty) throw const FormatException('当前没有可接收图片的创作工具');
  final tool = await select('用这张结果继续创作', available, 'name');
  if (!context.mounted || tool == null) return null;
  final definition = catalog.tool(tool);
  final slots = records(definition['inputs']);
  final role =
      slots.length == 1 ||
          (primaryGarment &&
              [
                'look',
                'white',
                'recolor',
                'revision',
                'knit',
                'region',
                'elements',
                'tryon',
                'production',
              ].contains(tool))
      ? slots.first['id'] as String
      : await select('在${definition['name']}中用作', slots, 'label');
  return role == null ? null : (tool: tool, role: role);
}
