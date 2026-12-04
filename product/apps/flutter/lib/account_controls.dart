import 'studio_select.dart';
import 'management_widgets.dart';
import 'studio_theme.dart';
import 'dialog_buttons.dart';
import 'record_pager.dart';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'studio_api.dart';
import 'account_journal_native.dart'
    if (dart.library.js_interop) 'account_journal_web.dart';

typedef Json = Map<String, dynamic>;

String hundredths(Object? input) {
  final n = BigInt.tryParse(input?.toString() ?? '');
  if (n == null) return '—';
  final digits = n.abs().toString().padLeft(3, '0');
  final decimal = digits
      .substring(digits.length - 2)
      .replaceFirst(RegExp(r'0+$'), '');
  return '${n.isNegative ? '-' : ''}${digits.substring(0, digits.length - 2)}${decimal.isEmpty ? '' : '.$decimal'}';
}

String toUnits(String input) {
  if (!RegExp(r'^-?\d{1,13}(\.\d{1,2})?$').hasMatch(input)) {
    throw const FormatException('请输入最多两位小数的数值');
  }
  final parts = input.replaceFirst('-', '').split('.');
  final result =
      BigInt.parse(parts.first) * BigInt.from(100) +
      BigInt.parse(parts.length == 1 ? '0' : parts.last.padRight(2, '0'));
  return (input.startsWith('-') ? -result : result).toString();
}

class InputSpec {
  const InputSpec(
    this.key,
    this.label, {
    this.initial = '',
    this.optional = false,
    this.secret = false,
    this.numeric = false,
    this.choices = const {},
    this.multiline = false,
    this.minLength = 1,
  });
  final String key, label, initial;
  final bool optional, secret, numeric, multiline;
  final int minLength;
  final Map<String, String> choices;
}

Future<Map<String, String>?> collectFields(
  BuildContext context,
  String title,
  List<InputSpec> fields, {
  String submit = '确认',
  String? note,
  String? selectableNote,
}) {
  return showDialog<Map<String, String>>(
    context: context,
    builder: (_) => _FieldsDialog(title, fields, submit, note, selectableNote),
  );
}

class _FieldsDialog extends StatefulWidget {
  const _FieldsDialog(
    this.title,
    this.fields,
    this.submit,
    this.note,
    this.selectableNote,
  );
  final String title, submit;
  final String? note, selectableNote;
  final List<InputSpec> fields;
  @override
  State<_FieldsDialog> createState() => _FieldsDialogState();
}

class _FieldsDialogState extends State<_FieldsDialog> {
  final form = GlobalKey<FormState>();
  late final values = {
    for (final f in widget.fields)
      f.key: f.initial.isNotEmpty || f.choices.isEmpty
          ? f.initial
          : f.choices.keys.first,
  };
  Widget choiceField(BuildContext context, InputSpec f) {
    final items = [
      for (final entry in f.choices.entries)
        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
    ];
    final decoration = InputDecoration(labelText: f.label);
    void change(String? value) {
      if (value != null) values[f.key] = value;
    }

    if (StudioStyle.isClient(context)) {
      return StudioSelect<String>.field(
        initialValue: values[f.key],
        decoration: decoration,
        items: items,
        onChanged: change,
      );
    }
    return DropdownButtonFormField<String>(
      initialValue: values[f.key],
      isExpanded: true,
      decoration: decoration,
      items: items,
      onChanged: change,
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = Text(widget.title);
    final content = Material(
      color: Colors.transparent,
      child: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          padding: widget.fields.isEmpty
              ? EdgeInsets.zero
              : const EdgeInsets.only(top: StudioStyle.groupGap),
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: StudioStyle.groupGap,
              children: [
                if (widget.note != null) Text(widget.note!),
                if (widget.selectableNote != null)
                  SelectableText(widget.selectableNote!),
                for (final f in widget.fields)
                  f.choices.isNotEmpty
                      ? choiceField(context, f)
                      : TextFormField(
                          initialValue: values[f.key],
                          obscureText: f.secret && !f.multiline,
                          minLines: f.multiline ? 3 : 1,
                          maxLines: f.multiline ? 8 : 1,
                          enableSuggestions: !f.secret,
                          autocorrect: !f.secret,
                          keyboardType: f.numeric
                              ? const TextInputType.numberWithOptions(
                                  decimal: true,
                                  signed: true,
                                )
                              : f.multiline
                              ? TextInputType.multiline
                              : null,
                          decoration: InputDecoration(labelText: f.label),
                          validator: (value) {
                            final v = f.secret
                                ? (value ?? '')
                                : (value ?? '').trim();
                            return (f.optional && v.isEmpty) ||
                                    v.length >= f.minLength
                                ? null
                                : '请填写${f.label}（至少 ${f.minLength} 个字符）';
                          },
                          onChanged: (v) =>
                              values[f.key] = f.secret ? v : v.trim(),
                        ),
              ],
            ),
          ),
        ),
      ),
    );
    final actions = [
      DialogButtons(
        children: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, values);
            },
            child: Text(widget.submit),
          ),
        ],
      ),
    ];
    return StudioStyle.isClient(context)
        ? AlertDialog(title: title, content: content, actions: actions)
        : AlertDialog.adaptive(
            title: title,
            content: content,
            actions: actions,
          );
  }
}

