import 'package:material_ui/material_ui.dart';

import 'account_controls.dart';
import 'studio_api.dart';
import 'studio_theme.dart' show StudioListRow;

const _ink = Color(0xFF172D28);
const _muted = Color(0xFF576A65);
const _line = Color(0xFFDAE3DF);
const _green = Color(0xFF0B6A58);
const _metrics = [
  ('users', '用户数', 'users.read', Icons.people_outline_rounded),
  ('jobs', '任务数', 'users.read', Icons.layers_outlined),
  ('providers', '模型配置版本数', 'providers.manage', Icons.hub_outlined),
  ('prices', '价格版本数', 'billing.read', Icons.sell_outlined),
];

class AdminOverview extends StatelessWidget {
  const AdminOverview({
    super.key,
    required this.api,
    required this.version,
    required this.has,
    required this.navigate,
  });

  final StudioApi api;
  final int version;
  final bool Function(String) has;
  final void Function(String area, String? tab) navigate;

  @override
  Widget build(BuildContext context) {
    final queues = has('billing.read');
    final jobs = has('users.read');

    final metricsPanel = _ReadSection(
      api: api,
      path: '/admin/overview',
      version: version,
      builder: (context, data) {
        final visible = _metrics
            .where((m) => has(m.$3) && data[m.$1] != null)
            .toList();
        if (visible.isEmpty) {
          return _Panel(
            title: '账户设置',
            child: TextButton.icon(
              onPressed: () => navigate('settings', null),
              icon: const Icon(Icons.manage_accounts_outlined),
              label: const Text('管理登录与安全设置'),
            ),
          );
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final columns = ((constraints.maxWidth + 12) / (155 * scale + 12))
                .floor()
                .clamp(1, visible.length);
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final m in visible)
                      SizedBox(
                        width: width,
                        child: _Metric(
                          label: m.$2,
                          icon: m.$4,
                          value: data[m.$1].toString(),
                          onTap: () => navigate(m.$1, null),
                        ),
                      ),
                  ],
                ),
                if (data['updatedAt'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      '统计时间　${displayValue("updatedAt", data["updatedAt"])}',
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );

    final queuePanel = _Panel(
      title: '待核对事项',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(
          children: [
            for (final item in const [
              (
                '待核对退款',
                '/admin/refunds?status=uncertain&limit=10',
                'orders',
                'refunds/uncertain',
                Icons.currency_exchange_rounded,
              ),
              (
                '待核对收款',
                '/admin/payment-reconciliations?status=pending&limit=10',
                'orders',
                'payment-reconciliations/pending',
                Icons.account_balance_outlined,
              ),
              (
                '异常交付',
                '/admin/delivery-reconciliations?limit=10',
                'delivery-reconciliations',
                null,
                Icons.inventory_2_outlined,
              ),
            ])
              StudioListRow(
                child: _QueueRow(
                  title: item.$1,
                  path: item.$2,
                  icon: item.$5,
                  api: api,
                  version: version,
                  onTap: () => navigate(item.$3, item.$4),
                ),
              ),
          ],
        ),
      ),
    );
    final jobsPanel = _Panel(
      title: '近期任务分布',
      child: _ReadSection(
        api: api,
        path: '/admin/jobs?limit=12',
        version: version,
        builder: (context, data) {
          final jobs = data['items'] as List;
          final counts = <String, int>{};
          for (final job in jobs) {
            final state = job['status']?.toString() ?? 'unknown';
            counts.update(state, (n) => n + 1, ifAbsent: () => 1);
          }
          return _JobSummary(
            counts: counts,
            total: jobs.length,
            onOpen: () => navigate('jobs', null),
          );
        },
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        metricsPanel,
        if (queues || jobs) const SizedBox(height: 20),
        if (queues || jobs)
          LayoutBuilder(
            builder: (context, size) {
              final cols = <Widget>[
                if (queues) queuePanel,
                if (jobs) jobsPanel,
              ];
              if (cols.length == 1) return cols.single;
              if (size.maxWidth <
                  740 * MediaQuery.textScalerOf(context).scale(1)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [cols.first, const SizedBox(height: 16), cols.last],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: cols.first),
                  const SizedBox(width: 16),
                  Expanded(child: cols.last),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.icon,
    required this.value,
    required this.onTap,
  });
  final String label, value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: _line),
      borderRadius: BorderRadius.circular(12),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: _green, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Icon(Icons.chevron_right, size: 16, color: _muted),
              ],
            ),
            const SizedBox(height: 14),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  color: _ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 30,
                  height: 1.1,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          child: Text(
            title,
            style: const TextStyle(
              color: _ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const Divider(height: 1, thickness: 1, color: _line),
        child,
      ],
    ),
  );
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    required this.title,
    required this.path,
    required this.icon,
    required this.api,
    required this.version,
    required this.onTap,
  });
  final String title, path;
  final IconData icon;
  final StudioApi api;
  final int version;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFF0F5F2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: _green, size: 17),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: _ink,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _ReadSection(
              api: api,
              path: path,
              version: version,
              compact: true,
              builder: (context, data) {
                final n = (data['items'] as List).length;
                final more = data['nextCursor'] != null;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    color: n > 0
                        ? const Color(0xFFF9EBCE)
                        : const Color(0xFFF1F4F3),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Text(
                      '$n${more ? "+" : ""} 项',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                        color: n > 0 ? const Color(0xFF7F4E0F) : _muted,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right, size: 18, color: _muted),
          ],
        ),
      ),
    ),
  );
}

