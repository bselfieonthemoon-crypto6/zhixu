import 'customer_support.dart' show contactAbout;
import 'phone_verification.dart';
import 'studio_theme.dart';
import 'management_widgets.dart';
import 'record_pager.dart';
import 'pricing_dialog.dart';
import 'dialog_buttons.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/rendering.dart';
import 'dart:ui' as ui;
import 'account_controls.dart';
import 'promotion_links.dart';
import 'module_buttons.dart';
import 'studio_api.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({
    super.key,
    required this.api,
    required this.onLogin,
    this.invite,
    this.onRegistered,
    this.register,
  });
  final PromotionInvite? invite;
  final bool? register;
  final VoidCallback? onRegistered;
  final StudioApi api;
  final VoidCallback onLogin;
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final phone = TextEditingController(),
      recoveryEmail = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController(),
      agent = TextEditingController(),
      code = TextEditingController(),
      confirm = TextEditingController();
  String mode = 'login', message = '';
  String? source;
  @override
  void initState() {
    super.initState();
    mode = (widget.register ?? (widget.invite != null)) ? 'register' : 'login';
    if (widget.invite != null) {
      agent.text = widget.invite!.code ?? '';
      source = widget.invite!.source;
    }
  }

  bool busy = false, emailAvailable = false, emailRecovery = false;
  int recoveryRevision = 0;
  @override
  void dispose() {
    for (final c in [
      phone,
      recoveryEmail,
      password,
      name,
      agent,
      code,
      confirm,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void switchMode(String v) {
    setState(() {
      if (mode == 'reset' && emailRecovery && v == 'login') {
        phone.text = recoveryEmail.text.trim();
      }
      recoveryRevision++;
      emailRecovery = false;
      emailAvailable = false;
      mode = v;
      password.clear();
      code.clear();
      confirm.clear();
      message = '';
    });
  }

  Future<void> openRecovery() async {
    final previous = phone.text.trim();
    final hadEmail = previous.contains('@');
    if (hadEmail) {
      recoveryEmail.text = previous;
      phone.clear();
    }
    switchMode('reset');
    final revision = recoveryRevision;
    try {
      final options = await widget.api.get('/auth/email-options');
      if (!mounted || revision != recoveryRevision || mode != 'reset') return;
      setState(() {
        emailAvailable = options['enabled'] == true;
        emailRecovery = emailAvailable && hadEmail && phone.text.isEmpty;
        if (hadEmail && !emailAvailable) message = '邮件找回尚未启用，请使用绑定的手机号或联系平台客服';
      });
    } catch (_) {
      if (mounted && revision == recoveryRevision && hadEmail) {
        setState(() => message = '暂时无法读取邮件找回设置，请使用绑定的手机号或联系平台客服');
      }
    }
  }

  Future<void> submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      final number = phone.text.trim().replaceFirst(RegExp(r'^\+86'), '');
      final legacyEmail = mode == 'login' && phone.text.trim().contains('@');
      if (emailRecovery && !validRecoveryEmail(recoveryEmail.text)) {
        throw const FormatException('请填写原登录邮箱');
      }
      if (!emailRecovery &&
          !legacyEmail &&
          !RegExp(r'^1[3-9]\d{9}$').hasMatch(number)) {
        throw const FormatException('请填写有效的 11 位手机号');
      }
      if (mode != 'login' &&
          (password.text.length < (emailRecovery ? 12 : 10) ||
              password.text.length > (emailRecovery ? 128 : 200) ||
              password.text != confirm.text)) {
        throw FormatException(
          emailRecovery ? '密码需 12 至 128 位，两次输入需一致' : '密码需 10 至 200 位，两次输入需一致',
        );
      }
      if (mode != 'login') {
        if (emailRecovery &&
            (code.text.trim().length < 32 || code.text.trim().length > 100)) {
          throw const FormatException('请粘贴邮件中的完整验证码');
        }
        if (!emailRecovery && !RegExp(r'^\d{6}$').hasMatch(code.text.trim())) {
          throw const FormatException('请填写 6 位验证码');
        }
        if (mode == 'reset') {
          await widget.api.post(
            emailRecovery
                ? '/auth/password-reset/confirm'
                : '/auth/password-reset/phone',
            {
              if (emailRecovery)
                'email': recoveryEmail.text.trim()
              else
                'phone': number,
              'code': code.text.trim(),
              'newPassword': password.text,
            },
          );
          if (mounted) {
            switchMode('login');
            setState(() => message = '密码已重置，请用新密码登录');
          }
          return;
        }
        await widget.api.post('/auth/register', {
          'code': code.text.trim(),
          'phone': number,
          'password': password.text,
          if (name.text.trim().isNotEmpty) 'name': name.text.trim(),
          if (agent.text.trim().isNotEmpty)
            'agentId': agent.text.trim().toUpperCase(),
          if (source != null) 'promotionSource': source,
        });
        if (!mounted) return;
        widget.onRegistered?.call();
        agent.clear();
        source = null;
        setState(() => mode = 'login');
      }
      final result = await widget.api.post('/auth/login', {
        if (legacyEmail) 'email': phone.text.trim() else 'phone': number,
        'password': password.text,
        'deviceLabel': kIsWeb ? '织序网页版' : '织序 ${defaultTargetPlatform.name}',
      });
      if (!mounted) return;
      await widget.api.setTokens(result['accessToken'], result['refreshToken']);
      if (mounted) widget.onLogin();
    } catch (e) {
      if (mounted) setState(() => message = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(
    String title,
    TextEditingController c, {
    bool secret = false,
    Iterable<String>? hints,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      controller: c,
      obscureText: secret,
      enabled: !busy,
      autofillHints: hints,
      enableSuggestions: !secret && c != agent,
      autocorrect: !secret && c != agent,
      keyboardType: c == recoveryEmail
          ? TextInputType.emailAddress
          : c == phone
          ? (mode == 'login' ? TextInputType.emailAddress : TextInputType.phone)
          : c == code
          ? TextInputType.number
          : null,
      decoration: InputDecoration(labelText: title),
      onSubmitted: (_) => submit(),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final title = mode == 'reset'
        ? '忘记密码'
        : mode == 'login'
        ? '登录织序'
        : '创建账户';
    return ManagementLoginFrame(
      title: title,
      canClose: !busy,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field(
              emailRecovery
                  ? '原登录邮箱'
                  : mode == 'login'
                  ? '手机号或原登录邮箱'
                  : '手机号',
              emailRecovery ? recoveryEmail : phone,
              hints: [
                emailRecovery
                    ? AutofillHints.email
                    : mode == 'login'
                    ? AutofillHints.username
                    : AutofillHints.telephoneNumber,
              ],
            ),
            if (mode == 'register') ...[
              field('姓名（选填）', name),
              field('邀请人的代理 ID（选填）', agent),
              if (source != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      '推广来源 · ${promotionChannels[source]}',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: StudioStyle.muted,
                      ),
                    ),
                  ),
                ),
            ],
            field(
              mode == 'reset' ? '新密码' : '密码',
              password,
              secret: true,
              hints: [
                mode == 'login'
                    ? AutofillHints.password
                    : AutofillHints.newPassword,
              ],
            ),
            if (mode != 'login') ...[
              field(
                mode == 'reset' ? '确认新密码' : '再次输入密码',
                confirm,
                secret: true,
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: VerificationCodeField(
                  key: ValueKey(emailRecovery ? 'email-reset' : mode),
                  api: widget.api,
                  recipient: emailRecovery ? recoveryEmail : phone,
                  code: code,
                  purpose: emailRecovery ? 'email-reset' : mode,
                  label: emailRecovery ? '邮件验证码' : '手机验证码',
                  enabled: !busy,
                ),
              ),
            ],
            if (message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(message),
              ),
            FilledButton(
              onPressed: busy ? null : () => submit(),
              child: Text(
                busy
                    ? '处理中…'
                    : mode == 'reset'
                    ? '重置密码'
                    : title,
              ),
            ),
            const SizedBox(height: StudioStyle.itemGap),
            ModuleButtons(
              children: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () =>
                            switchMode(mode == 'login' ? 'register' : 'login'),
                  child: Text(mode == 'login' ? '注册账户' : '返回登录'),
                ),
                if (mode == 'reset' && emailAvailable)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            emailRecovery = !emailRecovery;
                            code.clear();
                            message = '';
                          }),
                    child: Text(emailRecovery ? '使用手机号找回' : '使用邮箱找回'),
                  ),
                if (mode == 'login')
                  TextButton(
                    onPressed: busy ? null : openRecovery,
                    child: const Text('忘记密码'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class AccountPage extends StatefulWidget {
  const AccountPage({
    super.key,
    required this.api,
    required this.onLogout,
    this.billingOnly = false,
    this.onPromotion,
  });
  final bool billingOnly;
  final VoidCallback? onPromotion;
  final StudioApi api;
  final VoidCallback onLogout;
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  Json? me, catalog, wallet;
  List<Json> pending = [];
  int pendingPage = 0;
  String error = '';
  bool busy = false;
  int version = 0, epoch = 0;
  StudioApi get api => widget.api;
  @override
  void initState() {
    super.initState();
    load();
  }

  FinancialJournal get journal =>
      FinancialJournal(me!['id'], api.base.toString());
  Future<void> load() async {
    final serial = ++epoch;
    try {
      final data = await Future.wait([
        api.get('/me'),
        widget.billingOnly
            ? api.get('/catalog')
            : Future.value(<String, dynamic>{}),
        widget.billingOnly
            ? api.get('/wallet')
            : Future.value(<String, dynamic>{}),
      ]);
      if (!mounted || serial != epoch) return;
      final j = FinancialJournal(data[0]['id'], api.base.toString());
      List<Json> backlog = [];
      String journalError = '';
      try {
        if (widget.billingOnly) backlog = await j.pending();
      } catch (e) {
        journalError = '待确认订单记录暂不可用：$e';
      }
      if (mounted && serial == epoch)
        setState(() {
          me = data[0];
          catalog = data[1];
          wallet = data[2];
          pending = backlog;
          pendingPage = pendingPage.clamp(
            0,
            backlog.isEmpty ? 0 : (backlog.length - 1) ~/ recordPageSize,
          );
          version++;
          error = journalError;
        });
    } catch (e) {
      if (mounted && serial == epoch) setState(() => error = e.toString());
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) announce(context, e.toString());
    } finally {
      if (mounted) {
        setState(() => busy = false);
        await load();
      }
    }
  }

  Future<void> edit(
    String title,
    String path,
    List<InputSpec> fields, {
    bool patch = false,
  }) async {
    final data = await collectFields(context, title, fields);
    if (data == null) return;
    if (patch) {
      await api.patch(path, data);
    } else {
      await api.post(path, data);
    }
    if (mounted) announce(context, '已保存');
  }

  Future<void> order(Json o) async {
    await showPaymentOrder(context, api, o);
  }

  Future<void> pay(Json product, bool topup) async {
    final available = (catalog!['paymentChannels'] as List).where(
      (c) => c['configured'] == true,
    );
    final channels = <String, String>{
      for (final c in available) c['id'] as String: c['name'] as String,
    };
    final data = await collectFields(
      context,
      topup ? '按金额充值' : '购买 ${product['name']}',
      [
        if (topup)
          InputSpec(
            'yuan',
            '金额（整数元）',
            initial: hundredths(product['minAmountFen']),
            numeric: true,
          ),
        InputSpec('channel', '支付方式', choices: channels),
      ],
      submit: '创建订单',
      note: topup
          ? '¥${hundredths(product['minAmountFen'])}–${hundredths(product['maxAmountFen'])}，每元 ${hundredths(product['creditUnitsPerYuan'])} 积分'
          : '¥${hundredths(product['amountFen'])} · ${hundredths(product['creditUnits'])} 积分',
    );
    if (data == null) return;
    if (topup && !RegExp(r'^[1-9]\d*$').hasMatch(data['yuan']!))
      throw const FormatException('请输入整元金额');
    final body = <String, dynamic>{
      'channel': data['channel'],
      if (topup) ...{
        'ruleVersionId': product['id'],
        'amountFen': toUnits(data['yuan']!),
      } else
        'packageVersionId': product['id'],
    };
    final recent = await api.get('/orders?limit=100');
    final match = (recent['items'] as List).where(
      (o) =>
          o['status'] == 'pending' &&
          o['payment']['channel'] == data['channel'] &&
          (topup
              ? (o['topupRuleVersionId'] == product['id'] &&
                    o['amountFen'] == body['amountFen'])
              : o['packageVersionId'] == product['id']),
    );
    final o = match.isNotEmpty
        ? match.first
        : await journal.submit(api, topup ? '/orders/topups' : '/orders', body);
    if (mounted) await order(o as Json);
  }

  Widget button(String label, Future<void> Function() cb) =>
      TextButton(onPressed: busy ? null : () => run(cb), child: Text(label));
  Widget section(String title, List<Widget> children, {bool open = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: StudioPanel(
          padding: EdgeInsets.zero,
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            title: Text(title, style: StudioStyle.sectionTitle(context)),
            initiallyExpanded: open,
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      );
  @override
  Widget build(BuildContext context) {
    final hasPay = (catalog?['paymentChannels'] as List? ?? []).any(
      (c) => c['configured'] == true,
    );
    return ListView(
      padding: StudioStyle.pageInsets(context),
      children: [
        StudioPageHeading(
          widget.billingOnly ? '套餐与积分' : '个人设置',
          trailing: IconButton(
            tooltip: '刷新',
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ),
        const SizedBox(height: 16),
        if (error.isNotEmpty) Text(error),
        if (me == null && error.isEmpty)
          const Center(child: CircularProgressIndicator.adaptive()),
        if (me != null) ...[
          if (!widget.billingOnly) ...[
            StudioPanel(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: StudioStyle.lilacSoft,
                  foregroundColor: StudioStyle.ink,
                  child: Icon(Icons.person_outline),
                ),
                title: Text(
                  (me!['name'] ?? '').toString().isNotEmpty
                      ? me!['name']
                      : me!['phone'] ?? '我的账户',
                ),
                subtitle:
                    (me!['name'] ?? '').toString().isNotEmpty &&
                        me!['phone'] != null
                    ? Text(me!['phone'])
                    : null,
              ),
            ),
            const SizedBox(height: 12),
            if (widget.onPromotion != null) ...[
              StudioPanel(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.campaign_outlined),
                  title: const Text('推广中心'),
                  subtitle: const Text('代理申请、推广链接与佣金记录'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: widget.onPromotion,
                ),
              ),
              const SizedBox(height: 12),
            ],
            section('账户与安全', [
              ModuleButtons(
                children: [
                  button(me!['phone'] == null ? '绑定手机号' : '换绑手机号', () async {
                    final changed = await showDialog<String>(
                      context: context,
                      builder: (_) => PhoneBindingDialog(
                        api: api,
                        currentPhone: me!['phone'],
                      ),
                    );
                    if (changed != null && mounted) {
                      setState(() => me!['phone'] = changed);
                      announce(context, '手机号已更新');
                    }
                  }),
                  button(
                    '编辑姓名',
                    () => edit('编辑姓名', '/me', [
                      InputSpec('name', '姓名', initial: me!['name'] ?? ''),
                    ], patch: true),
                  ),
                  button(
                    '修改密码',
                    () => edit('修改密码', '/auth/change-password', [
                      const InputSpec('currentPassword', '当前密码', secret: true),
                      const InputSpec(
                        'newPassword',
                        '新密码',
                        secret: true,
                        minLength: 10,
                      ),
                    ]),
                  ),
                ],
              ),
            ], open: true),
            section('已登录设备', [
              ApiRecords(
                key: ValueKey('sessions-$version'),
                api: api,
                path: '/auth/sessions',
                title: '已登录设备',
                onTap: (row) => run(() async {
                  if (row['current'] == true) {
                    await recordDialog(context, '当前登录设备', row);
                    return;
                  }
                  if (await collectFields(
                        context,
                        '撤销设备登录',
                        [],
                        note: row['deviceLabel'],
                      ) !=
                      null)
                    await api.delete('/auth/sessions/${row['id']}');
                }),
              ),
            ]),
          ],
          if (widget.billingOnly) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                color: StudioStyle.lilacSoft,
                borderRadius: BorderRadius.circular(StudioStyle.panelRadius),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('可用积分', style: StudioStyle.sectionTitle(context)),
                    const SizedBox(height: 8),
                    Text(
                      hundredths(wallet?['availableUnits']),
                      style: StudioStyle.pageTitle(context),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '已预占 ${hundredths(wallet?['reservedUnits'])} 积分',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: StudioStyle.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            section('积分与套餐', [
              if ((catalog!['packages'] as List).isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('当前没有在售套餐'),
                ),
              for (final p in catalog!['packages'] as List)
                StudioListRow(
                  child: ListTile(
                    title: Text(p['name']),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (p['originalAmountFen'] != null)
                          Text(
                            '原价 ¥${hundredths(p['originalAmountFen'])}',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: StudioStyle.muted,
                                  decoration: TextDecoration.lineThrough,
                                ),
                          ),
                        Text(
                          '${p['originalAmountFen'] == null ? '' : '折扣价 '}¥${hundredths(p['amountFen'])} · ${hundredths(p['creditUnits'])} 积分',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        if ((p['description'] as String?)?.trim().isNotEmpty ==
                            true)
                          Text(p['description']),
                      ],
                    ),
                    trailing: TextButton(
                      onPressed: hasPay && !busy
                          ? () => run(() => pay(p, false))
                          : null,
                      child: Text(hasPay ? '购买' : '暂未开通'),
                    ),
                  ),
                ),
              ModuleButtons(
                children: [
                  if (catalog!['rechargePolicy'] != null)
                    OutlinedButton(
                      onPressed: hasPay && !busy
                          ? () =>
                                run(() => pay(catalog!['rechargePolicy'], true))
                          : null,
                      child: const Text('按金额充值'),
                    ),
                  if (catalog!['prices'] != null)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => showToolPrices(context, catalog!['prices']),
                      child: const Text('查看工具定价'),
                    ),
                ],
              ),
            ], open: true),
            if (pending.isNotEmpty)
              section('待确认订单请求', [
                for (final (index, i)
                    in pending
                        .skip(pendingPage * recordPageSize)
                        .take(recordPageSize)
                        .indexed) ...[
                  if (index > 0) const SizedBox(height: StudioStyle.itemGap),
                  button('核对并重试原订单', () async {
                    if (await collectFields(
                          context,
                          '重试原订单',
                          [],
                          note: '原请求编号 ${i['key']}，将以相同内容查询或创建订单。',
                        ) ==
                        null)
                      return;
                    final o = await journal.submit(
                      api,
                      i['path'],
                      i['body'],
                      replay: i,
                    );
                    if (mounted) await order(o);
                  }),
                ],
                if (pending.length > recordPageSize)
                  RecordPager(
                    page: pendingPage,
                    hasNext:
                        (pendingPage + 1) * recordPageSize < pending.length,
                    busy: busy,
                    onPrevious: () => setState(() => pendingPage--),
                    onNext: () => setState(() => pendingPage++),
                  ),
              ]),
            section('订单记录', [
              ApiRecords(
                key: ValueKey('orders-$version'),
                api: api,
                path: '/orders',
                title: '订单',
                onTap: (o) => run(() => order(o)),
              ),
            ]),
            section('积分流水', [
              ApiRecords(
                key: ValueKey('ledger-$version'),
                api: api,
                path: '/wallet/ledger',
                title: '积分流水',
              ),
            ]),
          ],
          if (!widget.billingOnly)
            button('退出登录', () async {
              await api.post('/auth/logout', {});
              await api.clear();
              if (mounted) widget.onLogout();
            }),
        ],
      ],
    );
  }
}