void announce(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

const labels = <String, String>{
  'packageVersionId': '套餐版本',
  'topupRuleVersionId': '充值规则版本',
  'id': '编号',
  'name': '名称',
  'reason': '原因',
  'status': '状态',
  'createdAt': '创建时间',
  'readAt': '查看时间',
  'updatedAt': '更新时间',
  'amountFen': '金额（元）',
  'originalAmountFen': '原价（元）',
  'paidAmountFen': '实付（元）',
  'balanceFen': '佣金余额（元）',
  'availablePayoutFen': '可结算佣金（元）',
  'reservedPayoutFen': '待打款（元）',
  'paidOrderCount': '已支付订单数（含已退款）',
  'netCommissionFen': '累计净佣金（元）',
  'deltaFen': '变动（元）',
  'paidOutFen': '已打款（元）',
  'grossEarnedFen': '累计返佣（元）',
  'reversedFen': '退款冲回（元）',
  'deltaAvailable': '可用积分变动',
  'deltaReserved': '预占积分变动',
  'availableUnits': '可用积分',
  'reservedUnits': '预占积分',
  'creditUnits': '积分',
  'unitPrice': '单价（积分）',
  'settledUnits': '已结算积分',
  'releasedUnits': '已释放积分',
  'heldUnits': '仍预占积分',
  'deliveryPolicyVersion': '交付计费规则',
  'canRelease': '允许释放',
  'canSettle': '允许结算',
  'reasonCode': '处理依据',
  'settlementBasis': '结算依据',
  'holdDeadline': '预占核对期限',
  'quotedUnits': '报价积分',
  'creditUnitsPerYuan': '每元积分',
  'kind': '类型',
  'toolId': '工具',
  'operation': '操作',
  'email': '邮箱',
  'deviceLabel': '设备',
  'expiresAt': '有效期',
  'current': '当前登录',
  'emailVerified': '邮箱已验证',
  'users': '用户数',
  'jobs': '任务数',
  'providers': '服务商数',
  'prices': '价格版本数',
  'permissions': '权限',
  'userId': '用户编号',
  'orderId': '订单编号',
  'orderKind': '订单类型',
  'code': '代理 ID',
  'rateBps': '自定义比例',
  'effectiveRateBps': '有效比例',
  'defaultRateBps': '默认比例',
  'customerCount': '客户数',
  'pendingOrderCount': '待核对订单数',
  'reference': '打款流水号',
  'payoutReference': '打款流水号',
  'note': '备注',
  'customerEmail': '客户邮箱',
  'phone': '手机号',
  'customerPhone': '客户手机号',
  'actorId': '操作人',
  'action': '动作',
  'description': '说明',
  'channel': '渠道',
  'version': '版本',
  'rules': '价格明细',
  'enabled': '启用',
  'items': '明细',
  'model': '模型',
  'baseUrl': '服务地址',
  'role': '用途',
  'revision': '修订版本',
  'jobId': '任务编号',
  'itemId': '交付项',
  'refundId': '退款编号',
  'label': '项目',
  'payment': '支付信息',
  'resolutionEligibility': '核对条件',
  'evidenceSource': '证据来源',
  'safeError': '处理说明',
  'minAmountFen': '最低充值（元）',
  'maxAmountFen': '最高充值（元）',
  'stepFen': '充值步长（元）',
  'default_rate_bps': '默认比例',
};
const statuses = <String, String>{
  'invited': '待激活',
  'active': '正常',
  'disabled': '已停用',
  'draft': '草稿',
  'validated': '验证通过',
  'published': '已发布',
  'archived': '已下架',
  'pending': '待处理',
  'paid': '已付款',
  'expired': '已过期',
  'running': '执行中',
  'queued': '排队中',
  'succeeded': '完成',
  'failed': '失败',
  'partial': '部分完成',
  'cancelled': '已取消',
  'settled': '已结算',
  'released': '已释放',
  'uncertain': '待核对',
  'processing': '处理中',
  'delivery_uncertain': '执行结果待核对',
  'delivery_review': '交付待核对',
  'server-library-v1': '结果保存到账户后结算',
  'delivery-evidence-v2': '按下载交付证据结算',
  'legacy-receipt-v1': '按历史交付回执核对',
  'transport-v2': '服务端传输记录',
  'legacy-unknown': '历史交付证据不完整',
  'legacy-complete': '历史传输已完成',
  'eligible_delivery_review': '可凭交付记录人工核对',
  'eligible_uncertain_no_delivery': '未发现交付记录，可确认释放',
  'worker_active': '执行任务尚未退出',
  'operation_recoverable': '服务商任务仍可恢复',
  'output_evidence_present': '已有结果记录，需核对',
  'delivery_evidence_present': '交付证据需进一步核对',
  'terminal_or_ineligible': '已处理或尚未进入核对状态',
  'reconciliation_required': '需核对',
  'refunded': '已退款',
  'refund_pending': '退款中',
  'dispatching': '正在提交',
  'reserved': '已预留',
  'closed': '已关闭',
  'resolved': '已处理',
  'payment': '充值',
  'reserve': '预占',
  'release': '释放',
  'settle': '结算',
  'admin_adjustment': '积分调整',
  'credit_conversion': '积分换算',
  'earn': '返佣',
  'payout': '打款',
  'refund': '退款',
  'wechat': '微信支付',
  'alipay': '支付宝',
};
String displayValue(String key, dynamic value) {
  if (value == null) return '—';
  if (value is bool) return value ? '是' : '否';
  if (value is Map || value is List)
    return const JsonEncoder.withIndent('  ').convert(value);
  if (key.endsWith('Fen') ||
      key.endsWith('Units') ||
      {
        'deltaAvailable',
        'deltaReserved',
        'unitPrice',
        'creditUnitsPerYuan',
      }.contains(key))
    return hundredths(value);
  if (key == 'orderKind')
    return {'topup': '自定义充值', 'package': '积分套餐'}[value] ?? value.toString();
  if (key.endsWith('Bps')) return '${hundredths(value)}%';
  if (key.endsWith('At') || key == 'holdDeadline') {
    final t = DateTime.tryParse(value.toString());
    if (t != null) return t.toLocal().toString().split('.').first;
  }
  return statuses[value.toString()] ?? value.toString();
}

class RecordDetails extends StatelessWidget {
  const RecordDetails(this.record, {super.key});
  final Json record;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final e in record.entries)
        if (e.value != null && e.key != 'checkoutUrl')
          if (e.value is Map)
            StudioListRow(
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                childrenPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                title: Text(labels[e.key] ?? e.key),
                children: [RecordDetails(Json.from(e.value))],
              ),
            )
          else if (e.value is List && (e.value as List).any((i) => i is Map))
            StudioListRow(
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                childrenPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                title: Text(
                  '${labels[e.key] ?? e.key}（${(e.value as List).length}）',
                ),
                children: [
                  for (final item in e.value)
                    if (item is Map)
                      StudioListRow(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: RecordDetails(Json.from(item)),
                        ),
                      ),
                ],
              ),
            )
          else if (StudioStyle.isClient(context))
            _RecordValue(
              label: labels[e.key] ?? e.key,
              value: e.value is List
                  ? (e.value as List).join('、')
                  : displayValue(e.key, e.value),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: SelectableText.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${labels[e.key] ?? e.key}　',
                      style: const TextStyle(color: StudioStyle.muted),
                    ),
                    TextSpan(
                      text: e.value is List
                          ? (e.value as List).join('、')
                          : displayValue(e.key, e.value),
                      style: const TextStyle(
                        color: StudioStyle.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
    ],
  );
}

