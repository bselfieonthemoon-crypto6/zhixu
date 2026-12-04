import 'dart:math' as math;
import 'studio_select.dart';
import 'studio_theme.dart';
import 'dialog_buttons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'account_controls.dart' show hundredths;

Future<bool> confirmGenerationQuote(
  BuildContext context,
  Map<String, dynamic> quote, {
  required String description,
  required String title,
  required String submit,
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (dialog) => _BillingDialog(
          title: title,
          description: description,
          submit: submit,
          quote: quote,
          onSubmit: () => Navigator.pop(dialog, true),
        ),
      ) ??
      false;
}

class _BillingDialog extends StatelessWidget {
  const _BillingDialog({
    required this.title,
    required this.description,
    required this.submit,
    required this.quote,
    required this.onSubmit,
    this.options = const [],
    this.error,
    this.retry,
  });
  final String title, description, submit;
  final Map<String, dynamic>? quote;
  final List<Widget> options;
  final VoidCallback? onSubmit, retry;
  final String? error;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = (quote?['items'] as List? ?? []).whereType<Map>().toList();
    final free =
        items.isNotEmpty &&
        items.every((i) => i['kind'] == 'analysis' && i['units'] == '0');
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(description, style: theme.textTheme.bodyLarge),
              ...options,
              if (error != null) ...[
                Text(
                  error!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
                TextButton(onPressed: retry, child: const Text('重新报价')),
              ] else if (quote == null)
                const LinearProgressIndicator()
              else ...[
                if (free)
                  Text('本次分析免费', style: theme.textTheme.titleMedium)
                else
                  Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: '最多预占 '),
                        TextSpan(
                          text: hundredths(quote!['maximumUnits']),
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const TextSpan(text: ' 积分'),
                      ],
                    ),
                    style: theme.textTheme.bodyMedium,
                  ),
                for (final item in items)
                  Row(
                    children: [
                      Expanded(child: Text(item['label']?.toString() ?? '交付项')),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${hundredths(item['units'])} 积分',
                          textAlign: TextAlign.end,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                if (!free)
                  Text(
                    '确认后预占积分，结果保存到账户后逐项结算，未交付项按任务状态释放预占。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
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
            FilledButton(onPressed: onSubmit, child: Text(submit)),
          ],
        ),
      ],
    );
  }
}

String itemBillingDescription(Map<String, dynamic> item) {
  final quote = BigInt.tryParse('${item['quotedUnits']}');
  final settled = BigInt.tryParse('${item['settledUnits']}');
  final released = BigInt.tryParse('${item['releasedUnits']}');
  final held =
      item['heldUnits'] ??
      (quote != null && settled != null && released != null
          ? quote - settled - released
          : null);
  final basis = item['delivery']?['settlementBasis'];
  final explanation = switch (item['status']) {
    'released' => quote == BigInt.zero ? '此项免费' : '该项预占已释放至可用余额',
    'settled' => switch (basis) {
      'server_library' => '云端结果已保存',
      'receipt' => '已收到保存回执',
      'delivery_deadline' => '已完整传输，确认期限已届满',
      'admin_settle' => '管理员已核对交付',
      _ => '该项已结算',
    },
    'delivery_review' || 'delivery_uncertain' => '正在核对交付情况',
    _ => '等待交付',
  };
  final reason = item['billingReason'];
  return '报价 ${hundredths(quote)} · 已结算 ${hundredths(settled)} · 已释放 ${hundredths(released)} · 仍预占 ${hundredths(held)} 积分\n${reason is String && reason.trim().isNotEmpty ? reason : explanation}';
}

typedef GenerationOrder = ({
  Map<String, dynamic> spec,
  Map<String, dynamic> quote,
});