class _JobSummary extends StatelessWidget {
  const _JobSummary({
    required this.counts,
    required this.total,
    required this.onOpen,
  });
  final Map<String, int> counts;
  final int total;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final ordered = counts.entries.toList()
      ..sort((a, b) {
        final rank = b.value.compareTo(a.value);
        return rank == 0 ? a.key.compareTo(b.key) : rank;
      });
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            total == 0 ? '尚无任务记录' : '最近提交的 $total 个任务',
            style: const TextStyle(color: _muted, fontSize: 13),
          ),
          if (ordered.isNotEmpty) ...[
            const SizedBox(height: 16),
            for (final entry in ordered)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Row(
                  children: [
                    SizedBox(
                      width: 70 * MediaQuery.textScalerOf(context).scale(1),
                      child: Text(
                        statuses[entry.key] ??
                            (entry.key == 'unknown' ? '未知' : entry.key),
                        style: const TextStyle(fontSize: 13, color: _ink),
                      ),
                    ),
                    Expanded(
                      child: Semantics(
                        label: '${entry.value} / $total',
                        child: LinearProgressIndicator(
                          value: entry.value / total,
                          minHeight: 7,
                          backgroundColor: const Color(0xFFEEF3F1),
                          color: switch (entry.key) {
                            'failed' || 'reconciliation_required' =>
                              const Color(0xFFAC553C),
                            'running' || 'queued' => const Color(0xFF6388A8),
                            'cancelled' => const Color(0xFF899592),
                            _ => _green,
                          },
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '${entry.value}',
                      style: const TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 6),
          TextButton(onPressed: onOpen, child: const Text('查看任务记录')),
        ],
      ),
    );
  }
}

/// Reload each section independently so a reconciliation failure does not hide jobs.
class _ReadSection extends StatefulWidget {
  const _ReadSection({
    required this.api,
    required this.path,
    required this.version,
    required this.builder,
    this.compact = false,
  });
  final StudioApi api;
  final String path;
  final int version;
  final bool compact;
  final Widget Function(BuildContext, Json) builder;
  @override
  State<_ReadSection> createState() => _ReadSectionState();
}

class _ReadSectionState extends State<_ReadSection> {
  late Future<Json> request;
  void retry() {
    setState(() {
      request = load();
    });
  }

  Future<Json> load() async {
    final value = await widget.api.get(widget.path);
    return Json.from(value as Map);
  }

  @override
  void initState() {
    super.initState();
    request = load();
  }

  @override
  void didUpdateWidget(_ReadSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.api != oldWidget.api ||
        widget.version != oldWidget.version ||
        widget.path != oldWidget.path)
      request = load();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: request,
    builder: (context, result) {
      if (result.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(9),
          child: Align(
            alignment: Alignment.center,
            widthFactor: 1,
            child: SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        );
      }
      if (result.hasError) {
        return widget.compact
            ? IconButton(
                onPressed: retry,
                tooltip: '读取失败，重试',
                icon: const Icon(Icons.refresh, size: 16),
              )
            : TextButton.icon(
                onPressed: retry,
                icon: const Icon(Icons.refresh),
                label: const Text('数据读取失败，点击重试'),
              );
      }
      return widget.builder(context, result.requireData);
    },
  );
}
