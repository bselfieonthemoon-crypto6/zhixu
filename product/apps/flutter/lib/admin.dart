import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'promotion_links.dart';
import 'task_policy.dart' show activeStates, terminalTaskStates;
import 'admin_catalog_editor.dart';
import 'admin_directory_editor.dart';
import 'admin_console.dart';
import 'admin_effective_rules.dart';
import 'admin_overview.dart';
import 'admin_support.dart';
import 'admin_records.dart';
import 'affiliate_settlement.dart';
import 'page_location_native.dart'
    if (dart.library.js_interop) 'page_location_web.dart';
import 'studio_theme.dart';
import 'dialog_buttons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'account_controls.dart';
import 'studio_api.dart';

part 'admin_settings.dart';
part 'admin_operators.dart';
part 'admin_tool_catalog.dart';
part 'admin_provider.dart';
part 'admin_workspace.dart';
part 'admin_inspector.dart';
part 'admin_merchant.dart';
part 'admin_promotion.dart';

const _areas = <String, (String, IconData, String)>{
  'effective-rules': ('生效规则', Icons.rule_outlined, ''),
  'overview': ('概览', Icons.dashboard_outlined, ''),
  'users': ('用户与积分', Icons.group_outlined, 'users.read'),
  'support': ('客服中心', Icons.support_agent_outlined, 'users.read'),
  'prices': ('工具管理与定价', Icons.sell_outlined, 'billing.read'),
  'packages': ('积分套餐', Icons.card_membership, 'billing.read'),
  'recharge-rules': ('充值规则', Icons.toll, 'billing.read'),
  'orders': ('订单与退款', Icons.receipt_long_outlined, 'billing.read'),
  'delivery-reconciliations': (
    '交付核对',
    Icons.fact_check_outlined,
    'billing.read',
  ),
  'affiliates': ('代理与佣金', Icons.groups_outlined, 'billing.read'),
  'providers': ('模型服务商', Icons.hub_outlined, 'providers.manage'),
  'payments': ('支付配置', Icons.payments_outlined, 'billing.read'),
  'jobs': ('任务记录', Icons.inventory_2_outlined, 'users.read'),
  'audit': ('审计日志', Icons.history, 'audit.read'),
  'operators': ('管理员管理', Icons.manage_accounts_outlined, 'admins.manage'),
  'settings': ('管理设置', Icons.settings_outlined, ''),
};
const _reason = InputSpec('reason', '操作原因', minLength: 3);

class AdminApp extends StatefulWidget {
  const AdminApp({super.key, required this.api});
  final StudioApi api;
  @override
  State<AdminApp> createState() => _AdminState();
}

class _AdminState extends State<AdminApp> {
  Json? admin;
  bool restoring = true, busy = false;
  bool restoreFailed = false;
  String area = 'overview', challenge = '', error = '';
  int version = 0;
  String orderTab = 'orders';
  String promotionTab = 'overview';
  bool supportContact = false;
  String? initialStatus;
  DateTimeRange? jobWindow;
  String initialFragment = '';
  void Function()? stopWatching;
  void navigate(String next, [String? tab, bool replaceLocation = false]) {
    if (!canOpenArea(next)) return;
    final parts = (tab ?? '').split('/');
    final list =
        next == 'orders' &&
            const ['refunds', 'payment-reconciliations'].contains(parts.first)
        ? parts.first
        : 'orders';
    var status = next == 'orders' && parts.length == 2 && parts.last.isNotEmpty
        ? parts.last
        : null;
    DateTimeRange? range;
    if (next == 'jobs' && parts.length == 4 && parts.first == 'range') {
      final from = DateTime.tryParse(parts[1]),
          to = DateTime.tryParse(parts[2]);
      final filter = parts[3];
      if (from != null &&
          to != null &&
          from.isUtc &&
          to.isUtc &&
          from.isBefore(to) &&
          (filter == 'all' ||
              activeStates.contains(filter) ||
              terminalTaskStates.contains(filter))) {
        range = DateTimeRange(start: from, end: to);
        status = filter == 'all' ? null : filter;
      }
    }
    setState(() {
      area = next;
      supportContact =
          next == 'support' && tab == 'contact' && has('admins.manage');
      orderTab = list;
      promotionTab =
          next == 'affiliates' && const ['agents', 'applications'].contains(tab)
          ? tab!
          : 'overview';
      initialStatus = status;
      jobWindow = range;
      error = '';
    });
    publishStudioPage(routeFragment, replace: replaceLocation);
  }