Future<GenerationOrder?> reviewGeneration(
  BuildContext context,
  Map<String, dynamic> spec, {
  required String description,
  String submit = '确认提交',
  bool fixedOutput = false,
  bool discoverCount = false,
  Map<String, dynamic>? preferredOutput,
  Map<String, double> inputAspects = const {},
  required Future<Map<String, dynamic>> Function(Map<String, dynamic>) price,
}) async {
  final pixelEnhancement =
      spec['toolId'] == 'pattern-upscale' &&
      spec['parameters']?['enhancement'] != '2x放大(增强细节)';
  final exactInks =
      spec['toolId'] == 'pattern-recolor' &&
      spec['parameters']?['paletteDirection'] == '精确色值替换';
  final p = spec['parameters'];
  final fixedProof =
      spec['toolId'] == 'seamless-repeat' && p?['repeatType'] == '镜像四方连续' ||
      spec['toolId'] == 'print-placement' && p?['technique'] == '平面定位校样' ||
      spec['toolId'] == 'pattern-extract' && p?['extractMode'] == '平面原稿描线';
  if (fixedOutput ||
      fixedProof ||
      exactInks ||
      pixelEnhancement ||
      spec['toolId'] == 'production' ||
      ['analyze', 'refresh'].contains(spec['operation']) ||
      spec['outputSelection'] != null) {
    final quote = await price(spec);
    if (!context.mounted) return null;
    final accepted = await confirmGenerationQuote(
      context,
      quote,
      description: description,
      title: '核对报价',
      submit: submit,
    );
    return accepted ? (spec: spec, quote: quote) : null;
  }
  return showDialog<GenerationOrder>(
    context: context,
    builder: (_) => _OutputDialog(
      spec: spec,
      description: description,
      price: price,
      discoverCount: discoverCount,
      preferredOutput: preferredOutput,
      inputAspects: inputAspects,
      submit: submit,
    ),
  );
}

class _OutputDialog extends StatefulWidget {
  const _OutputDialog({
    required this.spec,
    required this.discoverCount,
    required this.preferredOutput,
    required this.inputAspects,
    required this.description,
    required this.price,
    required this.submit,
  });
  final Map<String, dynamic> spec;
  final bool discoverCount;
  final Map<String, dynamic>? preferredOutput;
  final Map<String, double> inputAspects;
  final String description, submit;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) price;
  @override
  State<_OutputDialog> createState() => _OutputDialogState();
}

String _autoAspectLabel(dynamic hint, Map<String, double> inputs) {
  if (hint is! Map) return '自适应';
  if (hint['perGarment'] == true) return '跟随每件母款';
  final aspect = inputs[hint['inputId']];
  if (aspect == null || !aspect.isFinite || aspect <= 0) return '跟随母款';
  var closest = '';
  var distance = double.infinity;
  for (final ratio
      in (hint['ratios'] as List? ?? const []).whereType<String>()) {
    final parts = ratio.split(':');
    if (parts.length != 2) continue;
    final width = double.tryParse(parts.first);
    final height = double.tryParse(parts.last);
    if (width == null || height == null || width <= 0 || height <= 0) continue;
    final delta = math.log(width / height / aspect).abs();
    if (delta < distance) {
      closest = ratio;
      distance = delta;
    }
  }
  return closest.isEmpty ? '跟随母款' : '跟随母款 · $closest';
}

class _OutputDialogState extends State<_OutputDialog> {
  int count = 1, minCount = 1, maxCount = 1, revision = 0;
  String resolution = '1K', ratio = 'auto';
  bool get lookbookSet =>
      widget.spec['toolId'] == 'look' &&
      widget.spec['mode'] == 'lookbook' &&
      const {'generate', 'append'}.contains(widget.spec['operation']);
  bool get fullDelivery =>
      lookbookSet ||
      const {
        'detail-page',
        'series-design',
        'batch-tryon',
        'photo',
        'angle-display',
      }.contains(widget.spec['toolId']) ||
      (widget.spec['toolId'] == 'pose-variants' &&
          (widget.spec['parameters']?['poseLibraryIds'] != null ||
              (widget.spec['inputs'] as List? ?? []).any(
                (i) => i['role'] == 'poseReference',
              )));
  bool get discoverCount =>
      widget.discoverCount ||
      fullDelivery ||
      const {
        'revision',
        'knit',
        'outfit',
        'swatch',
      }.contains(widget.spec['toolId']);
  GenerationOrder? order;
  String? error;

