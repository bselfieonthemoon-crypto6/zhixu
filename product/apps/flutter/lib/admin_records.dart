import 'task_policy.dart' show taskStates;
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'admin_console.dart';
import 'account_controls.dart' show Json, displayValue, hundredths, statuses;
import 'studio_api.dart';
import 'studio_theme.dart' show StudioListRow;

const _ink = consoleInk;
const _muted = consoleMuted;
const _teal = consoleGreen;
const _line = consoleLine;
const _wash = consoleCanvas;

class _Field {
  const _Field(this.label, this.key, {this.sub, this.flex = 2});
  final String label, key;
  final String? sub;
  final int flex;
}

class _Register {
  const _Register(
    this.title,
    this.icon,
    this.fields, {
    this.search,
    this.states = const [],
  });
  final String title;
  final IconData icon;
  final List<_Field> fields;
  final String? search;
  final List<String> states;
}

const _versionStates = ['draft', 'published', 'archived'];
const _state = _Field('状态', 'status');
const _created = _Field('创建时间', 'createdAt', flex: 3);
const _directories = {
  'users': _Register(
    '用户目录',
    Icons.people_outline,
    [
      _Field('用户', 'identity', sub: 'identityDetail', flex: 5),
      _state,
      _Field('邮箱验证', 'emailVerified'),
      _Field('注册时间', 'createdAt', flex: 3),
    ],
    search: '搜索手机号、姓名、邮箱或用户 ID',
    states: ['active', 'disabled'],
  ),
  'operators': _Register(
    '管理员账号',
    Icons.manage_accounts_outlined,
    [_Field('管理员邮箱', 'email', flex: 4), _state, _created],
    search: '搜索管理员邮箱',
    states: ['active', 'invited', 'disabled'],
  ),
  'prices': _Register('定价版本', Icons.sell_outlined, [
    _Field('版本编号', 'id', flex: 4),
    _Field('覆盖工具', 'toolsCount'),
    _Field('已启用规则', 'enabledRules'),
    _state,
    _Field('发布时间', 'publishedAt', flex: 3),
  ], states: _versionStates),
  'packages': _Register(
    '套餐目录',
    Icons.card_membership,
    [
      _Field('套餐名称', 'name', sub: 'description', flex: 5),
      _Field('实售价', 'amountFen', sub: 'originalAmountFen'),
      _Field('套餐积分', 'creditUnits'),
      _state,
    ],
    search: '搜索套餐名称或编号',
    states: _versionStates,
  ),
  'recharge-rules': _Register('充值规则版本', Icons.toll, [
    _Field('充值金额区间', 'rechargeRange', sub: 'id', flex: 4),
    _Field('每元积分', 'creditUnitsPerYuan'),
    _Field('充值步长', 'stepFen'),
    _state,
    _Field('发布时间', 'publishedAt', flex: 3),
  ], states: _versionStates),
  'orders': _Register(
    '订单记录',
    Icons.receipt_long_outlined,
    [
      _Field('订单号', 'id', sub: 'orderKind', flex: 4),
      _Field('支付渠道', 'paymentChannel'),
      _Field('订单金额', 'amountFen'),
      _Field('订单积分', 'creditUnits'),
      _state,
      _created,
    ],
    search: '搜索订单号或用户 ID',
    states: [
      'pending',
      'paid',
      'expired',
      'reconciliation_required',
      'refund_pending',
      'refunded',
    ],
  ),
  'refunds': _Register(
    '退款记录',
    Icons.currency_exchange,
    [
      _Field('退款编号', 'id', sub: 'reason', flex: 4),
      _Field('原订单号', 'orderId', flex: 3),
      _Field('退款金额', 'amountFen'),
      _state,
      _created,
    ],
    search: '搜索退款编号或订单号',
    states: [
      'reserved',
      'dispatching',
      'processing',
      'uncertain',
      'succeeded',
      'closed',
    ],
  ),
  'payment-reconciliations': _Register(
    '支付核对记录',
    Icons.fact_check_outlined,
    [
      _Field('关联订单号', 'orderId', sub: 'transactionId', flex: 4),
      _Field('支付渠道', 'channel'),
      _Field('核对金额', 'amountFen'),
      _state,
      _created,
    ],
    search: '搜索订单号、渠道流水或核对编号',
    states: ['pending', 'resolved'],
  ),
  'delivery-reconciliations': _Register('待核对交付项', Icons.inventory_2_outlined, [
    _Field('交付项', 'label', sub: 'jobId', flex: 4),
    _Field('工具', 'toolId'),
    _Field('仍预占积分', 'heldUnits'),
    _state,
    _Field('处理条件', 'eligibility', flex: 3),
  ]),
  'affiliates/applications': _Register(
    '入驻申请',
    Icons.how_to_reg_outlined,
    [
      _Field('申请人', 'identity', sub: 'identityDetail', flex: 4),
      _Field('推广计划', 'note', flex: 5),
      _state,
      _Field('申请时间', 'createdAt', flex: 3),
    ],
    states: ['pending', 'approved', 'rejected'],
  ),
  'affiliates': _Register('代理台账', Icons.groups_outlined, [
    _Field('代理账号', 'identity', sub: 'identityDetail', flex: 4),
    _Field('代理码', 'code'),
    _Field('客户数', 'customerCount'),
    _Field('返佣比例', 'effectiveRateBps'),
    _Field('可结算佣金', 'availablePayoutFen'),
    _Field('待打款', 'reservedPayoutFen'),
    _Field('待核对订单', 'pendingOrderCount'),
  ], search: '搜索代理码、姓名、邮箱或用户 ID'),
  'jobs': _Register(
    '任务明细',
    Icons.assignment_outlined,
    [
      _Field('创作工具', 'toolId', sub: 'id', flex: 4),
      _Field('操作', 'operation'),
      _Field('交付项数', 'itemsCount'),
      _state,
      _created,
    ],
    search: '搜索任务号、工具或用户 ID',
    states: [
      'awaiting_upload',
      'ready',
      'queued',
      'running',
      'delivering',
      'reconciliation_required',
      'succeeded',
      'partial',
      'failed',
      'cancelled',
    ],
  ),
  'audit': _Register('操作事件', Icons.history, [
    _Field('操作', 'action', sub: 'permission', flex: 3),
    _Field('操作人 ID', 'actorId', flex: 3),
    _Field('关联资源', 'resourceId', flex: 3),
    _Field('操作原因', 'reason', flex: 3),
    _Field('发生时间', 'createdAt', flex: 3),
  ], search: '搜索操作人、资源、动作或原因'),
  'payments': _Register('商户配置版本', Icons.account_balance_outlined, [
    _Field('支付渠道', 'channel', sub: 'appId', flex: 3),
    _Field('商户号', 'merchantId', flex: 3),
    _Field('当前版本', 'current'),
    _Field('保存时状态', 'enabled'),
    _created,
  ]),
  'providers': _Register('模型部署', Icons.hub_outlined, [
    _Field('服务商', 'name', sub: 'baseUrl', flex: 4),
    _Field('模型', 'modelNames', flex: 3),
    _Field('版本', 'version'),
    _state,
    _created,
  ]),
};