  String get routeFragment => area == 'support' && supportContact
      ? 'support/contact'
      : area == 'affiliates' && promotionTab != 'overview'
      ? 'affiliates/$promotionTab'
      : area == 'jobs' && jobWindow != null
      ? "jobs/range/${jobWindow!.start.toIso8601String()}/${jobWindow!.end.toIso8601String()}/${initialStatus ?? 'all'}"
      : area == 'orders' && (orderTab != 'orders' || initialStatus != null)
      ? [area, orderTab, ?initialStatus].join('/')
      : area;
  void readLocation(String raw) {
    initialFragment = raw;
    if (admin == null) return;
    final parts = raw.replaceFirst(RegExp(r'^/'), '').split('/');
    final next = canOpenArea(parts.first) ? parts.first : 'overview';
    final sub =
        ['orders', 'affiliates', 'support', 'jobs'].contains(next) &&
            parts.length > 1
        ? parts.skip(1).join('/')
        : null;
    // Normalize an invalid bookmark in place and keep back/forward history intact.
    navigate(next, sub, true);
  }

  final email = TextEditingController(),
      password = TextEditingController(),
      factor = TextEditingController();
  bool recovery = false;
  List<Json> pending = [];
  StudioApi get api => widget.api;
  FinancialJournal get journal =>
      FinancialJournal(admin!['id'], api.base.toString(), admin: true);
  @override
  void initState() {
    super.initState();
    api.onExpired = expire;
    initialFragment = kIsWeb ? Uri.base.fragment : '';
    stopWatching = watchStudioPage(readLocation);
    restore();
  }

  @override
  void dispose() {
    stopWatching?.call();
    api.onExpired = null;
    for (final c in [email, password, factor]) {
      c.dispose();
    }
    super.dispose();
  }

  void expire() {
    if (admin == null) return;
    api.clear();
    closeSession('会话已结束，请重新登录');
  }