  @override
  void initState() {
    super.initState();
    final saved = widget.preferredOutput;
    if (widget.spec['toolId'] == 'white' &&
        widget.spec['operation'] == 'generate' &&
        saved != null) {
      final savedResolution = saved['resolution'];
      final savedRatio = saved['aspectRatio'];
      if (const {'1K', '2K', '4K'}.contains(savedResolution)) {
        resolution = savedResolution as String;
      }
      if (const {
        'auto',
        '2:3',
        '3:2',
        '1:1',
        '3:4',
        '9:16',
        '16:9',
      }.contains(savedRatio)) {
        ratio = savedRatio as String;
      }
    }
    if (const {
      'single-design',
      'inspiration',
    }.contains(widget.spec['toolId'])) {
      count = 2;
      maxCount = 2;
      resolution = '2K';
      discovered = true;
    }
    if (widget.spec['parameters']?['fabricRecipe'] != null &&
        widget.spec['parameters']?['compareGoal'] == null) {
      discovered = true;
    }
    refresh();
  }

  bool discovered = false;
  bool receivedQuantity = false;

  Future<void> refresh() async {
    final current = ++revision;
    final spec = {
      ...widget.spec,
      if (!discoverCount || discovered)
        'outputSettings': {
          'count': count,
          'resolution': resolution,
          'aspectRatio': ratio,
        },
    };
    setState(() {
      order = null;
      error = null;
    });
    try {
      final quote = await widget.price(spec);
      if (!mounted || current != revision) return;
      final quotedCount = (quote['items'] as List?)?.length ?? 0;
      final quantity = quote['outputQuantity'];
      final recommended = quantity is Map ? quantity['recommended'] : null;
      if (!receivedQuantity && recommended is int && recommended > 0) {
        maxCount = recommended;
        minCount = (quantity['minimum'] as int? ?? recommended).clamp(
          1,
          maxCount,
        );
        receivedQuantity = true;
        if (count != maxCount) {
          count = maxCount;
          discovered = true;
          await refresh();
          return;
        }
      }
      if (discoverCount && !discovered) {
        discovered = true;
        if (!receivedQuantity) {
          maxCount = math.max(1, quotedCount);
          minCount = fullDelivery ? maxCount : 1;
          count = maxCount;
        }
        await refresh();
        return;
      }
      setState(() => order = (spec: spec, quote: quote));
    } catch (e) {
      if (mounted && current == revision) setState(() => error = e.toString());
    }
  }

