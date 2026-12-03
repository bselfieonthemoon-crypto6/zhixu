import 'package:material_ui/material_ui.dart';

import 'account_controls.dart';
import 'admin_console.dart';

Future<void> showCatalogEditor(
  BuildContext context, {
  required bool package,
  Json? existing,
  required Future<void> Function(Json) save,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) =>
      _CatalogEditor(package: package, existing: existing, save: save),
);

class _CatalogEditor extends StatefulWidget {
  const _CatalogEditor({
    required this.package,
    this.existing,
    required this.save,
  });
  final bool package;
  final Json? existing;
  final Future<void> Function(Json) save;
  @override
  State<_CatalogEditor> createState() => _CatalogEditorState();
}

class _CatalogEditorState extends State<_CatalogEditor> {
  final form = GlobalKey<FormState>();
  late final values = <String, String>{
    if (widget.existing case final item?) ...{
      'amountFen': hundredths(item['originalAmountFen'] ?? item['amountFen']),
      'discountFen': item['originalAmountFen'] == null
          ? ''
          : hundredths(item['amountFen']),
      'creditUnits': hundredths(item['creditUnits']),
    },
  };
  bool saving = false, attempted = false;
  String failure = '';

  String value(String key) => values[key]?.trim() ?? '';

  BigInt? units(String key) {
    try {
      return BigInt.parse(toUnits(value(key)));
    } on FormatException {
      return null;
    }
  }

  // The package API accepts 11/12 digits in minor units. The recharge API
  // accepts 10 digits for amount, 9 for rate and 13 for the resulting credit.
  static const lengths = {
    'amountFen': 11,
    'discountFen': 11,
    'creditUnits': 12,
    'minAmountFen': 10,
    'maxAmountFen': 10,
    'creditUnitsPerYuan': 9,
  };
  static final hundred = BigInt.from(100);
  static final creditCap = BigInt.parse('9999999999999');

  String? invalid(String key) {
    if (key == 'name') {
      if (value(key).isEmpty) return '请输入套餐名称';
      return value(key).length > 100 ? '套餐名称最多 100 个字符' : null;
    }
    if (key == 'description') {
      return value(key).length > 1000 ? '套餐说明最多 1000 个字符' : null;
    }
    if (key == 'discountFen' && value(key).isEmpty) return null;
    final n = units(key);
    if (n == null || n <= BigInt.zero) return '请输入大于 0 的数值，最多两位小数';
    if (key == 'discountFen' &&
        units('amountFen') != null &&
        n >= units('amountFen')!) {
      return '折扣价须低于原价';
    }
    final digits = lengths[key]!;
    final whole = key == 'minAmountFen' || key == 'maxAmountFen';
    if (n.toString().length > digits) {
      final max = BigInt.parse('9' * digits);
      return '最大可填 ${whole ? max ~/ hundred : hundredths(max)}';
    }
    if (whole && n % hundred != BigInt.zero) {
      return '充值金额须为整元';
    }
    if (key == 'maxAmountFen') {
      final min = units('minAmountFen');
      if (min != null && n < min) return '最高金额须大于或等于最低金额';
    }
    if (key == 'creditUnitsPerYuan') {
      final max = units('maxAmountFen');
      if (max != null && max ~/ hundred * n > creditCap) {
        return '按最高金额充值，到账积分不能超过 ${hundredths(creditCap)}';
      }
    }
    return null;
  }

  Future<void> submit() async {
    if (saving) return;
    setState(() => attempted = true);
    if (!form.currentState!.validate()) return;
    final body = <String, dynamic>{
      if (widget.package) ...{
        if (widget.existing == null) ...{
          'name': value('name'),
          'description': value('description'),
          'creditUnits': units('creditUnits').toString(),
        },
        'amountFen': (units('discountFen') ?? units('amountFen')).toString(),
        if (value('discountFen').isNotEmpty)
          'originalAmountFen': units('amountFen').toString(),
      } else ...{
        'minAmountFen': units('minAmountFen').toString(),
        'maxAmountFen': units('maxAmountFen').toString(),
        'creditUnitsPerYuan': units('creditUnitsPerYuan').toString(),
        'stepFen': '100',
      },
    };
    setState(() {
      saving = true;
      failure = '';
    });
    try {
      await widget.save(body);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        setState(() {
          saving = false;
          failure = '保存失败：$e';
        });
    }
  }

  Widget field(String key, String label, {String? hint}) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      decoration: InputDecoration(labelText: label, hintText: hint),
      initialValue: values[key],
      enabled: !saving,
      maxLines: key == 'description' ? 2 : 1,
      keyboardType: lengths.containsKey(key)
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      onChanged: (text) => setState(() {
        values[key] = text;
        failure = '';
      }),
      validator: (_) => invalid(key),
    ),
  );

  String get preview {
    if (widget.package) {
      if (invalid('amountFen') != null ||
          invalid('discountFen') != null ||
          invalid('creditUnits') != null) {
        return '填写售价和到账积分后可预览。';
      }
      return '支付 ¥${hundredths(units("discountFen") ?? units("amountFen"))}，到账 ${hundredths(units("creditUnits"))} 积分。';
    }
    if ([
      'minAmountFen',
      'maxAmountFen',
      'creditUnitsPerYuan',
    ].any((k) => invalid(k) != null)) {
      return '填写整元充值范围和每元积分后可预览。';
    }
    final min = units('minAmountFen')!,
        max = units('maxAmountFen')!,
        rate = units('creditUnitsPerYuan')!;
    String example(BigInt fen) =>
        '充值 ¥${hundredths(fen)}，到账 ${hundredths(fen ~/ hundred * rate)} 积分';
    return min == max ? '${example(min)}。' : '${example(min)}\n${example(max)}';
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      scrollable: true,
      title: Text(
        widget.existing != null
            ? '修改套餐价格'
            : widget.package
            ? '新建积分套餐'
            : '新建充值规则',
      ),
      content: SizedBox(
        width: 496,
        child: Form(
          key: form,
          autovalidateMode: attempted
              ? AutovalidateMode.always
              : AutovalidateMode.disabled,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.existing == null ? '保存为草稿，发布后生效。' : '保存后，新订单按此价格结算。',
                style: const TextStyle(color: consoleMuted),
              ),
              const SizedBox(height: 20),
              if (widget.package) ...[
                if (widget.existing == null) ...[
                  field('name', '套餐名称'),
                  field('description', '套餐说明（选填）'),
                ],
                field('amountFen', '原价（元）', hint: '例如 99.90'),
                if (widget.existing == null)
                  field('creditUnits', '到账积分', hint: '例如 1100'),
                field('discountFen', '折扣价（元，选填）', hint: '留空按原价销售'),
              ] else ...[
                field('minAmountFen', '最低充值（整元）'),
                field('maxAmountFen', '最高充值（整元）'),
                field('creditUnitsPerYuan', '每充值 1 元获得的积分'),
              ],
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xffedf6f1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '到账预览',
                        style: TextStyle(
                          color: consoleGreen,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(preview),
                    ],
                  ),
                ),
              ),
              if (failure.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    failure,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: saving ? null : submit,
          child: Text(
            saving
                ? '保存中…'
                : widget.existing != null
                ? '保存并生效'
                : '保存草稿',
          ),
        ),
      ],
    ),
  );
}