const _toolLabels = {
  'revision': '全品类改款',
  'knit': '毛织改款',
  'sketch': '手绘融合',
  'recolor': '改色',
  'elements': '服装加元素',
  'region': '框选修改',
  'swatch': '纱线织样',
  'tryon': '面料试穿',
  'white': '3D 白底图',
  'photo': '一键实拍图',
  'look': '模特 LOOK',
  'outfit': '单品搭配',
  'production': '服装制单',
};
const _operations = {
  'generate': '生成',
  'append': '追加方案',
  'retry': '重试',
  'analyze': '分析',
  'replace': '替换',
  'redraw': '重绘',
  'refresh': '刷新',
  'hd': '高清生成',
  'preview_hd': '高清预览',
  'preview_edit': '编辑预览',
  'fill': '补全',
  'pose': '更换姿势',
  'extend': '扩展',
};
const _events = {
  'adjustment': '调整积分',
  'merchant-config': '保存支付配置',
  'revoke-sessions': '撤销用户会话',
  'package-archive': '下架套餐',
  'package-price-change': '修改套餐价格',
  'package-create': '创建套餐',
  'package-publish': '发布套餐',
  'payment-query': '核对支付',
  'refund-query': '核对退款',
  'refund-reserve': '锁定退款积分',
  'recharge-rule-create': '创建充值规则',
  'recharge-rule-publish': '发布充值规则',
  'publish-and-route': '发布并加入路由',
  'activate': '设为首选',
  'create': '创建版本',
  'publish': '发布版本',
  'affiliate-payout': '佣金打款',
  'affiliate-settlement-created': '创建佣金结算单',
  'affiliate-settlement-paid': '确认佣金已打款',
  'affiliate-settlement-cancelled': '取消佣金结算单',
  'admin-invite': '邀请管理员',
  'admin-reinvite': '重新邀请管理员',
  'admin-activate': '激活管理员',
  'admin-enable': '启用管理员',
  'admin-disable': '停用管理员',
  'admin-permissions': '调整管理员权限',
  'affiliate-subaccount': '调整下线归属',
  'account-mail-config': '保存邮件配置',
  'reauth': '再次验证身份',
  'mfa-enrollment-begin': '开始设置双重验证',
  'mfa-enrollment-confirm': '确认双重验证',
  'mfa-recovery-rotate': '更换恢复码',
  'login': '后台登录',
  'mfa-failed': '双重验证失败',
};

