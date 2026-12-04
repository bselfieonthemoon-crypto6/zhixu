part of 'admin.dart';

extension _Promotion on _AdminState {
  Future<void> prepareSettlement(Json agent) => formAction(
    '创建结算单',
    '/affiliates/${agent['id']}/settlements',
    [const InputSpec('amount', '结算金额（元）', numeric: true), _reason],
    financial: true,
    body: (values) => {
      'amountFen': toUnits(values['amount']!),
      'reason': values['reason'],
    },
    note:
        '代理 ${agent['code']} · 可结算 ¥${hundredths(agent['availablePayoutFen'])}。'
        '建单后预留这笔佣金，请由建单人完成线下转账。',
  );

  Future<void> viewSettlements(Json agent) async {
    final path = '/affiliates/${agent['id']}/settlements';
    final selected = await showDialog<Json>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('结算单'),
        content: SizedBox(
          width: 530,
          child: SingleChildScrollView(
            child: ApiRecords(
              api: api,
              path: '/admin$path',
              title: '结算单',
              rowSummary: settlementSummary,
              onTap: (row) => Navigator.pop(dialog, row),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    final details = settlementDetails(selected);
    if (!has('billing.adjust') || selected['status'] != 'pending') {
      await recordDialog(context, '结算单详情', details);
      return;
    }
    final balance = BigInt.tryParse(selected['currentBalanceFen'].toString());
    final amount = BigInt.parse(selected['amountFen'].toString());
    final decision = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('待打款结算单'),
        content: SizedBox(
          width: 510,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                RecordDetails(details),
                if (balance != null && balance < amount)
                  const Text('佣金余额已低于结算金额。尚未转账请取消后重新建单，已转账请按银行流水确认。')
                else
                  const Text('转账前请核对收款人。已完成转账的结算单，请按银行流水确认。'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('关闭'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, 'cancelled'),
            child: const Text('取消结算单'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, 'paid'),
            child: const Text('确认已打款'),
          ),
        ],
      ),
    );
    if (decision == null || !mounted) return;
    final paid = decision == 'paid';
    await formAction(
      paid ? '确认已打款' : '取消结算单',
      '$path/${selected['id']}/resolve',
      [
        if (paid) ...[
          const InputSpec('amount', '实际转账金额（元）', numeric: true),
          const InputSpec('reference', '实际打款流水号', minLength: 4),
        ],
        _reason,
      ],
      financial: true,
      body: (values) => {
        'decision': decision,
        if (paid) ...{
          'amountFen': toUnits(values['amount']!),
          'reference': values['reference'],
        },
        'reason': values['reason'],
      },
      note: paid
          ? '请输入结算金额 ¥${hundredths(selected['amountFen'])} 对应的转账流水。'
          : '请确认尚未转账或银行已确认转账失败。取消后释放预留金额。',
    );
  }

  List<Widget> promotionPages(List<Widget> tools) => [
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final e in const {
          'overview': '推广概况',
          'agents': '代理台账',
          'applications': '招募审核',
        }.entries)
          Semantics(
            selected: promotionTab == e.key,
            child: TextButton(
              style: TextButton.styleFrom(
                backgroundColor: promotionTab == e.key
                    ? consoleGreen
                    : Colors.white,
                foregroundColor: promotionTab == e.key
                    ? Colors.white
                    : consoleInk,
                minimumSize: const Size(98, 42),
              ),
              onPressed: busy ? null : () => navigate('affiliates', e.key),
              child: Text(e.value),
            ),
          ),
      ],
    ),
    const SizedBox(height: 14),
    if (promotionTab == 'agents') ...[
      if (tools.isNotEmpty) ...[
        _ActionBar(children: tools),
        const SizedBox(height: 14),
      ],
      records('affiliates'),
    ] else if (promotionTab == 'applications') ...[
      _ActionBar(
        children: [action('招募代理链接', () => shareAgent(null, recruit: true))],
      ),
      const SizedBox(height: 14),
      records('affiliates/applications'),
    ] else
      _PromotionOverview(
        api: api,
        version: version,
        configure: has('admins.manage')
            ? (site) => run(() => setPromotionSite(site))
            : null,
        editRate: has('prices.publish') ? () => run(defaultCommission) : null,
        canAct: !busy,
        go: (tab) => navigate('affiliates', tab),
      ),
  ];

  Future<void> setPromotionSite(String? current) => formAction(
    '保存推广官网',
    '/affiliates/promotion-site',
    [
      InputSpec('publicSiteUrl', '前端官网地址（HTTPS）', initial: current ?? ''),
      _reason,
    ],
    note: '填写访客可以注册的公网前端地址。老板和代理之后生成的推广链接将使用此地址。',
    body: (v) => {
      'publicSiteUrl': v['publicSiteUrl']!.trim(),
      'expectedPublicSiteUrl': current,
      'reason': v['reason'],
    },
  );

  Future<void> shareAgent(String? code, {bool recruit = false}) async {
    final report = await api.get('/admin/affiliates/promotion?days=30');
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(recruit ? '招募代理链接' : '代理推广链接'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: _PromotionLinkPanel(
              site: report['publicSiteUrl'],
              code: code,
              recruit: recruit,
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
  }

  Future<void> createAgent(Json? user) async {
    final input = await collectFields(
      context,
      user == null ? '开通代理' : '设为代理',
      [
        if (user == null) const InputSpec('email', '已注册账号邮箱'),
        if (has('prices.publish'))
          const InputSpec('rate', '自定义佣金比例 %（选填）', optional: true),
        _reason,
      ],
      note: user == null
          ? '每个账号拥有唯一代理 ID，佣金比例留空时跟随系统默认设置。'
          : '为 ${adminAccountIdentifier(user)} 分配唯一代理 ID，开通后即可在个人设置获取推广链接。',
      submit: '确认开通',
    );
    if (input == null || !mounted) return;
    final rate = input['rate']?.trim() ?? '';
    final bps = rate.isEmpty ? null : int.tryParse(toUnits(rate));
    if (bps != null && (bps < 0 || bps > 10000))
      throw const FormatException('佣金比例须在 0% 到 100% 之间');
    final profile = await mutate('/affiliates', {
      if (user == null) 'email': input['email'] else 'userId': user['id'],
      'rateBps': bps,
      'reason': input['reason'],
    }, financial: true);
    if (mounted && profile is Map && profile['code'] != null) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('代理已开通'),
          content: SelectableText(
            '${user == null ? input['email'] : adminAccountIdentifier(user)}\n代理 ID　${profile['code']}',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('完成'),
            ),
          ],
        ),
      );
    }
  }
}

