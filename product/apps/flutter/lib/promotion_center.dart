import 'studio_select.dart';
import 'dialog_buttons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'account_controls.dart';
import 'affiliate_settlement.dart';
import 'module_buttons.dart';
import 'promotion_links.dart';
import 'studio_api.dart';
import 'studio_theme.dart';

String _yuan(Object? fen) {
  final amount = hundredths(fen);
  if (amount == '—') return amount;
  return amount.startsWith('-') ? '-¥${amount.substring(1)}' : '¥$amount';
}

String? _customerNumber(Object? value) {
  final number = value?.toString() ?? '';
  return RegExp(r'^\d{6,10}$').hasMatch(number) ? number : null;
}

String? _maskedPhone(Object? value) {
  final phone = value?.toString().trim() ?? '';
  if (phone.isEmpty) return null;
  return phone.length == 11
      ? '${phone.substring(0, 3)}****${phone.substring(7)}'
      : '已隐藏';
}

String? _maskedEmail(Object? value) {
  final email = value?.toString().trim() ?? '';
  if (email.isEmpty) return null;
  final at = email.lastIndexOf('@');
  return at > 0 ? '${email[0]}***${email.substring(at)}' : '已隐藏';
}

const _entryTypes = {'earn': '返佣', 'refund': '退款冲回', 'payout': '打款'};

Json _affiliateDetails(String kind, Json row) {
  final customer = kind == 'customers';
  final number = _customerNumber(
    row[customer ? 'userNumber' : 'customerNumber'],
  );
  final phone = _maskedPhone(row[customer ? 'phone' : 'customerPhone']);
  final email = _maskedEmail(row[customer ? 'email' : 'customerEmail']);
  final contact = {
    if (number != null) '客户 ID': number,
    if (phone != null) '客户手机号': phone,
    if (email != null) '客户邮箱': email,
  };
  final time = displayValue('createdAt', row['createdAt']);
  if (customer) {
    return {
      ...contact,
      '注册平台': promotionChannels[row['promotionSource']] ?? '来源未标记',
      '绑定时间': time,
      '已支付订单数（含已退款）': row['paidOrderCount'] ?? '—',
      '已核实净充值': _yuan(row['netPaidFen']),
      '累计净佣金': _yuan(row['netCommissionFen']),
    };
  }
  final order = {
    if ((kind == 'pending-orders' ? row['id'] : row['orderId']) case final id?)
      '订单号': id,
    if (row['orderKind'] != null)
      '订单类型': displayValue('orderKind', row['orderKind']),
    if (row['rateBps'] != null)
      '下单时返佣比例': displayValue('rateBps', row['rateBps']),
  };
  if (kind == 'pending-orders') {
    return {
      if (number != null) '客户 ID': number,
      '订单面额': _yuan(row['amountFen']),
      ...order,
      '下单时间': time,
    };
  }
  return {
    '流水类型': _entryTypes[row['kind']] ?? '佣金变动',
    '佣金变动': _yuan(row['deltaFen']),
    if (row['orderId'] != null) ...{
      ...contact,
      ...order,
      '订单实付': row['paidAmountFen'] == null
          ? '待核实'
          : _yuan(row['paidAmountFen']),
    },
    if (row['kind'] == 'payout' && row['reference'] != null)
      '打款流水号': row['reference'],
    '记账时间': time,
  };
}

(String, String) _affiliateSummary(String kind, Json row) {
  final data = _affiliateDetails(kind, row);
  if (kind == 'customers') {
    final number = data['客户 ID'];
    final contact = data['客户手机号'] ?? data['客户邮箱'];
    return (
      number != null ? '客户 $number' : contact?.toString() ?? '直属客户',
      [
        if (number != null && contact != null) contact,
        '净充值 ${data['已核实净充值']}',
        '净佣金 ${data['累计净佣金']}',
      ].join(' · '),
    );
  }
  if (kind == 'pending-orders') {
    return (
      '${data['订单类型'] ?? '订单'} · 待核对',
      '订单面额 ${data['订单面额']} · ${data['下单时间']}',
    );
  }
  return (
    '${data['流水类型']}　${data['佣金变动']}',
    [
      if (data['客户 ID'] != null) '客户 ${data['客户 ID']}',
      if (data['订单类型'] != null) data['订单类型'],
      data['记账时间'],
    ].join(' · '),
  );
}

class PromotionCenter extends StatefulWidget {
  const PromotionCenter({super.key, required this.api});
  final StudioApi api;
  @override
  State<PromotionCenter> createState() => _PromotionCenterState();
}

class _PromotionCenterState extends State<PromotionCenter> {
  late Future<dynamic> profile;
  String channel = 'direct';
  int revision = 0;
  @override
  void initState() {
    super.initState();
    profile = widget.api.get('/affiliate/me');
  }

  void refresh() => setState(() {
    profile = widget.api.get('/affiliate/me');
    revision++;
  });