class _RecordValue extends StatelessWidget {
  const _RecordValue({required this.label, required this.value});

  final String label, value;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final name = Text(
      label,
      style: type.bodyMedium!.copyWith(color: StudioStyle.muted),
    );
    final content = SelectableText(value, style: type.bodyMedium);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(14) * 18) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, content],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: constraints.maxWidth * .32, child: name),
              const SizedBox(width: 12),
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }
}

Future<void> recordDialog(BuildContext context, String title, Json record) =>
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 510,
          child: SingleChildScrollView(child: RecordDetails(record)),
        ),
        actions: [
          if (StudioStyle.isClient(c))
            DialogButtons(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('关闭'),
                ),
              ],
            )
          else
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('关闭'),
            ),
        ],
      ),
    );

class ApiRecords extends StatefulWidget {
  const ApiRecords({
    super.key,
    required this.api,
    required this.path,
    required this.title,
    this.onTap,
    this.rowSummary,
    this.searchable = false,
  });
  final StudioApi api;
  final String path, title;
  final void Function(Json)? onTap;
  final (String, String) Function(Json)? rowSummary;
  final bool searchable;
  @override
  State<ApiRecords> createState() => _ApiRecordsState();
}

class _ApiRecordsState extends State<ApiRecords> {
  List<Json> rows = [];
  final pages = RecordCursor();
  int retryPage = 0, localPage = 0;
  String error = '', search = '';
  bool loading = true;
  int epoch = 0;
  @override
  void initState() {
    super.initState();
    fetch();
  }