const _extraStates = {
  'refund_pending': '退款中',
  'reserved': '积分已锁定',
  'dispatching': '提交中',
  'closed': '已关闭',
  'ready': '待执行',
  'awaiting_upload': '待上传',
  'delivering': '交付中',
  'delivery_review': '待人工审核',
  'delivery_uncertain': '交付待核实',
};

String _statusText(String path, Object? status) {
  if ((path == 'jobs' || path == 'delivery-reconciliations') &&
      taskStates[status] != null)
    return taskStates[status]!;
  if (path == 'affiliates/applications')
    return const {
          'pending': '待审核',
          'approved': '已通过',
          'rejected': '已驳回',
        }[status] ??
        '未知';
  if (path == 'orders' && status == 'pending') return '待付款';
  if (path == 'payment-reconciliations' && status == 'pending') return '待核对';
  if (path == 'refunds' && status == 'succeeded') return '退款成功';
  return _extraStates[status] ?? statuses[status] ?? status?.toString() ?? '—';
}

String adminAccountIdentifier(Json row) {
  for (final key in ['phone', 'email', 'userId', 'id']) {
    final text = row[key]?.toString().trim();
    if (text != null && text.isNotEmpty) return text;
  }
  return '—';
}

String adminAccountName(Json row) {
  final name = row['name']?.toString().trim() ?? '';
  return name.isEmpty ? adminAccountIdentifier(row) : name;
}