  void closeSession(String message) {
    if (!mounted) return;
    if (admin != null) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      initialFragment = 'overview';
      publishStudioPage(initialFragment, replace: true);
    }
    setState(() {
      admin = null;
      pending = [];
      area = 'overview';
      orderTab = 'orders';
      initialStatus = null;
      jobWindow = null;
      challenge = '';
      factor.clear();
      password.clear();
      recovery = false;
      error = message;
    });
  }

  Future<void> restore() async {
    restoreFailed = false;
    try {
      final r = await api.get('/admin/auth/me');
      if (mounted) setState(() => admin = r['admin']);
      if (mounted && admin != null) {
        readLocation(initialFragment);
        await loadJournal();
      }
    } catch (e) {
      if (mounted && !(e is ApiFailure && e.status == 401)) {
        setState(() {
          restoreFailed = admin == null;
          error = e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => restoring = false);
    }
  }

  Future<void> loadJournal() async {
    if (admin == null) return;
    final actor = admin!['id'];
    final rows = await journal.pending();
    if (mounted && actor == admin?['id']) setState(() => pending = rows);
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        setState(() => busy = false);
        try {
          await loadJournal();
        } catch (e) {
          if (mounted) setState(() => error = '无法读取待核对记录：$e');
        }
      }
    }
  }

  Future<void> login() async {
    if (challenge.isEmpty) {
      final r = await api.post('/admin/auth/login', {
        'email': email.text.trim(),
        'password': password.text,
      });
      if (!mounted) return;
      password.clear();
      setState(() {
        restoreFailed = false;
        challenge = r['challengeId'] ?? '';
        admin = r['admin'];
      });
    } else {
      final r = await api.post('/admin/auth/mfa/verify', {
        'challengeId': challenge,
        recovery ? 'recoveryCode' : 'totp': factor.text.trim(),
      });
      if (!mounted) return;
      factor.clear();
      setState(() {
        challenge = '';
        admin = r['admin'];
      });
    }
    if (mounted && admin != null) readLocation(initialFragment);
  }

  Future<void> logout() async {
    await api.post('/admin/auth/logout', {});
    await api.clear();
    closeSession('');
  }

  bool canOpenArea(String area) =>
      _areas.containsKey(area) &&
      (has(_areas[area]!.$3) ||
          (area == 'support' &&
              (has('admins.manage') || has('support.manage'))));

  bool has(String perm) =>
      perm.isEmpty ||
      (admin?['permissions'] as List? ?? []).any((p) => p == perm || p == '*');
  Future<dynamic> mutate(
    String path,
    Json body, {
    String method = 'POST',
    bool financial = false,
    Json? replay,
  }) async {
    final result = financial
        ? await journal.submit(api, '/admin$path', body, replay: replay)
        : await api.request(method, '/admin$path', body: body);
    if (mounted) {
      setState(() => version++);
      announce(context, '操作已提交');
    }
    return result;
  }

  Future<void> formAction(
    String title,
    String path,
    List<InputSpec> fields, {
    Json Function(Map<String, String>)? body,
    bool financial = false,
    String? note,
    String method = 'POST',
  }) async {
    if (!mounted) return;
    final data = await collectFields(
      context,
      title,
      fields,
      note: note,
      submit: title,
    );
    if (data == null) return;
    await mutate(
      path,
      body?.call(data) ?? data,
      financial: financial,
      method: method,
    );
  }

  Widget loginPage() => _ConsoleLoginFrame(
    title: '管理员登录',
    child: AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: StudioStyle.groupGap,
        children: [
          if (challenge.isEmpty) ...[
            TextField(
              controller: email,
              enabled: !busy,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.username],
              decoration: const InputDecoration(labelText: '管理员邮箱'),
            ),
            TextField(
              controller: password,
              enabled: !busy,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: '密码'),
              onSubmitted: (_) => run(login),
            ),
          ] else ...[
            SwitchListTile.adaptive(
              title: const Text('使用恢复码'),
              value: recovery,
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      recovery = v;
                      factor.clear();
                    }),
            ),
            TextField(
              controller: factor,
              enabled: !busy,
              autofillHints: const [AutofillHints.oneTimeCode],
              decoration: InputDecoration(
                labelText: recovery ? '恢复码' : '身份验证器的六位验证码',
              ),
              onSubmitted: (_) => run(login),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                      challenge = '';
                      factor.clear();
                    }),
              child: const Text('返回登录'),
            ),
          ],
          if (error.isNotEmpty) Text(error),
          if (restoreFailed)
            TextButton(
              onPressed: busy ? null : () => run(restore),
              child: const Text('重试恢复管理会话'),
            ),
          FilledButton(
            onPressed: busy ? null : () => run(login),
            child: Text(
              busy
                  ? '验证中…'
                  : challenge.isEmpty
                  ? '继续'
                  : '验证并登录',
            ),
          ),
          if (challenge.isEmpty)
            TextButton(
              onPressed: busy ? null : () => run(activateInvitation),
              child: const Text('使用邀请码激活管理员账号'),
            ),
        ],
      ),
    ),
  );
  Future<void> detail(String path, Json row) async {
    final id = row['id'];
    final actions = <String, Future<void> Function()>{};
    void reason(
      String label,
      String endpoint, {
      Json extra = const {},
      bool money = false,
      String permission = 'billing.adjust',
      String method = 'POST',
    }) {
      if (!has(permission)) return;
      actions[label] = () => formAction(
        label,
        endpoint,
        [_reason],
        note: path == 'users'
            ? adminAccountIdentifier(row)
            : '${row['name'] ?? row['email'] ?? row['label'] ?? id ?? row['jobId']}　${row['amountFen'] != null ? '¥${hundredths(row['amountFen'])}' : ''}',
        body: (v) => {...extra, ...v},
        financial: money,
        method: method,
      );
    }

    switch (path) {
      case 'operators':
        operatorActions(row, actions);
      case 'users':
        if (has('billing.adjust') && has('users.read')) {
          if (row['agentCode'] != null && row['status'] == 'active') {
            actions['绑定直属下线'] = () => bindDownline(row);
          }
          actions['设置直属上级'] = () => editSubaccount(row);
        }
        if (row['agentCode'] != null && has('billing.read')) {
          if (row['agentProfileId'] != null) {
            actions['查看代理档案'] = () async {
              final profile = await api.get(
                '/admin/affiliates/${row['agentProfileId']}',
              );
              if (mounted) await detail('affiliates', Json.from(profile));
            };
          }
          actions['代理推广链接'] = () => shareAgent(row['agentCode']);
        } else if (row['agentCode'] == null &&
            row['status'] == 'active' &&
            has('billing.adjust')) {
          actions['设为代理'] = () => createAgent(row);
        }
        if (has('billing.read'))
          actions['积分流水'] = () =>
              recordsDialog('用户积分流水', '/admin/wallets/$id/ledger');
        if (has('billing.adjust'))
          actions['调整积分'] = () => formAction(
            '调整积分',
            '/wallets/$id/adjustments',
            [
              const InputSpec(
                'direction',
                '调整方向',
                choices: {'add': '增加', 'remove': '扣减'},
              ),
              const InputSpec('amount', '积分数', numeric: true),
              _reason,
            ],
            note: adminAccountIdentifier(row),
            financial: true,
            body: (v) {
              final units = toUnits(v['amount']!);
              if (BigInt.parse(units) <= BigInt.zero)
                throw const FormatException('请输入正积分数');
              return {
                'units': v['direction'] == 'add' ? units : '-$units',
                'reason': v['reason'],
              };
            },
          );
        final disabled = row['status'] == 'disabled';
        reason(
          disabled ? '启用账户' : '停用账户',
          '/users/$id/status',
          extra: {'status': disabled ? 'active' : 'disabled'},
          permission: 'users.sessions.revoke',
        );
        reason(
          '撤销全部会话',
          '/users/$id/revoke-sessions',
          permission: 'users.sessions.revoke',
        );
      case 'prices':
      case 'packages':
      case 'recharge-rules':
        if (row['status'] == 'draft')
          reason('发布', '/$path/$id/publish', permission: 'prices.publish');
        if (path == 'packages' &&
            row['status'] == 'published' &&
            has('prices.publish')) {
          actions['修改价格'] = () => showCatalogEditor(
            context,
            package: true,
            existing: row,
            save: (body) async {
              await mutate('/packages/$id/price', body);
            },
          );
        }
        if (path == 'packages' && row['status'] == 'published')
          reason('下架套餐', '/packages/$id/archive', permission: 'prices.publish');
      case 'orders':
        if (row['actions'] is List
            ? row['actions'].contains('refund')
            : row['status'] == 'paid')
          reason('全额退款', '/orders/$id/refunds', money: true);
        if (row['actions'] is List
            ? row['actions'].contains('checkPayment')
            : (['pending', 'expired'].contains(row['status']) ||
                  row['affiliateCashPending'] == true))
          reason('主动查单', '/orders/$id/check-payment', money: true);
      case 'refunds':
        reason('查询退款状态', '/refunds/$id/reconcile', money: true);
      case 'payment-reconciliations':
        if (row['status'] == 'pending')
          reason('核对支付状态', '/payment-reconciliations/$id/resolve', money: true);
      case 'delivery-reconciliations':
        for (final key in ['settle', 'release']) {
          if (row['resolutionEligibility']?[key == 'settle'
                  ? 'canSettle'
                  : 'canRelease'] ==
              true)
            reason(
              key == 'settle' ? '确认结算' : '释放预占',
              '/jobs/${row['jobId']}/items/${row['itemId']}/resolve-delivery',
              extra: {'resolution': key},
              money: true,
            );
        }
      case 'providers':
        actions['创建新版本'] = () => provider(row);
        actions['测试能力'] = () async {
          if (await collectFields(
                context,
                '测试服务商',
                [],
                note: '将向 ${row['name']} 发起服务端真实能力测试，可能产生服务商费用。',
              ) ==
              null)
            return;
          final r = await mutate('/providers/$id/test', {});
          if (mounted) await recordDialog(context, '测试结果', r);
        };
        if (row['status'] == 'validated')
          reason(
            '发布模型',
            '/providers/$id/publish',
            permission: 'providers.manage',
          );
        if (row['status'] == 'published') {
          reason(
            '设为默认',
            '/providers/$id/activate',
            permission: 'providers.manage',
          );
          actions['管理接单状态'] = () =>
              formAction('设置渠道接单', '/providers/$id/traffic', [
                InputSpec(
                  'role',
                  '模型用途',
                  choices: {
                    if (row['kind'] != 'image') 'vision': '识别',
                    if (row['kind'] != 'vision') 'image': '生图',
                  },
                ),
                const InputSpec(
                  'paused',
                  '接单状态',
                  choices: {'true': '暂停', 'false': '恢复'},
                ),
                _reason,
              ], body: (v) => {...v, 'paused': v['paused'] == 'true'});
        }
        reason(
          '删除模型',
          '/providers/$id',
          method: 'DELETE',
          permission: 'providers.manage',
        );
      case 'payments':
        if (has('providers.manage') &&
            ['wechat', 'alipay'].contains(row['channel'])) {
          actions['以此新建版本'] = () => merchant(row['channel'], previous: row);
        }
      case 'affiliates/applications':
        if (row['status'] == 'pending' && has('billing.adjust')) {
          for (final decision in {
            'approve': '通过申请',
            'reject': '驳回申请',
          }.entries) {
            actions[decision.value] = () => formAction(
              decision.value,
              '/affiliates/applications/$id/review',
              [_reason],
              body: (v) => {'decision': decision.key, 'reason': v['reason']},
              note: decision.key == 'approve'
                  ? '通过后为 ${row['name'] ?? row['email'] ?? row['userId']} 开通代理，系统分配代理 ID，并使用默认佣金比例。'
                  : '申请人将在前端看到驳回原因。',
              financial: true,
            );
          }
        }
      case 'affiliates':
        if (row['code'] != null)
          actions['代理推广链接'] = () => shareAgent(row['code']);
        for (final e in {
          'customers': '直属下线',
          'entries': '佣金与打款',
          'pending-orders': '实付待核对',
        }.entries) {
          actions[e.value] = () => recordsDialog(
            e.value,
            '/admin/affiliates/$id/${e.key}',
            allowCheck: e.key == 'pending-orders' && has('billing.adjust'),
          );
        }
        if (has('prices.publish'))
          actions['调整佣金比例'] = () => formAction(
            '设置代理比例',
            '/affiliates/$id/rate',
            [
              InputSpec(
                'rate',
                '佣金比例 %（留空跟随默认）',
                optional: true,
                initial: row['rateBps'] == null
                    ? ''
                    : hundredths(row['rateBps']),
              ),
              _reason,
            ],
            body: (v) => {
              'rateBps': v['rate']!.isEmpty
                  ? null
                  : int.parse(toUnits(v['rate']!)),
              'expectedRateBps': row['rateBps'],
              'reason': v['reason'],
            },
          );
        actions['查看结算单'] = () => viewSettlements(row);
        final available = BigInt.tryParse(
          (row['availablePayoutFen'] ?? row['balanceFen']).toString(),
        );
        if (has('billing.adjust') &&
            (available != null && available > BigInt.zero) &&
            row['reservedPayoutFen'] != null &&
            row['reservedPayoutFen'].toString() == '0') {
          actions['创建结算单'] = () => prepareSettlement(row);
        }
    }
    final chosen = await _inspectRecord(
      context,
      path,
      row,
      actions.keys.toList(),
      custom: path == 'operators'
          ? Text(
              '${statuses[row['status']] ?? row['status']} · ${(row['permissions'] as List).map((p) => _permissionNames[p] ?? p).join('、')}',
            )
          : path == 'providers'
          ? providerDetails(row)
          : path == 'prices'
          ? _VersionPrices(row, api.get('/admin/tool-catalog'))
          : null,
    );
    if (chosen != null && mounted) await actions[chosen]!();
  }

  Future<void> recordsDialog(
    String title,
    String path, {
    bool allowCheck = false,
  }) async {
    final selected = await showDialog<Json>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 530,
          child: SingleChildScrollView(
            child: ApiRecords(
              api: api,
              path: path,
              title: title,
              onTap: allowCheck ? (row) => Navigator.pop(c, row) : null,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
    if (selected != null && mounted) {
      await formAction(
        '核对已支付订单',
        '/orders/${selected['id']}/check-payment',
        [_reason],
        financial: true,
        note:
            '订单 ${selected['id']} · ¥${hundredths(selected['amountFen'])}。实付金额以支付渠道查单为准。',
      );
    }
  }

  Widget action(String label, Future<void> Function() f) => FilledButton.tonal(
    onPressed: busy ? null : () => run(f),
    child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
  );
  Widget records(String path) => AdminRecords(
    key: ValueKey('$area/$path'),
    api: api,
    path: path,
    version: version,
    initialStatus: path == 'affiliates/applications'
        ? 'pending'
        : initialStatus,
    window: path == 'jobs' ? jobWindow : null,
    onWindowChanged: (status) {
      final range = jobWindow!;
      final tab = status == null
          ? null
          : "range/${range.start.toIso8601String()}/${range.end.toIso8601String()}/${status.isEmpty ? 'all' : status}";
      navigate('jobs', tab, true);
    },
    onTap: busy ? null : (row) => run(() => detail(path, row)),
  );
  void refresh() => setState(() => version++);

  @override
  Widget build(BuildContext context) {
    if (restoring)
      return const Scaffold(
        body: Center(child: CircularProgressIndicator.adaptive()),
      );
    if (admin == null) return loginPage();
    return workspace();
  }

  Widget pendingPanel() => StudioPanel(
    padding: EdgeInsets.zero,
    child: ExpansionTile(
      title: Text('待确认财务操作 · ${pending.length}'),
      shape: const Border(),
      collapsedShape: const Border(),
      childrenPadding: const EdgeInsets.symmetric(horizontal: 12),
      children: [
        for (final i in pending)
          StudioListRow(
            child: ListTile(
              title: Text(i['path']),
              subtitle: Text(i['body']['reason'] ?? ''),
              trailing: TextButton(
                onPressed: busy || !has('billing.adjust')
                    ? null
                    : () => run(() async {
                        if (await collectFields(
                              context,
                              '重试原财务请求',
                              [],
                              note:
                                  '目标 ${i['path']}\n${(i['body'] as Map).entries.map((e) => "${labels[e.key] ?? e.key}　${e.value}").join('\n')}',
                            ) !=
                            null) {
                          await mutate(
                            (i['path'] as String).substring('/admin'.length),
                            i['body'],
                            financial: true,
                            replay: i,
                          );
                        }
                      }),
                child: const Text('重试'),
              ),
            ),
          ),
      ],
    ),
  );
}