  Widget choice<T>(
    String label,
    T value,
    List<T> values,
    String Function(T) name,
    ValueChanged<T> change, {
    Widget Function(T)? leading,
  }) => StudioSelect<T>.field(
    key: ValueKey((label, value)),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final item in values)
        DropdownMenuItem(
          value: item,
          child: leading == null
              ? Text(name(item))
              : Row(
                  children: [
                    leading(item),
                    const SizedBox(width: 10),
                    Flexible(child: Text(name(item))),
                  ],
                ),
        ),
    ],
    onChanged: values.length <= 1
        ? null
        : (v) {
            if (v != null) {
              change(v);
              refresh();
            }
          },
  );

  Widget quantityControl(BuildContext context) {
    void change(int next) {
      count = next;
      refresh();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Text('生成数量', style: Theme.of(context).textTheme.labelLarge),
        DecoratedBox(
          decoration: BoxDecoration(
            color: StudioStyle.controlFill,
            borderRadius: BorderRadius.circular(StudioStyle.controlRadius),
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: '增加一张',
                onPressed: count < maxCount ? () => change(count + 1) : null,
                icon: const Icon(Icons.add),
              ),
              Expanded(
                child: Text(
                  '$count 张',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: '减少一张',
                onPressed: count > minCount ? () => change(count - 1) : null,
                icon: const Icon(Icons.remove),
              ),
            ],
          ),
        ),
        Text(
          minCount > 1
              ? '推荐 $maxCount 张，至少保留 $minCount 张作对照。'
              : '推荐 $maxCount 张，可减少方案。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final quote = order?.quote;
    final tool = widget.spec['toolId'];
    final editParameters = widget.spec['parameters'];
    final hasBoxes =
        tool == 'local-redesign' &&
        !['', '[]'].contains(editParameters?['regionNotes'] ?? '');
    final maskedEdit =
        hasBoxes ||
        (tool == 'local-redesign' || tool == 'pattern-drape') &&
            (widget.spec['inputs'] as List? ?? []).any(
              (i) => i['role'] == 'mask',
            );
    final doubleSize =
        tool == 'pattern-upscale' &&
        widget.spec['parameters']?['enhancement'] == '2x放大(增强细节)';
    final fixed =
        const {'region', 'outpaint', 'relight'}.contains(tool) ||
        maskedEdit ||
        doubleSize;
    return _BillingDialog(
      title: '出图设置',
      description: widget.description,
      submit: widget.submit,
      quote: quote,
      error: error,
      retry: refresh,
      onSubmit: order == null ? null : () => Navigator.pop(context, order),
      options: [
        choice(
          '出图比例',
          ratio,
          fixed
              ? ['auto']
              : [
                  'auto',
                  '2:3',
                  '3:2',
                  '1:1',
                  if (!const {'single-design', 'inspiration'}.contains(tool))
                    '3:4',
                  '9:16',
                  '16:9',
                ],
          (v) => v == 'auto'
              ? (fixed
                    ? (tool == 'outpaint' ? '按扩图画布' : '保留原图比例')
                    : tool == 'swatch'
                    ? '1:1 · 方形小样'
                    : _autoAspectLabel(
                        quote?['autoCanvas'],
                        widget.inputAspects,
                      ))
              : v,
          (v) => ratio = v,
          leading: (v) =>
              _AspectRatioIcon(v == 'auto' && tool == 'swatch' ? '1:1' : v),
        ),
        choice(
          '清晰度',
          resolution,
          ['1K', '2K', '4K'],
          (v) => v,
          (v) => resolution = v,
        ),
        if (fullDelivery)
          Text(
            lookbookSet
                ? '按所选拍摄方案交付 $count 张组图。'
                : tool == 'detail-page'
                ? '交付完整详情页，共 $count 屏。屏数可回到工具页调整。'
                : tool == 'pose-variants'
                ? '已选 $count 个动作，每个动作生成 1 张。'
                : tool == 'batch-tryon'
                ? '按配对清单生成 $count 张。'
                : tool == 'photo' || tool == 'angle-display'
                ? '已选 $count 个视角，每个视角生成 1 张。'
                : '交付 $count 张系列单品图。品类可回到工具页调整。',
          )
        else if (minCount < maxCount)
          quantityControl(context)
        else
          Text('预计生成 $count 张'),
        if (tool == 'inspiration') Text('1 张原款参考 · 交付 $count 张创意变款图'),
        if (tool == 'single-design')
          Text(
            (widget.spec['inputs'] as List? ?? []).isEmpty
                ? '文字起款 · $count 张单品设计图'
                : '1 张草图作为结构参考 · $count 张单品设计图',
          ),
        if (doubleSize) const Text('所选清晰度用于增强纹理，交付宽高各为原图的两倍。'),
        if (tool == 'outpaint') const Text('最终比例由原图和已设置的扩图边距决定。'),
        if (tool == 'relight') const Text('按原图构图调整光照。'),
        if (maskedEdit) const Text('按所选清晰度绘制选区内的部分，合成后保留原图尺寸。'),
        if (tool == 'region') const Text('选区按所选清晰度生成，合成后保留原图尺寸。'),
      ],
    );
  }
}

class _AspectRatioIcon extends StatelessWidget {
  const _AspectRatioIcon(this.ratio);
  final String ratio;

  @override
  Widget build(BuildContext context) {
    String outline;
    if (ratio == 'auto') {
      outline =
          '<path d="M9 3H5a2 2 0 0 0-2 2v4m12-6h4a2 2 0 0 1 2 2v4M3 15v4a2 2 0 0 0 2 2h4m6 0h4a2 2 0 0 0 2-2v-4"/>';
    } else {
      final parts = ratio.split(':').map(double.parse).toList();
      final aspect = parts.first / parts.last;
      final width = aspect >= 1 ? 20.0 : 20.0 * aspect;
      final height = aspect >= 1 ? 20.0 / aspect : 20.0;
      outline =
          '<rect x="${(24 - width) / 2}" y="${(24 - height) / 2}" width="$width" height="$height" rx="1.5"/>';
    }
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round">$outline</svg>',
      width: 22,
      height: 22,
      theme: SvgTheme(
        currentColor:
            DefaultTextStyle.of(context).style.color ??
            Theme.of(context).colorScheme.onSurface,
      ),
      excludeFromSemantics: true,
    );
  }
}