String _value(Json row, String key, String path) {
  switch (key) {
    case 'identity':
      return adminAccountName(row);
    case 'agentIdentity':
      final parent = row.containsKey('effectiveReferrerCode')
          ? row['effectiveReferrerCode']
          : row['subaccountCode'] ?? row['referrerCode'];
      final affiliations = [
        if (row['agentCode'] != null) '代理 ID · ${row['agentCode']}',
        if (parent != null) '直属上级 · $parent',
      ];
      return affiliations.isEmpty ? '普通用户' : affiliations.join('\n');
    case 'identityDetail':
      final account = adminAccountIdentifier(row);
      if (path == 'users' && row['userNumber'] != null) {
        return [
          '用户 ID · ${row['userNumber']}',
          if (account != adminAccountName(row) &&
              (row['phone'] != null || row['email'] != null))
            account,
        ].join('\n');
      }
      return account != adminAccountName(row)
          ? account
          : (row['id']?.toString() ?? '—');
    case 'status':
      return _statusText(path, row[key]);
    case 'operation':
      return _operations[row[key]] ?? row[key]?.toString() ?? '—';
    case 'action':
      return _events[row[key]] ?? row[key]?.toString() ?? '—';
    case 'toolId':
      return _toolLabels[row[key]] ?? row[key]?.toString() ?? '—';
    case 'emailVerified':
      return switch (row[key]) {
        true => '已验证',
        false => '未验证',
        _ => '—',
      };
    case 'enabled':
      return switch (row[key]) {
        true => '启用',
        false => '停用',
        _ => '—',
      };
    case 'current':
      return switch (row[key]) {
        true => '当前收款',
        false => '其他版本',
        _ => '—',
      };
    case 'itemsCount':
      return (row['items'] as List?)?.length.toString() ?? '—';
    case 'toolsCount':
    case 'enabledRules':
      final rules = (row['rules'] as List?)?.whereType<Map>();
      if (rules == null) return '—';
      if (key == 'toolsCount')
        return rules
            .map((r) => r['toolId'])
            .whereType<String>()
            .toSet()
            .length
            .toString();
      return '${rules.where((r) => r['enabled'] == true).length} / ${rules.length}';
    case 'rechargeRange':
      if (row['minAmountFen'] == null || row['maxAmountFen'] == null)
        return '—';
      return '¥${hundredths(row['minAmountFen'])} – ¥${hundredths(row['maxAmountFen'])}';
    case 'eligibility':
      final e = row['resolutionEligibility'];
      if (e is! Map) return '—';
      if (e['canSettle'] == true && e['canRelease'] == true) return '可结算或释放';
      if (e['canSettle'] == true) return '可结算';
      if (e['canRelease'] == true) return '可释放积分';
      return '暂不可处理';
    case 'orderKind':
      return switch (row['kind']) {
        'topup' => '自定义充值',
        'package' => '套餐购买',
        _ => '—',
      };
    case 'paymentChannel':
      return displayValue('channel', (row['payment'] as Map?)?['channel']);
    case 'modelNames':
      return [
        row['visionModel'],
        row['imageModel'],
        row['model'],
      ].whereType<String>().where((s) => s.isNotEmpty).toSet().join(' / ');
  }
  final raw = row[key];
  if (raw == null || raw == '') return '—';
  if (key.endsWith('Fen')) return '¥${hundredths(raw)}';
  if ([
    'name',
    'email',
    'description',
    'reason',
    'permission',
    'label',
    'code',
    'version',
    'transactionId',
    'merchantId',
    'appId',
    'actorId',
    'resourceId',
    'id',
    'orderId',
    'jobId',
  ].contains(key))
    return raw.toString();
  return displayValue(key, raw);
}

class AdminRecords extends StatefulWidget {
  const AdminRecords({
    super.key,
    required this.api,
    required this.path,
    required this.version,
    required this.onTap,
    this.canSelect,
    this.initialStatus,
    this.window,
    this.onWindowChanged,
  });
  final StudioApi api;
  final String path;
  final int version;
  final ValueChanged<Json>? onTap;
  final bool Function(Json)? canSelect;
  final String? initialStatus;
  final DateTimeRange? window;
  final ValueChanged<String?>? onWindowChanged;
  @override
  State<AdminRecords> createState() => _AdminRecordsState();
}

class _AdminRecordsState extends State<AdminRecords> {
  final _input = TextEditingController();
  final _history = <String?>[null];
  Timer? _debounce;
  List<Json> _rows = [];
  String _query = '', _status = '', _error = '';
  String? _next;
  bool _loading = true;
  int _epoch = 0;
  int _days = 0;

  _Register get _spec => _directories[widget.path]!;
  bool get _filtered =>
      _query.isNotEmpty ||
      _status.isNotEmpty ||
      _days > 0 ||
      widget.window != null;
  String get _initialStatus =>
      _spec.states.contains(widget.initialStatus) ? widget.initialStatus! : '';

  @override
  void initState() {
    super.initState();
    _status = _initialStatus;
    _load();
  }