  Future<void> copy(String value, String label) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (mounted) announce(context, '$label已复制');
    } catch (_) {
      if (mounted) announce(context, '请长按或选中文字复制');
    }
  }

  Future<void> apply() async {
    final submitted = await showDialog<bool>(
      context: context,
      builder: (_) => _ApplicationDialog(api: widget.api),
    );
    if (submitted == true && mounted) refresh();
  }

  Widget application(Json? current) {
    final status = current?['status'];
    final pending = status == 'pending', approved = status == 'approved';
    return StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(switch (status) {
            'pending' => '申请审核中',
            'rejected' => '申请未通过',
            'approved' => '申请已通过',
            _ => '申请成为推广代理',
          }, style: StudioStyle.sectionTitle(context)),
          const SizedBox(height: 8),
          Text(
            switch (status) {
              'pending' => '管理员审核后，你可以在这里查看结果。',
              'rejected' =>
                (current?['reviewNote']?.toString().trim().isNotEmpty ?? false)
                    ? '审核说明 · ${current!['reviewNote']}'
                    : '可以补充推广计划后再次申请。',
              'approved' => '刷新查看你的代理 ID 和专属推广链接。',
              _ => '审核通过后，你会获得自己的代理 ID。新用户用这个 ID 注册后成为你的直属下线，他们的订单按你的佣金比例返佣。',
            },
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: StudioStyle.muted),
          ),
          if (current?['createdAt'] != null) ...[
            const SizedBox(height: 8),
            Text(
              '申请时间 · ${displayValue('createdAt', current!['createdAt'])}',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: StudioStyle.muted),
            ),
          ],
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: pending || approved ? refresh : apply,
              icon: Icon(
                pending || approved ? Icons.refresh : Icons.edit_outlined,
                size: 17,
              ),
              label: Text(
                pending || approved
                    ? '刷新结果'
                    : status == 'rejected'
                    ? '重新申请'
                    : '申请成为代理',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget agentPanel(Json agent, String? siteUrl) {
    final code = agent['code']?.toString() ?? '';
    final base = (siteUrl ?? '').trim().isNotEmpty
        ? siteUrl
        : kIsWeb
        ? Uri.base.toString()
        : null;
    final link = code.isEmpty
        ? null
        : promotionLink(base, code: code, source: channel);
    return StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('我的推广链接', style: StudioStyle.sectionTitle(context)),
          const SizedBox(height: 8),
          const Text(
            '新用户可通过链接注册，也可手动填写你的代理 ID。佣金只按直属下线的订单计算。下线成为代理后，他们邀请的用户归他们。',
          ),
          const SizedBox(height: 12),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              SelectableText(
                '代理 ID　$code',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              TextButton(
                onPressed: code.isEmpty ? null : () => copy(code, '代理 ID'),
                child: const Text('复制 ID'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          StudioSelect<String>.field(
            initialValue: channel,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '投放平台'),
            items: [
              for (final e in promotionChannels.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => channel = v);
            },
          ),
          const SizedBox(height: 12),
          if (link != null) ...[
            SelectableText(link.toString()),
            if (isPromotionPreviewHost(link.host))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '本机预览链接。正式推广前，请管理员设置公开访问地址。',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: StudioStyle.muted),
                ),
              ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: () => copy(link.toString(), '推广链接'),
                icon: const Icon(Icons.link, size: 18),
                label: const Text('复制推广链接'),
              ),
            ),
          ] else
            const Text('请管理员设置客户端推广地址。也可以先分享代理 ID，客户注册时可以填写。'),
        ],
      ),
    );
  }

  Widget metrics(List<(String, String)> values) {
    return LayoutBuilder(
      builder: (c, b) {
        final scale = MediaQuery.textScalerOf(c).scale(1);
        final cols = (b.maxWidth / (120 * scale)).floor().clamp(1, 4);
        return Wrap(
          spacing: 8,
          runSpacing: 0,
          children: [
            for (final (label, value) in values)
              SizedBox(
                width: (b.maxWidth - (cols - 1) * 8) / cols,
                child: StudioListRow(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: StudioStyle.muted),
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          value,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget records(String kind, String title) => StudioListRow(
    child: ExpansionTile(
      title: Text(title, style: StudioStyle.sectionTitle(context)),
      shape: const Border(),
      collapsedShape: const Border(),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      children: [
        ApiRecords(
          key: ValueKey('$kind-$revision'),
          api: widget.api,
          path: '/affiliate/me/$kind',
          title: title,
          rowSummary: kind == 'settlements'
              ? settlementSummary
              : (row) => _affiliateSummary(kind, row),
          onTap: (row) => recordDialog(
            context,
            title,
            kind == 'settlements'
                ? settlementDetails(row)
                : _affiliateDetails(kind, row),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: StudioStyle.pageInsets(context),
    children: [
      StudioPageHeading(
        '推广中心',
        trailing: IconButton(
          tooltip: '刷新',
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
        ),
      ),
      const SizedBox(height: 16),
      FutureBuilder<dynamic>(
        future: profile,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done)
            return const Center(child: CircularProgressIndicator.adaptive());
          if (s.hasError)
            return StudioPanel(
              child: Column(
                spacing: StudioStyle.itemGap,
                children: [
                  Text('推广资料读取失败 · ${s.error}'),
                  TextButton(onPressed: refresh, child: const Text('重试')),
                ],
              ),
            );
          final record = s.data;
          final agent = record['agent'] as Json?;
          if (agent == null) return application(record['application'] as Json?);
          final balance = BigInt.tryParse(
            agent['balanceFen']?.toString() ?? '',
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('佣金结算', style: StudioStyle.sectionTitle(context)),
              metrics([
                (
                  balance?.isNegative == true ? '待抵扣佣金' : '可结算佣金',
                  _yuan(
                    balance?.isNegative == true
                        ? balance?.abs()
                        : agent['availablePayoutFen'] ?? balance,
                  ),
                ),
                if (agent['reservedPayoutFen'] != null)
                  ('待打款', _yuan(agent['reservedPayoutFen'])),
                ('累计产生佣金', _yuan(agent['grossEarnedFen'])),
                ('退款冲回', _yuan(agent['reversedFen'])),
                ('已登记打款', _yuan(agent['paidOutFen'])),
              ]),
              const SizedBox(height: 12),
              Text('直属客户', style: StudioStyle.sectionTitle(context)),
              metrics([
                ('当前直属下线', agent['customerCount']?.toString() ?? '—'),
                ('有效充值人数', agent['payingCustomerCount']?.toString() ?? '—'),
                ('已核实净充值', _yuan(agent['netPaidFen'])),
                ('实付待核对订单', agent['pendingOrderCount']?.toString() ?? '—'),
              ]),
              Text(
                '有效充值人数和净充值按当前直属下线归属本代理、实付已核实的订单统计。全额退款完成后扣除，退款处理中仍计入。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (agent['effectiveRateBps'] != null)
                Text(
                  '当前返佣比例　${displayValue('effectiveRateBps', agent['effectiveRateBps'])}',
                ),
              const SizedBox(height: 12),
              for (final (kind, title) in [
                ('customers', '直属下线'),
                ('entries', '佣金与打款'),
                if (agent['reservedPayoutFen'] != null) ('settlements', '结算单'),
                ('pending-orders', '实付待核对'),
              ])
                records(kind, title),
              const SizedBox(height: 12),
              agentPanel(agent, record['publicSiteUrl'] as String?),
            ],
          );
        },
      ),
    ],
  );
}

class _ApplicationDialog extends StatefulWidget {
  const _ApplicationDialog({required this.api});
  final StudioApi api;
  @override
  State<_ApplicationDialog> createState() => _ApplicationDialogState();
}

class _ApplicationDialogState extends State<_ApplicationDialog> {
  final note = TextEditingController(), form = GlobalKey<FormState>();
  bool submitting = false;
  String error = '';
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (submitting || !form.currentState!.validate()) return;
    setState(() {
      submitting = true;
      error = '';
    });
    try {
      await widget.api.post('/affiliate/applications', {
        'note': note.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          submitting = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('申请成为代理'),
    content: SizedBox(
      width: 410,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: StudioStyle.itemGap,
            children: [
              TextFormField(
                controller: note,
                minLines: 3,
                maxLines: 6,
                maxLength: 500,
                enabled: !submitting,
                decoration: const InputDecoration(
                  labelText: '推广计划',
                  hintText: '计划在哪些平台推广，面向哪些客户？',
                ),
                validator: (v) =>
                    (v ?? '').trim().length < 3 ? '请填写至少 3 个字的推广计划' : null,
              ),
              if (error.isNotEmpty)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      DialogButtons(
        children: [
          TextButton(
            onPressed: submitting ? null : () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: submitting ? null : submit,
            child: Text(submitting ? '提交中…' : '提交申请'),
          ),
        ],
      ),
    ],
  );
}

class PromotionWelcome extends StatelessWidget {
  const PromotionWelcome({
    super.key,
    required this.onRegister,
    required this.onLogin,
  });
  final VoidCallback onRegister, onLogin;
  @override
  Widget build(BuildContext context) => ListView(
    padding: StudioStyle.pageInsets(context),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: StudioPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(Icons.campaign_outlined, size: 34),
                ),
                const SizedBox(height: 16),
                const StudioPageHeading('申请成为织序代理'),
                const SizedBox(height: 12),
                const Text('注册或登录账户，提交推广计划。审核通过后即可领取代理 ID 和各平台专属链接，查看客户与佣金。'),
                const SizedBox(height: 20),
                ModuleButtons(
                  maxColumns: 2,
                  children: [
                    FilledButton(
                      onPressed: onRegister,
                      child: const Text('注册并申请'),
                    ),
                    OutlinedButton(
                      onPressed: onLogin,
                      child: const Text('已有账号登录'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}
