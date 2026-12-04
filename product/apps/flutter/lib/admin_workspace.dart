part of 'admin.dart';

const _navigationGroups = <String, List<String>>{
  '运营工作区': ['overview', 'users', 'jobs', 'support', 'effective-rules'],
  '商品与计费': ['prices', 'packages', 'recharge-rules'],
  '资金管理': ['orders', 'delivery-reconciliations', 'affiliates'],
  '集成与安全': ['providers', 'payments', 'audit', 'operators', 'settings'],
};

const _pageNotes = {
  'effective-rules': '查询当前生效值、适用范围和配置来源。',
  'overview': '查看平台规模、近期任务和需要人工核对的业务。',
  'support': '查看用户留言与客服回复。',
  'users': '查找用户，查看积分流水，处理账户状态与登录会话。',
  'jobs': '按任务编号、工具或用户查找任务，检查执行和交付明细。',
  'prices': '管理前端工具入口，查看各项操作的积分单价，并发布新定价。',
  'packages': '管理固定金额的积分商品、到账积分和上架状态。',
  'recharge-rules': '维护自定义充值的金额区间、步长和积分兑换比例。',
  'orders': '从订单追踪到退款和支付核对，按业务状态处理交易。',
  'delivery-reconciliations': '根据交付证据核对异常任务，决定结算或释放预占积分。',
  'affiliates': '查看各平台推广效果，审核代理申请，核对客户归属与佣金。',
  'providers': '管理模型接入、识别与生图的路由顺序，以及各渠道的接单状态。',
  'payments': '管理微信支付与支付宝商户，核对收款版本与回调地址。',
  'audit': '按操作人、资源或操作原因检索管理记录。',
  'operators': '邀请管理员，维护每个账号的操作权限和启用状态。',
  'settings': '管理当前账号的身份验证，以及平台级运行设置。',
};

extension _Workspace on _AdminState {
  Widget workspace() {
    final tools = toolsForArea();
    final desktop = MediaQuery.sizeOf(context).width >= 980;
    final group = _navigationGroups.entries
        .firstWhere((g) => g.value.contains(area))
        .key;
    final gutter = MediaQuery.sizeOf(context).width < 650 ? 16.0 : 28.0;
    final title = area == 'overview' ? '运营概览' : _areas[area]!.$1;
    final nav = _ConsoleNav(
      area: area,
      admin: admin!,
      canOpenArea: canOpenArea,
      busy: busy,
      onSelect: (key) {
        if (!desktop) Navigator.of(context).pop();
        navigate(key);
      },
      logout: () => run(logout),
    );
    return Scaffold(
      backgroundColor: consoleCanvas,
      drawer: desktop
          ? null
          : Drawer(
              backgroundColor: consoleNav,
              child: SafeArea(child: nav),
            ),
      body: SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (desktop) SizedBox(width: 220, child: nav),
            Expanded(
              child: Column(
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: desktop ? gutter : 8,
                    ),
                    constraints: const BoxConstraints(minHeight: 54),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(bottom: BorderSide(color: consoleLine)),
                    ),
                    child: Row(
                      children: [
                        if (!desktop)
                          Builder(
                            builder: (ctx) => IconButton(
                              tooltip: '管理导航',
                              onPressed: () => Scaffold.of(ctx).openDrawer(),
                              icon: const Icon(Icons.menu_rounded),
                            ),
                          ),
                        if (desktop)
                          const Icon(
                            Icons.space_dashboard_outlined,
                            size: 17,
                            color: consoleMuted,
                          ),
                        const SizedBox(width: 8),
                        const Text(
                          '控制台',
                          style: TextStyle(color: consoleMuted, fontSize: 13),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(
                            Icons.chevron_right,
                            size: 16,
                            color: consoleMuted,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            group,
                            style: const TextStyle(
                              color: consoleInk,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '刷新',
                          onPressed: busy ? null : refresh,
                          icon: const Icon(
                            Icons.refresh_rounded,
                            size: 19,
                            color: consoleMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      key: ValueKey(area),
                      padding: EdgeInsets.fromLTRB(
                        gutter,
                        desktop ? 27 : 16,
                        gutter,
                        36,
                      ),
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: desktop ? 30 : 25,
                            height: 1.2,
                            fontWeight: FontWeight.w800,
                            color: consoleInk,
                            letterSpacing: -0.7,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          _pageNotes[area]!,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            color: consoleMuted,
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (error.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.all(14),
                            margin: const EdgeInsets.only(bottom: 12),
                            color: Theme.of(context).colorScheme.errorContainer,
                            child: SelectableText(error),
                          ),
                        if (pending.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: pendingPanel(),
                          ),
                        if (area == 'overview')
                          AdminOverview(
                            api: api,
                            version: version,
                            has: has,
                            navigate: navigate,
                          )
                        else if (area == 'support')
                          AdminSupportPage(
                            api: api,
                            version: version,
                            canReply:
                                has('support.manage') || has('admins.manage'),
                            canConfigure: has('admins.manage'),
                            contactSelected: supportContact,
                            openRecord: (type, id) async {
                              final area = type == 'order' ? 'orders' : 'jobs';
                              if (!canOpenArea(area)) return false;
                              final data = await api.get(
                                '/admin/$area?search=$id&limit=1',
                              );
                              final rows = (data['items'] as List).cast<Json>();
                              if (rows.isEmpty || rows.first['id'] != id)
                                return false;
                              if (mounted) await detail(area, rows.first);
                              return true;
                            },
                            selectContact: (contact) =>
                                navigate('support', contact ? 'contact' : null),
                          )
                        else if (area == 'effective-rules')
                          AdminEffectiveRules(
                            api: api,
                            version: version,
                            open: (path) {
                              final parts = path.split('/');
                              navigate(
                                parts.first,
                                parts.length > 1 ? parts.last : null,
                              );
                            },
                          )
                        else if (area == 'settings')
                          ...settings()
                        else if (area == 'affiliates')
                          ...promotionPages(tools)
                        else if (area == 'prices')
                          _ToolCatalog(
                            api: api,
                            version: version,
                            canEdit: has('prices.publish'),
                            history: records('prices'),
                            write: (path, body) async {
                              await mutate(path, body);
                            },
                          )
                        else if (area == 'providers')
                          providerWorkspace()
                        else ...[
                          if (area == 'orders')
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: _OrderTabs(
                                tab: orderTab,
                                select: (tab) => navigate('orders', tab),
                              ),
                            ),
                          if (area != 'orders' && tools.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: _ActionBar(children: tools),
                            ),
                          records(area == 'orders' ? orderTab : area),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final width =
          (size.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 320
                  ? size.maxWidth
                  : 156.0)
              .clamp(0.0, size.maxWidth);
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final button in children)
            SizedBox(
              width: width,
              height:
                  44 +
                  16 *
                      (MediaQuery.textScalerOf(context).scale(1) - 1).clamp(
                        0,
                        3,
                      ),
              child: button,
            ),
        ],
      );
    },
  );
}

class _OrderTabs extends StatelessWidget {
  const _OrderTabs({required this.tab, required this.select});
  final String tab;
  final ValueChanged<String> select;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final e in const {
          'orders': '全部订单',
          'refunds': '退款记录',
          'payment-reconciliations': '支付核对',
        }.entries)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Semantics(
              selected: tab == e.key,
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: tab == e.key ? consoleGreen : Colors.white,
                  foregroundColor: tab == e.key ? Colors.white : consoleInk,
                  minimumSize: const Size(90, 42),
                ),
                onPressed: () => select(e.key),
                child: Text(e.value),
              ),
            ),
          ),
      ],
    ),
  );
}

