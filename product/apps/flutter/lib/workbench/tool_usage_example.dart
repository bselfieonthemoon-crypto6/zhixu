import 'package:material_ui/material_ui.dart';

import '../dialog_buttons.dart';
import '../studio_api.dart';
import '../studio_theme.dart';
import '../tool_cover_image.dart';

const _examples = {
  'sketch': (
    title: '用酒红色面料实现翻领连衣裙',
    input: '一张轮廓清楚的设计稿，加一张能看清颜色和纹理的面料近照。',
    setup: '用「完整设计 · 按原稿」，选择白底呈现。让领型、腰线和裙摆作为结构依据。',
    output: '在成衣效果图里核对翻领、收腰和裙摆，再看面料的颜色与垂感。',
  ),
  'revision': (
    title: '把圆领条纹开衫改成翻领',
    input: '一张正面清楚的针织开衫图。需要指定领型时，可加一张版型参考图。',
    setup: '选择「保留面料改版型」和「毛织」，说明要改翻领，保留原有的横条纹和门襟。',
    output: '核对新领型是否到位，并检查针织纹理、门襟和条纹是否还在。',
  ),
  'production': (
    title: '为短袖衬衫准备打样与下单资料',
    input: '上传服装正面图。手头有背面图、工艺细节或实测尺寸时一并补充。',
    setup: '选品类和尺码，生成板单草稿。核对成衣尺寸和公差后，再填颜色、尺码件数和订单信息。',
    output: '导出核对后的板单与生产单。尺码、工艺、件数和交期按实际订单确认。',
  ),
};

class ToolUsageExample extends StatelessWidget {
  const ToolUsageExample({
    super.key,
    required this.api,
    required this.toolId,
    required this.toolName,
    this.cover,
  });

  final StudioApi api;
  final String toolId, toolName;
  final String? cover;

  static bool supports(String toolId) =>
      _examples.containsKey(toolId == 'knit' ? 'revision' : toolId);

  @override
  Widget build(BuildContext context) {
    final example = _examples[toolId == 'knit' ? 'revision' : toolId]!;
    return TextButton(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('${toolName}示例'),
          scrollable: true,
          content: SizedBox(
            width: 440,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: StudioStyle.itemGap,
              children: [
                Text(example.title, style: StudioStyle.sectionTitle(dialog)),
                if (cover case final digest?) ...[
                  AspectRatio(
                    aspectRatio: 3 / 2,
                    child: ToolCoverImage(
                      api: api,
                      digest: digest,
                      icon: Icons.image_outlined,
                      fit: BoxFit.contain,
                    ),
                  ),
                  Text('流程示意图', style: Theme.of(dialog).textTheme.bodySmall),
                ],
                for (final (label, value) in [
                  ('准备素材', example.input),
                  ('怎么设置', example.setup),
                  ('核对交付', example.output),
                ])
                  StudioListRow(
                    child: ListTile(title: Text(label), subtitle: Text(value)),
                  ),
              ],
            ),
          ),
          actions: [
            DialogButtons(
              children: [
                FilledButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('返回工具'),
                ),
              ],
            ),
          ],
        ),
      ),
      child: const Text('查看示例'),
    );
  }
}