Future<void> showPaymentOrder(
  BuildContext context,
  StudioApi api,
  Json order,
) => showDialog<void>(
  context: context,
  builder: (_) => _PaymentDialog(api: api, order: order),
);

class _PaymentDialog extends StatefulWidget {
  const _PaymentDialog({required this.api, required this.order});
  final StudioApi api;
  final Json order;
  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  late Json current = widget.order;
  Timer? timer;
  bool busy = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (allowed(
        'refresh',
        ['pending', 'reconciliation_required'].contains(current['status']),
      ))
        refresh(false);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  bool allowed(String op, bool legacy) =>
      current['actions'] is List ? current['actions'].contains(op) : legacy;
  String? reason(String op) => current['unavailableActions']?[op] as String?;

  Future<void> refresh(bool manual) async {
    if (busy) return;
    setState(() => busy = true);
    final path = '/orders/${current['id']}';
    try {
      final r = manual
          ? (await widget.api.post('$path/check', {}))['order']
          : await widget.api.get(path);
      if (mounted)
        setState(() {
          current = r;
          error = '';
        });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  final qrKey = GlobalKey();
  Future<void> saveQr() async {
    try {
      final boundary =
          qrKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final img = await boundary.toImage(pixelRatio: 3);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (bytes == null) throw StateError('未取得付款码');
      await FileSaver.instance.saveAs(
        name: '织序付款码-${current['id']}',
        fileExtension: 'png',
        bytes: bytes.buffer.asUint8List(),
        mimeType: MimeType.png,
      );
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = current['payment'],
        ready =
            allowed(
              'pay',
              current['status'] == 'pending' && p['status'] == 'ready',
            ) &&
            p['checkoutUrl'] != null;
    return AlertDialog(
      title: Text('订单 · ${displayValue('status', current['status'])}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: StudioStyle.itemGap,
          children: [
            Text(
              '¥ ${hundredths(current['amountFen'])}　${hundredths(current['creditUnits'])} 积分',
            ),
            if (ready) ...[
              RepaintBoundary(
                key: qrKey,
                child: QrImageView(
                  data: p['checkoutUrl'],
                  size: 190,
                  backgroundColor: Colors.white,
                ),
              ),
              TextButton(onPressed: saveQr, child: const Text('保存付款码')),
              Text('请使用${displayValue('channel', p['channel'])}扫码付款'),
            ],
            if (!ready && current['status'] != 'paid')
              Text(reason('pay') ?? '请核对付款状态。已付款时请勿重复支付。'),
            SelectableText('订单号 ${current['id']}'),
            if (current['packageVersionId'] case final String version)
              SelectableText('套餐版本 $version'),
            if (current['topupRuleVersionId'] case final String version)
              SelectableText('充值规则版本 $version'),
            if (reason('checkPayment') case final String message) Text(message),
            TextButton(
              onPressed: allowed('contactSupport', true)
                  ? () => contactAbout(
                      context,
                      widget.api,
                      'order',
                      current['id'],
                    )
                  : null,
              child: const Text('就此订单联系客服'),
            ),
            if (error.isNotEmpty) Text(error),
          ],
        ),
      ),
      actions: [
        DialogButtons(
          children: [
            TextButton(
              onPressed: busy || !allowed('checkPayment', true)
                  ? null
                  : () => refresh(true),
              child: const Text('核对付款结果'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        ),
      ],
    );
  }
}