  @override
  void didUpdateWidget(ApiRecords old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path || old.api != widget.api) {
      search = '';
      fetch(reset: true);
    }
  }

  Future<void> fetch({int page = 0, bool reset = false}) async {
    final turn = ++epoch;
    final previous = pages.page;
    if (reset) pages.reset();
    setState(() {
      loading = true;
      error = '';
      retryPage = page;
      if (reset) {
        rows = [];
        localPage = 0;
      }
    });
    try {
      final uri = Uri.parse(widget.path);
      var index = page;
      while (true) {
        final after = pages.start(index);
        final data = await widget.api.get(
          uri
              .replace(
                queryParameters: {
                  ...uri.queryParameters,
                  'limit': '$recordPageSize',
                  if (search.isNotEmpty) 'search': search,
                  if (after != null) 'cursor': after,
                },
              )
              .toString(),
        );
        if (!mounted || turn != epoch) return;
        final items = data is Map ? data['items'] : data;
        final batch = List<Json>.from(items);
        if (batch.isEmpty && index > 0) {
          index--;
          continue;
        }
        setState(() {
          rows = batch;
          localPage = 0;
          pages.accept(
            index,
            data is Map ? data['nextCursor'] as String? : null,
          );
          retryPage = index;
        });
        if (index != previous) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && turn == epoch)
              Scrollable.ensureVisible(context, alignment: .05);
          });
        }
        break;
      }
    } catch (e) {
      if (mounted && turn == epoch) setState(() => error = e.toString());
    } finally {
      if (mounted && turn == epoch) setState(() => loading = false);
    }
  }

  void switchLocalPage(int index) {
    setState(() => localPage = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context, alignment: .05);
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (widget.searchable)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            key: ValueKey(widget.path),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: '搜索',
              hintText: '输入后回车',
            ),
            onSubmitted: (v) {
              search = v.trim();
              fetch(reset: true);
            },
          ),
        ),
      if (error.isNotEmpty)
        ListTile(
          title: Text(error),
          trailing: TextButton(
            onPressed: loading ? null : () => fetch(page: retryPage),
            child: const Text('重试'),
          ),
        ),
      if (!loading && rows.isEmpty && error.isEmpty)
        const ManagementEmpty(
          '暂无记录',
          icon: Icons.inbox_outlined,
          embedded: true,
        ),
      for (final row
          in rows.skip(localPage * recordPageSize).take(recordPageSize))
        Builder(
          builder: (c) {
            final keys = [
              'name',
              'phone',
              'email',
              'deviceLabel',
              'code',
              'label',
              'toolId',
              'action',
              'kind',
              'channel',
              'model',
              'orderId',
              'jobId',
              'id',
            ];
            final title = keys
                .map((k) => row[k])
                .firstWhere(
                  (v) => v != null && v.toString().isNotEmpty,
                  orElse: () => widget.title,
                )
                .toString();
            final keys2 = [
              'status',
              'creditUnits',
              'amountFen',
              'deltaAvailable',
              'deltaReserved',
              'deltaFen',
              'paidOrderCount',
              'netCommissionFen',
              'balanceFen',
              'createdAt',
              'reason',
            ];
            final summary = widget.rowSummary?.call(row);
            return StudioListRow(
              child: ListTile(
                title: Text(summary?.$1 ?? statuses[title] ?? title),
                subtitle: Text(
                  summary?.$2 ??
                      keys2
                          .where((k) => row[k] != null)
                          .map((k) => '${labels[k]} ${displayValue(k, row[k])}')
                          .join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => widget.onTap != null
                    ? widget.onTap!(row)
                    : recordDialog(context, widget.title, row),
              ),
            );
          },
        ),
      if (loading)
        const Center(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: CircularProgressIndicator.adaptive(),
          ),
        ),
      // Older servers can return an entire device list without a cursor.
      if (rows.length > recordPageSize && !pages.hasNext && pages.page == 0)
        RecordPager(
          page: localPage,
          hasNext: (localPage + 1) * recordPageSize < rows.length,
          busy: loading,
          onPrevious: () => switchLocalPage(localPage - 1),
          onNext: () => switchLocalPage(localPage + 1),
        )
      else
        pages.controls(loading, (index) => fetch(page: index)),
    ],
  );
}

