import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'account_controls.dart' show hundredths, recordDialog, announce;
import 'account.dart' show showPaymentOrder;
import 'customer_support.dart' show openSupportReply;
import 'record_pager.dart';
import 'studio_api.dart';
import 'studio_theme.dart';
import 'tasks_page.dart'
    show
        TaskDetailPage,
        TaskWorkspaceAction,
        taskToolName,
        shortTaskDate,
        taskStates;

class PersonalCenter extends StatefulWidget {
  const PersonalCenter({
    super.key,
    required this.api,
    required this.onResources,
    required this.onBilling,
    required this.onTasks,
    required this.onSettings,
    required this.onPromotion,
    required this.onSupport,
    required this.onSignIn,
    required this.openWorkspace,
    required this.onContinue,
  });

  final StudioApi api;
  final TaskWorkspaceAction openWorkspace;
  final ValueChanged<PickedFileData> onContinue;
  final VoidCallback onResources,
      onBilling,
      onTasks,
      onSettings,
      onSignIn,
      onPromotion,
      onSupport;

  @override
  State<PersonalCenter> createState() => _PersonalCenterState();
}

class _PersonalCenterState extends State<PersonalCenter> {
  late Future<dynamic>? profile;
  late Future<dynamic>? wallet, recentJobs, attention;
  bool expandedAttention = false;
  int attentionPage = 1;
  String? opening;

  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    profile = widget.api.signedIn ? widget.api.get('/me') : null;
    attention = widget.api.signedIn ? fetchAttention() : null;
    wallet = widget.api.signedIn ? widget.api.get('/wallet') : null;
    recentJobs = widget.api.signedIn ? fetchRecentJobs() : null;
  }

  Future<dynamic> fetchRecentJobs() => widget.api.get('/task-center?limit=3');

  Future<void> openTask(Map<String, dynamic> task) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TaskDetailPage(
          api: widget.api,
          item: task,
          resolveDraft: true,
          onContinue: widget.onContinue,
          openWorkspace: widget.openWorkspace,
        ),
      ),
    );
    if (mounted && widget.api.signedIn) {
      setState(() {
        recentJobs = fetchRecentJobs();
      });
    }
  }

  Future<dynamic> fetchAttention() => widget.api.get(
    '/account/attention?limit=${expandedAttention ? recordPageSize : 3}&page=$attentionPage',
  );

  void viewAttention(int page, {required bool expanded}) {
    setState(() {
      expandedAttention = expanded;
      attentionPage = page;
      attention = fetchAttention();
    });
  }

  void refreshAttention() => setState(() {
    attention = fetchAttention();
  });

  Future<void> openAttention(Map<String, dynamic> row) async {
    if (opening != null) return;
    final id = row['id'] as String;
    setState(() => opening = id);
    try {
      switch (row['kind']) {
        case 'reply':
          await openSupportReply(context, widget.api, id);
        case 'order':
          final order = await widget.api.get('/orders/$id');
          if (mounted) await showPaymentOrder(context, widget.api, order);
        case 'refund':
        case 'refundUpdate':
          final refund = row['kind'] == 'refundUpdate'
              ? await widget.api.post('/account/refunds/$id/read', {})
              : await widget.api.get('/account/refunds/$id');
          if (mounted) await recordDialog(context, '退款详情', refund);
        case 'job':
          final job = await widget.api.get('/jobs/$id');
          if (mounted) await openTask(job);
      }
    } catch (e) {
      if (mounted) announce(context, e.toString());
    } finally {
      if (mounted) {
        opening = null;
        refreshAttention();
      }
    }
  }

  Widget attentionPanel() => FutureBuilder<dynamic>(
    future: attention,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return TextButton(
          onPressed: refreshAttention,
          child: const Text('待办事项加载失败，重试'),
        );
      final rows = (snapshot.data?['items'] as List? ?? [])
          .cast<Map<String, dynamic>>();
      if (rows.isEmpty) return const SizedBox.shrink();
      final total = snapshot.data['total'] as int;
      final page = snapshot.data['page'] as int;
      final loading =
          snapshot.connectionState == ConnectionState.waiting ||
          opening != null;
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: StudioPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('待办事项（$total）', style: StudioStyle.sectionTitle(context)),
              for (final row in rows.take(
                expandedAttention ? recordPageSize : 3,
              ))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(row['kind'] == 'reply' ? '客服未读回复' : row['label']),
                  subtitle: Text(
                    row['kind'] == 'reply' ? row['label'] : row['id'],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: loading ? null : () => openAttention(row),
                ),
              if (expandedAttention)
                RecordPager(
                  page: page - 1,
                  hasNext: snapshot.data['hasNext'] == true,
                  busy: loading,
                  onPrevious: () => viewAttention(page - 1, expanded: true),
                  onNext: () => viewAttention(page + 1, expanded: true),
                ),
              if (expandedAttention || total > 3)
                TextButton(
                  onPressed: loading
                      ? null
                      : () => viewAttention(1, expanded: !expandedAttention),
                  child: Text(expandedAttention ? '收起' : '查看全部待办'),
                ),
            ],
          ),
        ),
      );
    },
  );

  Widget recentTasks() => FutureBuilder<dynamic>(
    future: recentJobs,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TextButton.icon(
          onPressed: () => setState(() => recentJobs = fetchRecentJobs()),
          icon: const Icon(Icons.refresh),
          label: const Text('最近任务加载失败，重试'),
        );
      }
      final tasks = (snapshot.data?['items'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .take(3)
          .toList();
      if (tasks.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('最近任务', style: StudioStyle.sectionTitle(context)),
            const SizedBox(height: 8),
            for (final task in tasks)
              StudioListRow(
                child: ListTile(
                  title: Text(taskToolName(task)),
                  subtitle: Text(
                    [
                          taskStates[task['status']] ?? task['status'],
                          shortTaskDate(task['createdAt']),
                        ]
                        .whereType<String>()
                        .where((part) => part.isNotEmpty)
                        .join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right, size: 18),
                  onTap: () => openTask(task),
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget service(
    String title,
    String subtitle,
    String iconName,
    VoidCallback action,
  ) => StudioPanel(
    padding: EdgeInsets.zero,
    child: InkWell(
      onTap: action,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            SvgPicture.asset(
              'assets/icons/account/$iconName.svg',
              width: 44,
              height: 44,
              excludeFromSemantics: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: StudioStyle.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, size: 18, color: StudioStyle.muted),
          ],
        ),
      ),
    ),
  );

  Widget identity() => FutureBuilder<dynamic>(
    future: profile,
    builder: (context, snap) {
      final data = snap.data as Map?;
      final phone = data?['phone']?.toString() ?? '';
      final name = data?['name']?.toString().trim() ?? '';
      final userNumber = data?['userNumber'] as String?;
      final signed = widget.api.signedIn;
      final label = !signed
          ? '访客'
          : name.isNotEmpty
          ? name
          : phone.isNotEmpty
          ? phone
          : data != null
          ? '我的账户'
          : snap.hasError
          ? '账户资料暂不可用'
          : '正在读取账户…';
      return Row(
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: StudioStyle.lilac,
            foregroundColor: StudioStyle.ink,
            child: name.isEmpty
                ? const Icon(Icons.person_outline, size: 27)
                : Text(
                    name.characters.first,
                    style: Theme.of(
                      context,
                    ).textTheme.titleLarge?.copyWith(color: StudioStyle.ink),
                  ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(color: StudioStyle.onDark),
                ),
                if (phone.isNotEmpty && name.isNotEmpty)
                  Text(
                    phone,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: StudioStyle.onDarkMuted,
                    ),
                  ),
                if (signed && userNumber != null && userNumber.isNotEmpty)
                  Row(
                    children: [
                      Flexible(
                        child: SelectableText(
                          '用户 ID　$userNumber',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: StudioStyle.onDarkMuted),
                        ),
                      ),
                      IconButton(
                        tooltip: '复制用户 ID',
                        icon: const Icon(Icons.copy_outlined, size: 18),
                        color: StudioStyle.onDarkMuted,
                        onPressed: () async {
                          try {
                            await Clipboard.setData(
                              ClipboardData(text: userNumber),
                            );
                            if (context.mounted) announce(context, '用户 ID 已复制');
                          } catch (_) {
                            if (context.mounted)
                              announce(context, '请选中用户 ID 复制');
                          }
                        },
                      ),
                    ],
                  ),
                if (!signed)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: widget.onSignIn,
                      style: TextButton.styleFrom(
                        foregroundColor: StudioStyle.lime,
                        padding: EdgeInsets.zero,
                      ),
                      child: const Text('登录 / 注册'),
                    ),
                  ),
                if (snap.hasError)
                  TextButton(
                    onPressed: () => setState(load),
                    style: TextButton.styleFrom(
                      foregroundColor: StudioStyle.lime,
                    ),
                    child: const Text('重新读取'),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget balance() => FutureBuilder<dynamic>(
    future: wallet,
    builder: (context, snap) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '可用积分',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: StudioStyle.onDarkMuted),
        ),
        Text(
          hundredths(snap.data?['availableUnits']),
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(color: StudioStyle.onDark),
        ),
        if (snap.hasError)
          TextButton(
            onPressed: () => setState(load),
            style: TextButton.styleFrom(foregroundColor: StudioStyle.lime),
            child: const Text('重新读取积分'),
          )
        else if (snap.hasData)
          Text(
            '预占 ${hundredths(snap.data?['reservedUnits'])} 积分',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: StudioStyle.onDarkMuted),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: StudioStyle.pageInsets(context),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: LayoutBuilder(
            builder: (context, box) {
              final wide =
                  box.maxWidth / MediaQuery.textScalerOf(context).scale(1) >=
                  740;
              final services = [
                service(
                  '资源管理',
                  '管理款式、素材和设计资源',
                  'resources',
                  widget.onResources,
                ),
                service('套餐与积分', '购买套餐、查看订单和积分流水', 'wallet', widget.onBilling),
                service('任务中心', '查看生成进度、结果和失败原因', 'tasks', widget.onTasks),
                service(
                  '推广中心',
                  '申请成为代理、分享链接与查看佣金',
                  'promotion',
                  widget.onPromotion,
                ),
                service('在线客服', '联系微信客服、留言与查看回复', 'support', widget.onSupport),
                service(
                  '个人设置',
                  '编辑资料、管理密码和登录设备',
                  'settings',
                  widget.onSettings,
                ),
              ];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const StudioPageHeading('个人中心', primary: true),
                  const SizedBox(height: 16),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: StudioStyle.navDark,
                      borderRadius: BorderRadius.circular(
                        StudioStyle.panelRadius,
                      ),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(wide ? 28 : 20),
                      child: !widget.api.signedIn
                          ? identity()
                          : wide
                          ? Row(
                              children: [
                                Expanded(flex: 2, child: identity()),
                                const SizedBox(width: 24),
                                Expanded(child: balance()),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                identity(),
                                const SizedBox(height: 16),
                                const Divider(color: Color(0xff52574d)),
                                const SizedBox(height: 14),
                                balance(),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (widget.api.signedIn) attentionPanel(),
                  if (wide)
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final entry in services)
                          SizedBox(
                            width: (box.maxWidth - 24) / 3,
                            child: entry,
                          ),
                      ],
                    )
                  else
                    for (final entry in services)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: entry,
                      ),
                  if (widget.api.signedIn) recentTasks(),
                ],
              );
            },
          ),
        ),
      ),
    ],
  );
}