class _PromotionLinkPanel extends StatefulWidget {
  const _PromotionLinkPanel({
    required this.site,
    this.code,
    this.recruit = false,
    this.choosePurpose = false,
  });
  final bool recruit, choosePurpose;
  final String? site, code;
  @override
  State<_PromotionLinkPanel> createState() => _PromotionLinkPanelState();
}

class _PromotionLinkPanelState extends State<_PromotionLinkPanel> {
  String source = 'direct';
  late bool recruit = widget.recruit;
  @override
  Widget build(BuildContext context) {
    final preview = widget.site == null || widget.site!.isEmpty;
    final base = promotionLink(
      preview ? 'http://127.0.0.1:4181' : widget.site,
      code: widget.code,
      source: source,
    );
    final link = recruit ? base?.replace(fragment: 'account/promotion') : base;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.choosePurpose) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final choice in const [(false, '推广获客'), (true, '招募代理')])
                ChoiceChip(
                  label: Text(choice.$2),
                  selected: recruit == choice.$1,
                  onSelected: (_) => setState(() => recruit = choice.$1),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        if (widget.code != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SelectableText('代理 ID　${widget.code}'),
          ),
        DropdownButtonFormField<String>(
          initialValue: source,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '投放平台'),
          items: [
            for (final e in promotionChannels.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) {
            if (v != null) setState(() => source = v);
          },
        ),
        const SizedBox(height: 12),
        if (link != null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: consoleCanvas,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(link.toString()),
          ),
        const SizedBox(height: 8),
        Text(
          preview
              ? '当前为本机预览。配置公网官网后即可对外投放。'
              : recruit
              ? '对方登录或注册后可填写代理申请，提交后由后台审核。'
              : widget.code == null
              ? '通过此链接注册的用户计入老板自营渠道。'
              : '新用户注册时会带上此代理 ID 和平台来源。',
          style: const TextStyle(fontSize: 13, color: consoleMuted),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: link == null
                ? null
                : () async {
                    try {
                      await Clipboard.setData(
                        ClipboardData(text: link.toString()),
                      );
                      if (context.mounted)
                        announce(context, preview ? '本机预览链接已复制' : '推广链接已复制');
                    } catch (_) {
                      if (context.mounted) announce(context, '请选中上方链接并手动复制');
                    }
                  },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: Text(
              preview
                  ? '复制本机预览链接'
                  : recruit
                  ? '复制招募链接'
                  : '复制推广链接',
            ),
          ),
        ),
      ],
    );
  }
}

class _PromotionOverview extends StatefulWidget {
  const _PromotionOverview({
    required this.api,
    required this.version,
    required this.configure,
    required this.editRate,
    required this.canAct,
    required this.go,
  });
  final StudioApi api;
  final int version;
  final bool canAct;
  final VoidCallback? editRate;
  final void Function(String? site)? configure;
  final ValueChanged<String> go;
  @override
  State<_PromotionOverview> createState() => _PromotionOverviewState();
}

class _PromotionOverviewState extends State<_PromotionOverview> {
  int days = 30;
  late Future<dynamic> report;
  Future<dynamic> load() =>
      widget.api.get('/admin/affiliates/promotion?days=$days');
  @override
  void initState() {
    super.initState();
    report = load();
  }