class _ConsoleNav extends StatelessWidget {
  const _ConsoleNav({
    required this.area,
    required this.admin,
    required this.canOpenArea,
    required this.onSelect,
    required this.logout,
    required this.busy,
  });
  final String area;
  final Json admin;
  final bool Function(String) canOpenArea;
  final ValueChanged<String> onSelect;
  final VoidCallback logout;
  final bool busy;
  @override
  Widget build(BuildContext context) => Material(
    color: consoleNav,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(17, 19, 12, 19),
          child: ConsoleBrand(dark: true),
        ),
        const Divider(color: Color(0xff325047)),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
            children: [
              for (final group in _navigationGroups.entries)
                if (group.value.any(canOpenArea)) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 17, 4, 6),
                    child: Text(
                      group.key,
                      style: const TextStyle(
                        color: Color(0xffa4bfb2),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: .5,
                      ),
                    ),
                  ),
                  for (final key in group.value)
                    if (canOpenArea(key))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Semantics(
                          selected: key == area,
                          button: true,
                          child: Material(
                            color: key == area
                                ? const Color(0xffd1f5df)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(7),
                              onTap: busy ? null : () => onSelect(key),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 37,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      _areas[key]!.$2,
                                      size: 18,
                                      color: key == area
                                          ? consoleNav
                                          : const Color(0xffc6dcd2),
                                    ),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Text(
                                        _areas[key]!.$1,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: key == area
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: key == area
                                              ? consoleNav
                                              : Colors.white,
                                        ),
                                      ),
                                    ),
                                    if (key == area)
                                      const Icon(
                                        Icons.chevron_right,
                                        size: 16,
                                        color: consoleGreen,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
            ],
          ),
        ),
        const Divider(color: Color(0xff325047)),
        InkWell(
          onTap: busy ? null : logout,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 12, 12, 12),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 17,
                  backgroundColor: Color(0xff31554a),
                  child: Icon(
                    Icons.person_outline,
                    size: 19,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        admin['email']?.toString() ?? '管理员',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Text(
                        '退出登录',
                        style: TextStyle(
                          color: Color(0xffc4dacf),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.logout_rounded,
                  size: 16,
                  color: Color(0xffb6d3c4),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _ConsoleLoginFrame extends StatelessWidget {
  const _ConsoleLoginFrame({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: consoleCanvas,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ConsolePanel(
              padding: const EdgeInsets.all(28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const ConsoleBrand(),
                  const SizedBox(height: 28),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 24,
                      color: consoleInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 20),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

const _permissionNames = {
  '*': '全部管理权限',
  'users.read': '用户与任务查看',
  'audit.read': '审计日志查看',
  'support.manage': '客服留言处理',
  'billing.read': '财务查看',
  'billing.adjust': '财务处理',
  'users.sessions.revoke': '账户安全管理',
  'providers.manage': '集成管理',
  'admins.manage': '管理员与平台设置',
  'prompts.read': '提示词查看（旧版）',
  'prompts.publish': '提示词发布（旧版）',
  'prices.publish': '定价发布',
};

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup(this.title, this.items, this.busy, this.run);
  final String title;
  final List<(String, String, IconData, Future<void> Function())> items;
  final bool busy;
  final Future<void> Function(Future<void> Function()) run;
  @override
  Widget build(BuildContext context) => ConsolePanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        for (final item in items)
          StudioListRow(
            child: ListTile(
              leading: Icon(item.$3, color: consoleGreen),
              title: Text(item.$1),
              subtitle: Text(item.$2),
              trailing: const Icon(Icons.chevron_right, size: 18),
              onTap: busy ? null : () => run(item.$4),
            ),
          ),
      ],
    ),
  );
}