  @override
  void didUpdateWidget(AdminRecords old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path ||
        old.api != widget.api ||
        old.window != widget.window) {
      _reset(initial: true);
    } else if (old.initialStatus != widget.initialStatus) {
      _status = _initialStatus;
      _firstPage();
    } else if (old.version != widget.version) {
      _load();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _reset({bool initial = false}) {
    if (!initial && widget.window != null && widget.onWindowChanged != null) {
      widget.onWindowChanged!(null);
      return;
    }
    _debounce?.cancel();
    _input.clear();
    _query = '';
    _status = initial ? _initialStatus : '';
    _days = 0;
    _firstPage();
  }

  void _firstPage() {
    _history.removeRange(1, _history.length);
    _load();
  }

  String get _searchTerm {
    final dictionary = switch (widget.path) {
      'jobs' => _toolLabels,
      'audit' => _events,
      _ => const <String, String>{},
    };
    for (final entry in dictionary.entries) {
      if (entry.value == _query) return entry.key;
    }
    return _query;
  }

  Future<void> _load() async {
    final epoch = ++_epoch;
    setState(() {
      _loading = true;
      _error = '';
      _rows = [];
      _next = null;
    });
    try {
      final now = DateTime.now();
      final path = Uri(
        path: '/admin/${widget.path}',
        queryParameters: {
          'limit': '20',
          if (_query.isNotEmpty) 'search': _searchTerm,
          if (_status.isNotEmpty) 'status': _status,
          if (widget.window case final range?) ...{
            'from': range.start.toUtc().toIso8601String(),
            'to': range.end.toUtc().toIso8601String(),
          },
          if (_days > 0) ...{
            'from': DateTime(
              now.year,
              now.month,
              now.day - _days + 1,
            ).toUtc().toIso8601String(),
            'to': DateTime(
              now.year,
              now.month,
              now.day + 1,
            ).toUtc().toIso8601String(),
          },
          if (_history.last != null) 'cursor': _history.last!,
        },
      ).toString();
      final data = await widget.api.get(path);
      final rows = data is Map ? data['items'] : data;
      final results = (rows as List).map((r) => Json.from(r as Map)).toList();
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _rows = results;
        _next = data is Map ? data['nextCursor'] as String? : null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || epoch != _epoch) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _submitSearch() {
    _debounce?.cancel();
    if (_input.text.trim() == _query) return;
    _query = _input.text.trim();
    _firstPage();
  }

  Widget _filters(double width) {
    final searchHint = _spec.search;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (searchHint != null)
            SizedBox(
              width: math.min(330.0, math.max(0.0, width - 32)),
              child: TextField(
                controller: _input,
                maxLength: 160,
                textInputAction: TextInputAction.search,
                style: const TextStyle(fontSize: 13, color: _ink),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: searchHint,
                  prefixIcon: const Icon(Icons.search, size: 18),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  suffixIcon: ValueListenableBuilder(
                    valueListenable: _input,
                    builder: (context, value, child) => value.text.isEmpty
                        ? const SizedBox.shrink()
                        : IconButton(
                            tooltip: '清除搜索',
                            onPressed: () {
                              _input.clear();
                              _submitSearch();
                            },
                            icon: const Icon(Icons.close, size: 16),
                          ),
                  ),
                ),
                onChanged: (_) {
                  _debounce?.cancel();
                  _debounce = Timer(
                    const Duration(milliseconds: 350),
                    _submitSearch,
                  );
                },
                onSubmitted: (_) => _submitSearch(),
              ),
            ),
          if (widget.window case final range?)
            Text(
              "创建时间　${displayValue('createdAt', range.start.toIso8601String())} 至 ${displayValue('createdAt', range.end.toIso8601String())}",
              style: const TextStyle(fontSize: 13, color: _muted),
            ),
          if (_spec.states.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: '筛选状态',
              onSelected: (v) {
                if (widget.window != null && widget.onWindowChanged != null) {
                  widget.onWindowChanged!(v);
                } else {
                  _status = v;
                  _firstPage();
                }
              },
              itemBuilder: (_) => [
                for (final value in ['', ..._spec.states])
                  CheckedPopupMenuItem(
                    value: value,
                    checked: value == _status,
                    child: Text(
                      value.isEmpty ? '全部状态' : _statusText(widget.path, value),
                    ),
                  ),
              ],
              child: _FilterLabel(
                Icons.filter_list_rounded,
                _status.isEmpty ? '全部状态' : _statusText(widget.path, _status),
                _status.isNotEmpty,
              ),
            ),
          if (widget.path == 'audit')
            PopupMenuButton<int>(
              tooltip: '筛选发生时间',
              onSelected: (v) {
                _days = v;
                _firstPage();
              },
              itemBuilder: (_) => [
                for (final e in const {
                  0: '全部时间',
                  1: '今天',
                  7: '近 7 天',
                  30: '近 30 天',
                }.entries)
                  CheckedPopupMenuItem(
                    value: e.key,
                    checked: e.key == _days,
                    child: Text(e.value),
                  ),
              ],
              child: _FilterLabel(
                Icons.calendar_today_outlined,
                _days == 0
                    ? '全部时间'
                    : _days == 1
                    ? '今天'
                    : '近 $_days 天',
                _days > 0,
              ),
            ),
          if (_filtered)
            TextButton(onPressed: () => _reset(), child: const Text('重置筛选')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final fields = [
          _spec.fields.first,
          if (widget.path == 'users' &&
              _rows.any((r) => r.containsKey('agentCode')))
            const _Field('代理身份', 'agentIdentity', flex: 3),
          if (widget.path == 'users' &&
              _rows.any((r) => r.containsKey('availableUnits'))) ...const [
            _Field('可用积分', 'availableUnits'),
            _Field('预占积分', 'reservedUnits'),
          ],
          ..._spec.fields.skip(1),
        ];
        final compact =
            box.maxWidth <
            math.max(640, fields.length * 128) *
                MediaQuery.textScalerOf(context).scale(1);
        return DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _line),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: const Color(0xffe7f2ed),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(_spec.icon, size: 17, color: _teal),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _spec.title,
                        style: const TextStyle(
                          color: _ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_spec.search != null || _spec.states.isNotEmpty)
                _filters(box.maxWidth),
              if (!compact)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  color: _wash,
                  child: Row(
                    children: [
                      for (final f in fields)
                        Expanded(
                          flex: f.flex,
                          child: Text(
                            f.label,
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      const SizedBox(width: 22),
                    ],
                  ),
                )
              else
                const SizedBox(height: 4),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator.adaptive()),
                ),
              if (_error.isNotEmpty)
                _message(
                  Icons.cloud_off_outlined,
                  '台账加载失败',
                  details: _error,
                  action: TextButton(onPressed: _load, child: const Text('重试')),
                ),
              if (!_loading && _error.isEmpty && _rows.isEmpty)
                _message(
                  Icons.inbox_outlined,
                  _filtered ? '没有符合条件的记录' : '暂无记录',
                  action: _filtered
                      ? TextButton(
                          onPressed: () => _reset(),
                          child: const Text('清除筛选'),
                        )
                      : null,
                ),
              for (final row in _rows)
                _RecordRow(
                  fields: fields,
                  path: widget.path,
                  row: row,
                  compact: compact,
                  onTap:
                      widget.onTap != null &&
                          (widget.canSelect?.call(row) ?? true)
                      ? () => widget.onTap!(row)
                      : null,
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 10, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _loading
                            ? '读取中…'
                            : _error.isNotEmpty
                            ? '第 ${_history.length} 页'
                            : '第 ${_history.length} 页  ·  本页 ${_rows.length} 条',
                        style: const TextStyle(color: _muted, fontSize: 12),
                      ),
                    ),
                    IconButton(
                      tooltip: '上一页',
                      icon: const Icon(Icons.chevron_left_rounded),
                      onPressed: !_loading && _history.length > 1
                          ? () {
                              _history.removeLast();
                              _load();
                            }
                          : null,
                    ),
                    IconButton(
                      tooltip: '下一页',
                      icon: const Icon(Icons.chevron_right_rounded),
                      onPressed: !_loading && _next != null
                          ? () {
                              _history.add(_next);
                              _load();
                            }
                          : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _message(
    IconData icon,
    String title, {
    String? details,
    Widget? action,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
    child: Column(
      children: [
        Icon(icon, color: _muted),
        const SizedBox(height: 8),
        Text(
          title,
          style: const TextStyle(color: _ink, fontWeight: FontWeight.w600),
        ),
        if (details != null)
          SelectableText(
            details,
            style: const TextStyle(color: _muted, fontSize: 12),
          ),
        if (action != null) action,
      ],
    ),
  );
}

class _FilterLabel extends StatelessWidget {
  const _FilterLabel(this.icon, this.text, this.selected);
  final IconData icon;
  final String text;
  final bool selected;
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 40),
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: selected ? const Color(0xffedf7f2) : Colors.white,
      border: Border.all(color: selected ? _teal : _line),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: _muted),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(fontSize: 13, color: _ink)),
        const Icon(Icons.arrow_drop_down, size: 18, color: _muted),
      ],
    ),
  );
}