  @override
  void didUpdateWidget(_PromotionOverview old) {
    super.didUpdateWidget(old);
    if (widget.version != old.version || widget.api != old.api) report = load();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: report,
    builder: (c, s) {
      if (s.connectionState != ConnectionState.done)
        return const Center(child: CircularProgressIndicator.adaptive());
      if (s.hasError)
        return ConsolePanel(
          child: Column(
            children: [
              Text('推广数据加载失败：${s.error}'),
              TextButton(
                onPressed: () => setState(() {
                  report = load();
                }),
                child: const Text('重新加载'),
              ),
            ],
          ),
        );
      final data = Json.from(s.data as Map);
      final channels = (data['channels'] as List? ?? []).cast<Json>();
      final pending = channels.fold<int>(
        0,
        (sum, r) => sum + (int.tryParse('${r['unconfirmedOrders']}') ?? 0),
      );
      final site = data['publicSiteUrl'] as String?;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsolePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '代理经营总览',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final (label, key, tab, icon) in const [
                      ('代理总数', 'agents', 'agents', Icons.groups_outlined),
                      (
                        '待审核申请',
                        'pendingApplications',
                        'applications',
                        Icons.how_to_reg_outlined,
                      ),
                    ])
                      OutlinedButton.icon(
                        onPressed: widget.canAct ? () => widget.go(tab) : null,
                        icon: Icon(icon, size: 17),
                        label: Text('$label　${data[key] ?? '—'}　›'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 18,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('可结算佣金　¥${hundredths(data['outstandingFen'])}'),
                    if (data['reservedPayoutFen'] != null)
                      Text('待打款　¥${hundredths(data['reservedPayoutFen'])}'),
                    Text('累计已打款　¥${hundredths(data['paidOutFen'])}'),
                    Text('默认佣金比例　${hundredths(data['defaultRateBps'])}%'),
                    if (widget.editRate != null)
                      TextButton(
                        onPressed: widget.canAct ? widget.editRate : null,
                        child: const Text('调整默认比例'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ConsolePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '渠道推广效果',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    PopupMenuButton<int>(
                      tooltip: '选择注册周期',
                      initialValue: days,
                      onSelected: (v) => setState(() {
                        days = v;
                        report = load();
                      }),
                      itemBuilder: (_) => [
                        for (final d in [7, 30, 90, 0])
                          CheckedPopupMenuItem(
                            value: d,
                            checked: d == days,
                            child: Text(d == 0 ? '全部时间' : '近 $d 天'),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(days == 0 ? '全部时间 ▾' : '近 $days 天 ▾'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  '按注册日期归组，付费人数为有确认实付的客户，净实收为其累计确认实付扣除退款。',
                  style: TextStyle(color: consoleMuted, fontSize: 13),
                ),
                const SizedBox(height: 14),
                if (channels.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('此周期暂无注册记录。'),
                  )
                else
                  LayoutBuilder(
                    builder: (c, size) {
                      if (size.maxWidth / MediaQuery.textScalerOf(c).scale(1) <
                          530)
                        return Column(
                          children: [
                            for (final a in channels)
                              StudioListRow(
                                child: ListTile(
                                  title: Text(
                                    '${_sourceName(a)} · ${_origin(a)}',
                                  ),
                                  subtitle: Text(
                                    '注册 ${a['registrations']}　付费 ${a['payingUsers']}\n净实收 ¥${hundredths(a['netPaidFen'])}',
                                  ),
                                ),
                              ),
                          ],
                        );
                      return Table(
                        defaultVerticalAlignment:
                            TableCellVerticalAlignment.middle,
                        children: [
                          TableRow(
                            decoration: const BoxDecoration(
                              color: consoleCanvas,
                            ),
                            children: [
                              for (final label in const [
                                '投放平台',
                                '推广方',
                                '注册人数',
                                '付费人数',
                                '净实收',
                              ])
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                    horizontal: 6,
                                  ),
                                  child: Text(
                                    label,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: consoleMuted,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          for (final a in channels)
                            TableRow(
                              decoration: const BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(color: consoleLine),
                                ),
                              ),
                              children: [
                                for (final value in [
                                  _sourceName(a),
                                  _origin(a),
                                  a['registrations'],
                                  a['payingUsers'],
                                  '¥${hundredths(a['netPaidFen'])}',
                                ])
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 10,
                                    ),
                                    child: Text('$value'),
                                  ),
                              ],
                            ),
                        ],
                      );
                    },
                  ),
                if (pending > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text('$pending 笔订单实付待确认，暂未计入付费人数和净实收。'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ConsolePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: StudioStyle.itemGap,
                  children: [
                    const Text(
                      '老板自营推广链接',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (widget.configure != null)
                      TextButton.icon(
                        onPressed: widget.canAct
                            ? () => widget.configure!(site)
                            : null,
                        icon: const Icon(Icons.language, size: 16),
                        label: const Text('设置推广官网'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _PromotionLinkPanel(site: site, choosePurpose: true),
              ],
            ),
          ),
        ],
      );
    },
  );
  String _sourceName(Json r) => promotionChannels[r['source']] ?? '来源未标记';
  String _origin(Json r) =>
      const {
        'agent': '代理推广',
        'owner': '老板自营',
        'organic': '来源未标记',
      }[r['origin']] ??
      '来源未标记';
}