String _requestKey() {
  final r = Random.secure();
  return List.generate(
    20,
    (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

// Only financial request metadata belongs in this journal. Persist before sending
// so an interrupted response can be retried with the identical server-side key.
class FinancialJournal {
  FinancialJournal(String actor, String server, {this.admin = false})
    : prefix = 'zhixu.intent.${Uri.encodeComponent(server)}.$actor.',
      scope =
          'zhixu.admin.financial-intents.v1:${Uri.encodeComponent(server)}:${Uri.encodeComponent(actor)}';
  final bool admin;
  final String prefix, scope;
  final prefs = SharedPreferencesAsync();
  static final _settlementPath = RegExp(
    r'^/admin/affiliates/[a-f0-9-]+/settlements(?:/[a-f0-9-]+/resolve)?$',
  );
  static String signature(String path, Json body) {
    final keys = body.keys.toList()..sort();
    return jsonEncode([
      path,
      {for (final k in keys) k: body[k]},
    ]);
  }

  bool _valid(Json i) {
    final path = i['path'], body = i['body'], key = i['key'];
    if (path is! String ||
        body is! Map<String, dynamic> ||
        key is! String ||
        key.length < 8 ||
        key.length > 128)
      return false;
    if (admin) {
      return (_settlementPath.hasMatch(path) ||
              RegExp(
                r'^/admin/(affiliates|affiliates/applications/[a-f0-9-]+/review|affiliates/[a-f0-9-]+/payouts|wallets/[a-f0-9-]+/adjustments|orders/[a-f0-9-]+/(check-payment|refunds)|refunds/[a-f0-9-]+/reconcile|payment-reconciliations/[a-f0-9-]+/resolve|jobs/[a-f0-9-]+/items/[a-f0-9-]+/resolve-delivery)$',
              ).hasMatch(path)) &&
          body['reason'] is String &&
          body.keys.every(
            {
              'phone',
              'email',
              'userId',
              'decision',
              'rateBps',
              'reason',
              'amountFen',
              'reference',
              'units',
              'resolution',
            }.contains,
          );
    }
    return {'/orders', '/orders/topups'}.contains(path) &&
        body.keys.every(
          {
            'channel',
            'packageVersionId',
            'ruleVersionId',
            'amountFen',
          }.contains,
        );
  }

  Future<List<Json>> pending() async {
    final rows = <Json>[if (admin) ...legacyAdminIntents(scope)];
    for (final key in (await prefs.getKeys()).where(
      (k) => k.startsWith(prefix),
    )) {
      final raw = await prefs.getString(key);
      if (raw != null) rows.add(jsonDecode(raw) as Json);
    }
    final known = <String, Json>{};
    for (final i in rows) {
      if (!_valid(i)) throw StateError('未确认交易记录无效，请先核对流水');
      final sig = signature(i['path'], i['body']);
      if (known.containsKey(sig) && known[sig]!['key'] != i['key'])
        throw StateError('原请求编号存在冲突，请先核对流水');
      known[sig] = i;
    }
    return known.values.toList();
  }

  Future<dynamic> submit(
    StudioApi api,
    String path,
    Json body, {
    Json? replay,
  }) => withAccountLock(admin ? scope : prefix, () async {
    final sig = signature(path, body);
    final existing = (await pending())
        .where((i) => signature(i['path'], i['body']) == sig)
        .firstOrNull;
    if (replay != null && existing?['key'] != replay['key'])
      throw StateError('原请求已被处理，请刷新记录');
    final intent =
        existing ?? {'key': _requestKey(), 'path': path, 'body': body};
    if (!_valid(intent)) throw StateError('此请求无法作为财务操作重试');
    await prefs.setString('$prefix${intent['key']}', jsonEncode(intent));
    dynamic response;
    try {
      response = await api.post(path, body, {
        'Idempotency-Key': intent['key'] as String,
      });
    } on ApiFailure catch (e) {
      // These errors leave the order or settlement transaction uncommitted.
      final rejected =
          (admin &&
              _settlementPath.hasMatch(path) &&
              {
                'INVALID_REQUEST',
                'AFFILIATE_NOT_FOUND',
                'AFFILIATE_BALANCE_INSUFFICIENT',
                'AFFILIATE_REFERENCE_CONFLICT',
                'AFFILIATE_SETTLEMENT_PENDING',
                'AFFILIATE_SETTLEMENT_NOT_FOUND',
                'AFFILIATE_SETTLEMENT_AMOUNT_MISMATCH',
                'AFFILIATE_SETTLEMENT_RESOLVED',
              }.contains(e.code)) ||
          (!admin &&
              ((e.status == 400 &&
                      {
                        'INVALID_REQUEST',
                        'TOPUP_AMOUNT_INVALID',
                      }.contains(e.code)) ||
                  (e.status == 409 &&
                      {
                        'PACKAGE_UNAVAILABLE',
                        'TOPUP_RULE_CHANGED',
                      }.contains(e.code))));
      if (rejected) await prefs.remove('$prefix${intent['key']}');
      rethrow;
    }
    if (admin) forgetLegacyIntent(scope, intent['key']);
    await prefs.remove('$prefix${intent['key']}');
    return response;
  });
}