class _RecordRow extends StatelessWidget {
  const _RecordRow({
    required this.fields,
    required this.path,
    required this.row,
    required this.compact,
    this.onTap,
  });
  final List<_Field> fields;
  final String path;
  final Json row;
  final bool compact;
  final VoidCallback? onTap;

  Widget _cell(_Field field, {bool primary = false}) {
    final value = _value(row, field.key, path);
    if (field.key == 'status' ||
        field.key == 'current' && row['current'] == true)
      return Align(
        alignment: Alignment.centerLeft,
        child: _StateChip(
          value,
          field.key == 'current' ? 'active' : row['status']?.toString() ?? '',
        ),
      );
    final secondary = field.sub == null ? '' : _value(row, field.sub!, path);
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value.isEmpty ? '—' : value,
          maxLines: field.key == 'agentIdentity' ? null : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            color: _ink,
            fontWeight: primary ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        if (secondary.isNotEmpty && secondary != '—' && secondary != value)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              secondary,
              maxLines: path == 'users' ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: _muted),
            ),
          ),
      ],
    );
    if (field.key != 'identity') return info;
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xffeaf2ef),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            value.characters.first.toUpperCase(),
            maxLines: 1,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: _teal,
            ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(child: info),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final rowButton = onTap != null
        ? const Icon(Icons.chevron_right, size: 18, color: _muted)
        : const SizedBox(width: 18);
    Widget contents;
    if (compact) {
      contents = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _cell(fields.first, primary: true)),
              if (fields.any((f) => f.key == 'status')) _cell(_state),
              rowButton,
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, box) {
              final two =
                  box.maxWidth >
                  285 * MediaQuery.textScalerOf(context).scale(1);
              final width = two ? (box.maxWidth - 12) / 2 : box.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  for (final f in fields.skip(1))
                    if (f.key != 'status')
                      SizedBox(
                        width: width,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              f.label,
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 11,
                              ),
                            ),
                            _cell(f),
                          ],
                        ),
                      ),
                ],
              );
            },
          ),
        ],
      );
    } else {
      contents = Row(
        children: [
          for (final f in fields)
            Expanded(
              flex: f.flex,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: _cell(f, primary: f == fields.first),
              ),
            ),
          SizedBox(width: 22, child: rowButton),
        ],
      );
    }
    final record = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        hoverColor: const Color(0xfff2f8f5),
        child: Container(
          decoration: compact
              ? null
              : const BoxDecoration(
                  border: Border(bottom: BorderSide(color: _line)),
                ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: contents,
        ),
      ),
    );
    return compact
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: StudioListRow(child: record),
          )
        : record;
  }
}

class _StateChip extends StatelessWidget {
  const _StateChip(this.text, this.status);
  final String text, status;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (status) {
      'published' ||
      'paid' ||
      'succeeded' ||
      'resolved' ||
      'active' => (const Color(0xffe4f4eb), _teal),
      'failed' ||
      'reconciliation_required' ||
      'uncertain' ||
      'delivery_uncertain' => (
        const Color(0xffffede8),
        const Color(0xff993f2b),
      ),
      'pending' ||
      'delivery_review' ||
      'partial' ||
      'refund_pending' ||
      'reserved' => (const Color(0xfffff3d9), const Color(0xff785615)),
      'running' ||
      'processing' ||
      'queued' ||
      'delivering' ||
      'dispatching' => (const Color(0xffeaf1fd), const Color(0xff305c94)),
      _ => (_wash, _muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}
