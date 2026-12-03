part of 'admin.dart';

const _roleNames = {'image': '图像生成', 'vision': '识别与文本', 'combined': '双用途'};
const _transportNames = {
  'auto': '自动识别',
  'openai-images': 'OpenAI Images',
  'br-async': 'BR 异步查单',
  'toapis-async': 'ToAPIs 异步查单',
};
const _providerStates = {'draft': '草稿', 'validated': '已验证', 'published': '已发布'};
const _healthStates = {
  'paused': '人工暂停',
  'cooldown': '故障冷却',
  'probing': '恢复探测中',
  'ready_to_probe': '等待探测',
};
const _maskSupport = 'image-edit-mask-region-v1';

String _modelFor(Json p, String role) =>
    (p[role == 'image' ? 'imageModel' : 'visionModel'] ?? p['model'] ?? '')
        .toString();

String _versionTitle(Json p) => '${p['name']} · v${p['version'] ?? '—'}';
String _roleModels(Json p) => [
  for (final role in ['image', 'vision'])
    if (_modelFor(p, role).isNotEmpty &&
        (p['kind'] == role || p['kind'] == 'combined'))
      _modelFor(p, role),
].toSet().join(' / ');
String _routeRank(dynamic rank) => rank == 1 ? '首选' : '备选 ${rank - 1}';
bool _usesAsync(String transport, String url) =>
    transport == 'br-async' ||
    transport == 'toapis-async' ||
    (transport == 'auto' &&
        const {
          'api.berthrelay.online',
          'api.gptcoming.cn',
          'api.toapis.cn',
          'api.toapis.com',
          'toapis.cn',
          'toapis.com',
        }.contains(Uri.tryParse(url)?.host.toLowerCase()));

Future<List<Json>> _providerVersions(StudioApi api) async {
  final rows = <Json>[], seen = <String>{};
  String? cursor;
  do {
    final query = Uri(
      queryParameters: {'limit': '100', if (cursor != null) 'cursor': cursor},
    ).query;
    final page = await api.get('/admin/providers?$query');
    rows.addAll((page['items'] as List).cast<Json>());
    cursor = page['nextCursor'];
    if (cursor != null && !seen.add(cursor))
      throw StateError('渠道版本分页未能继续，请刷新重试。');
  } while (cursor != null);
  return rows;
}

extension _ProviderManagement on _AdminState {
  Widget providerWorkspace() => _ProviderWorkspace(
    api: api,
    revision: version,
    busy: busy,
    add: () => run(() => provider(null)),
    open: (row) => run(() => detail('providers', row)),
    editRoutes: () => run(routing),
  );

  Widget providerDetails(Json row) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _ProviderFacts('版本配置', {
        '渠道名称': _versionTitle(row),
        '用途': _roleNames[row['kind']] ?? '—',
        if (row['kind'] != 'vision') '图像模型': _modelFor(row, 'image'),
        if (row['kind'] != 'image') '识别模型': _modelFor(row, 'vision'),
        '发布状态':
            _providerStates[row['status']] ?? row['status']?.toString() ?? '—',
        if (row['kind'] != 'vision')
          '生图协议': _transportNames[row['imageTransport'] ?? 'auto'] ?? '—',
        if (row['kind'] != 'vision')
          '局部蒙版':
              !_usesAsync(
                    row['imageTransport'] ?? 'auto',
                    row['baseUrl'] ?? '',
                  ) &&
                  (row['capabilities'] as List? ?? []).contains(_maskSupport)
              ? '已启用'
              : '未启用',
      }),
      _ProviderFacts('连接与标识', {
        'API 根地址': row['baseUrl'] ?? '—',
        '凭据': row['keyMask'] ?? '—',
        '版本 ID': row['id'] ?? '—',
        '渠道 ID': row['providerId'] ?? '—',
        '创建时间': displayValue('createdAt', row['createdAt']),
      }),
    ],
  );

  Future<void> provider(Json? previous) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ProviderWizard(
        api: api,
        previous: previous,
        save: (body) async {
          await mutate('/providers', body);
        },
      ),
    );
  }

  Future<void> routing() async {
    final result = await Future.wait<dynamic>([
      api.get('/admin/provider-routing'),
      _providerVersions(api),
    ]);
    if (!mounted) return;
    final config = Json.from(result.first),
        versions = result.last as List<Json>;
    final body = await showDialog<Json>(
      context: context,
      builder: (_) => _RouteEditor(config: config, versions: versions),
    );
    if (body == null || !mounted) return;
    final lookup = {for (final row in versions) row['id']: _versionTitle(row)};
    String chain(String role) =>
        (body[role] as List).map((id) => lookup[id] ?? id).join(' → ');
    await formAction(
      '保存路由策略',
      '/provider-routing',
      [_reason],
      method: 'PUT',
      note:
          '图像生成　${chain('image').isEmpty ? '无可用路由' : chain('image')}\n识别与文本　${chain('vision').isEmpty ? '无可用路由' : chain('vision')}\n仅异步生图　${body['asyncImageOnly'] == true ? '开启' : '关闭'}',
      body: (fields) => {...body, ...fields, 'revision': config['revision']},
    );
  }
}

class _ProviderFacts extends StatelessWidget {
  const _ProviderFacts(this.title, this.fields);
  final String title;
  final Map<String, String> fields;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 9),
        for (final e in fields.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 86,
                  child: Text(
                    e.key,
                    style: const TextStyle(color: consoleMuted),
                  ),
                ),
                Expanded(
                  child: SelectableText(e.value.isEmpty ? '—' : e.value),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _ProviderWorkspace extends StatefulWidget {
  const _ProviderWorkspace({
    required this.api,
    required this.revision,
    required this.busy,
    required this.add,
    required this.open,
    required this.editRoutes,
  });
  final StudioApi api;
  final int revision;
  final bool busy;
  final VoidCallback add, editRoutes;
  final ValueChanged<Json> open;
  @override
  State<_ProviderWorkspace> createState() => _ProviderWorkspaceState();
}

class _ProviderWorkspaceState extends State<_ProviderWorkspace> {
  int tab = 0, page = 0;
  final search = TextEditingController();
  String role = 'all';
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  late Future<List<Json>> versions;
  Future<dynamic>? routes, health;
  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(_ProviderWorkspace old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision || old.api != widget.api) reload();
  }

  void reload() {
    versions = _providerVersions(widget.api);
    routes = null;
    health = null;
    page = 0;
  }

  Widget _retry(Object error) => Padding(
    padding: const EdgeInsets.all(18),
    child: Column(
      children: [
        Text(error.toString()),
        TextButton.icon(
          onPressed: () => setState(reload),
          icon: const Icon(Icons.refresh),
          label: const Text('重新加载'),
        ),
      ],
    ),
  );
  Widget _loading() => const Padding(
    padding: EdgeInsets.all(24),
    child: Center(child: CircularProgressIndicator.adaptive()),
  );
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, label) in ['渠道目录', '路由策略', '渠道健康'].indexed)
              Semantics(
                selected: tab == i,
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: tab == i ? consoleGreen : Colors.white,
                    foregroundColor: tab == i ? Colors.white : consoleInk,
                    minimumSize: const Size(90, 42),
                  ),
                  onPressed: () => setState(() => tab = i),
                  child: Text(label),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        FutureBuilder<List<Json>>(
          future: versions,
          builder: (c, s) {
            if (s.hasError) return _retry(s.error!);
            if (s.connectionState != ConnectionState.done || !s.hasData)
              return _loading();
            final all = s.data!;
            if (tab == 0)
              return LayoutBuilder(
                builder: (context, size) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (size.maxWidth /
                            MediaQuery.textScalerOf(context).scale(1) >=
                        680) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final role in ['image', 'vision']) ...[
                            if (role == 'vision') const SizedBox(width: 12),
                            Expanded(child: _defaultChannel(role, all)),
                          ],
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    _catalog(all),
                  ],
                ),
              );
            final lookup = {for (final p in all) p['id']: p};
            return FutureBuilder<dynamic>(
              future: tab == 1
                  ? routes ??= widget.api.get('/admin/provider-routing')
                  : health ??= widget.api.get('/admin/provider-health'),
              builder: (c, result) {
                if (result.hasError) return _retry(result.error!);
                if (result.connectionState != ConnectionState.done ||
                    !result.hasData)
                  return _loading();
                return tab == 1
                    ? _routing(Json.from(result.data), lookup)
                    : _health(
                        (result.data['items'] as List).cast<Json>(),
                        lookup,
                      );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _defaultChannel(String role, List<Json> versions) {
    final ordered = versions
        .where(
          (p) => p['priorityByRole'] is Map && p['priorityByRole'][role] is int,
        )
        .toList();
    final first = ordered
        .where((p) => p['priorityByRole'][role] == 1)
        .firstOrNull;
    return ConsolePanel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 39,
            height: 39,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: role == 'image'
                  ? const Color(0xffe2f3ea)
                  : const Color(0xffedf0fb),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              role == 'image'
                  ? Icons.image_outlined
                  : Icons.visibility_outlined,
              size: 20,
              color: role == 'image' ? consoleGreen : const Color(0xff4b5e84),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_roleNames[role]} · 首选渠道',
                  style: Theme.of(
                    context,
                  ).textTheme.labelMedium?.copyWith(color: consoleMuted),
                ),
                const SizedBox(height: 3),
                Text(
                  first == null ? '待配置' : _modelFor(first, role),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: consoleInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  first == null
                      ? '尚未指定调用版本'
                      : '${_versionTitle(first)} · ${ordered.length - 1} 个备选',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: consoleMuted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '查看${_roleNames[role]}路由',
            onPressed: () => setState(() => tab = 1),
            icon: const Icon(Icons.arrow_forward, size: 17),
          ),
        ],
      ),
    );
  }

  Widget _section(String title, String caption, Widget? action, Widget body) =>
      ConsolePanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (c, constraints) {
                final labels = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: StudioStyle.sectionTitle(c)),
                    const SizedBox(height: 4),
                    Text(
                      caption,
                      style: Theme.of(
                        c,
                      ).textTheme.bodySmall?.copyWith(color: consoleMuted),
                    ),
                  ],
                );
                if (action == null) return labels;
                if (constraints.maxWidth / MediaQuery.textScalerOf(c).scale(1) <
                    430)
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [labels, const SizedBox(height: 12), action],
                  );
                return Row(
                  children: [
                    Expanded(child: labels),
                    const SizedBox(width: 12),
                    action,
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            body,
          ],
        ),
      );
  Widget _catalog(List<Json> all) {
    final q = search.text.toLowerCase().trim();
    final filtered = all
        .where(
          (p) =>
              (role == 'all' || p['kind'] == role || p['kind'] == 'combined') &&
              [
                p['name'],
                p['model'],
                p['imageModel'],
                p['visionModel'],
                p['baseUrl'],
              ].whereType<String>().any((v) => v.toLowerCase().contains(q)),
        )
        .toList();
    const size = 12;
    final numPages = ((filtered.length + size - 1) ~/ size).clamp(1, 1 << 30);
    final current = page.clamp(0, numPages - 1);
    final visible = filtered.skip(current * size).take(size);
    return _section(
      '模型渠道',
      '${all.map((r) => r['providerId'] ?? r['id']).toSet().length} 个渠道 · ${all.length} 个版本',
      FilledButton.icon(
        onPressed: widget.busy ? null : widget.add,
        icon: const Icon(Icons.add, size: 18),
        label: const Text('添加服务商'),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 310,
                child: TextField(
                  controller: search,
                  onChanged: (v) => setState(() {
                    page = 0;
                  }),
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search, size: 20),
                    hintText: '搜索渠道、模型或域名',
                  ),
                ),
              ),
              DropdownButton<String>(
                value: role,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('全部用途')),
                  DropdownMenuItem(value: 'image', child: Text('图像生成')),
                  DropdownMenuItem(value: 'vision', child: Text('识别与文本')),
                ],
                onChanged: (v) => setState(() {
                  role = v ?? 'all';
                  page = 0;
                }),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (c, b) {
              final wide =
                  b.maxWidth / MediaQuery.textScalerOf(c).scale(1) >= 700;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (wide)
                    Container(
                      color: consoleCanvas,
                      padding: const EdgeInsets.fromLTRB(10, 10, 40, 10),
                      child: const Row(
                        children: [
                          Expanded(flex: 4, child: Text('渠道 / API 域名')),
                          Expanded(flex: 4, child: Text('模型 / 用途')),
                          Expanded(flex: 2, child: Text('版本状态')),
                          Expanded(flex: 2, child: Text('调用顺序')),
                        ],
                      ),
                    ),
                  if (filtered.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 30),
                      child: Center(
                        child: Text(
                          all.isEmpty
                              ? '还没有模型渠道，添加服务商后可在此管理版本。'
                              : '没有符合条件的渠道版本',
                        ),
                      ),
                    ),
                  for (final p in visible)
                    if (wide) ...[
                      _catalogEntry(p, wide),
                      const Divider(height: 1),
                    ] else
                      StudioListRow(child: _catalogEntry(p, wide)),
                ],
              );
            },
          ),
          if (filtered.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '共 ${filtered.length} 个版本 · 第 ${current + 1} / $numPages 页',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  IconButton(
                    tooltip: '上一页',
                    onPressed: current > 0
                        ? () => setState(() => page = current - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: '下一页',
                    onPressed: current < numPages - 1
                        ? () => setState(() => page = current + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _catalogEntry(Json p, bool wide) => InkWell(
    onTap: widget.busy ? null : () => widget.open(p),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      child: _catalogRow(p, wide),
    ),
  );

  Widget _catalogRow(Json p, bool wide) {
    final ranks = (p['priorityByRole'] as Map? ?? {});
    final kind = _roleNames[p['kind']] ?? '—', models = _roleModels(p);
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _versionTitle(p),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        Text(
          Uri.tryParse(p['baseUrl'] ?? '')?.host ?? '',
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
    final model = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          models.isEmpty ? '—' : models,
          overflow: TextOverflow.ellipsis,
          maxLines: 2,
        ),
        Text(kind, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
    final state = _ProviderBadge(
      _providerStates[p['status']] ?? '未知',
      active: p['status'] == 'published',
    );
    final rank = ranks.entries
        .where((e) => e.value is int)
        .map(
          (e) =>
              '${p['kind'] == 'combined' ? '${_roleNames[e.key]} ' : ''}${_routeRank(e.value)}',
        )
        .join(' / ');
    if (!wide)
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: identity),
              state,
            ],
          ),
          const SizedBox(height: 7),
          model,
          if (rank.isNotEmpty) Text(rank),
        ],
      );
    return Row(
      children: [
        Expanded(flex: 4, child: identity),
        Expanded(flex: 4, child: model),
        Expanded(
          flex: 2,
          child: Align(alignment: Alignment.centerLeft, child: state),
        ),
        Expanded(flex: 2, child: Text(rank.isEmpty ? '未编排' : rank)),
        const Icon(Icons.chevron_right, size: 20),
      ],
    );
  }

  Widget _routing(Json cfg, Map<dynamic, Json> lookup) => _section(
    '调用顺序',
    '分别管理图像和识别请求的首选模型与后备渠道。',
    OutlinedButton.icon(
      onPressed: widget.busy ? null : widget.editRoutes,
      icon: const Icon(Icons.tune, size: 18),
      label: const Text('编辑策略'),
    ),
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final r in ['image', 'vision']) ...[
          Row(
            children: [
              Icon(
                r == 'image' ? Icons.image_outlined : Icons.visibility_outlined,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _roleNames[r]!,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ],
          ),
          if ((cfg[r] as List? ?? []).isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('尚未配置调用渠道'),
            ),
          if ((cfg[r] as List? ?? []).isNotEmpty) const SizedBox(height: 8),
          for (final (i, id) in (cfg[r] as List? ?? []).indexed)
            StudioListRow(
              child: ListTile(
                leading: _ProviderBadge(_routeRank(i + 1), active: i == 0),
                title: Text(
                  lookup[id] != null
                      ? _versionTitle(lookup[id]!)
                      : id.toString(),
                ),
                subtitle: Text(
                  lookup[id] != null ? _modelFor(lookup[id]!, r) : '版本信息待刷新',
                ),
                onTap: lookup[id] != null && !widget.busy
                    ? () => widget.open(lookup[id]!)
                    : null,
              ),
            ),
          const Divider(),
        ],
        Text('仅使用支持异步查单的生图渠道：${cfg['asyncImageOnly'] == true ? '开启' : '关闭'}'),
      ],
    ),
  );
  Widget _health(List<Json> issues, Map<dynamic, Json> lookup) => _section(
    '接单异常',
    '显示已发布渠道的暂停、冷却及恢复探测记录。',
    null,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (issues.isEmpty)
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.check_circle_outline),
            title: Text('当前没有异常记录'),
            subtitle: Text('健康记录来自任务执行和人工暂停操作。'),
          ),
        for (final e in issues)
          StudioListRow(
            child: ListTile(
              title: Text(
                lookup[e['id']] == null
                    ? e['id'].toString()
                    : _versionTitle(lookup[e['id']]!),
              ),
              subtitle: Text(
                [
                  _roleNames[e['role']] ?? '未知用途',
                  _healthStates[e['status']] ?? '未知状态',
                  if ((e['reason'] ?? '').toString().isNotEmpty) e['reason'],
                  if (e['retryAt'] != null)
                    '可重试时间 ${displayValue('retryAt', e['retryAt'])}',
                ].join(' · '),
              ),
              onTap: lookup[e['id']] != null && !widget.busy
                  ? () => widget.open(lookup[e['id']]!)
                  : null,
            ),
          ),
      ],
    ),
  );
}

class _ProviderBadge extends StatelessWidget {
  const _ProviderBadge(this.text, {required this.active});
  final String text;
  final bool active;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: active ? const Color(0xffe1f0e6) : consoleCanvas,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        color: active ? const Color(0xff245338) : consoleMuted,
      ),
    ),
  );
}

class _ProviderWizard extends StatefulWidget {
  const _ProviderWizard({
    required this.api,
    required this.previous,
    required this.save,
  });
  final StudioApi api;
  final Json? previous;
  final Future<void> Function(Json) save;
  @override
  State<_ProviderWizard> createState() => _ProviderWizardState();
}

class _ProviderWizardState extends State<_ProviderWizard> {
  final name = TextEditingController(),
      url = TextEditingController(),
      keyInput = TextEditingController(),
      image = TextEditingController(),
      vision = TextEditingController();
  int step = 0;
  bool manual = false, mask = false, sending = false, verified = false;
  String kind = 'image', transport = 'auto', error = '', verifiedBase = '';
  List<String> models = [];
  @override
  void initState() {
    super.initState();
    final p = widget.previous;
    if (p == null) return;
    name.text = p['name'] ?? '';
    url.text = p['baseUrl'] ?? '';
    kind = _roleNames.containsKey(p['kind']) ? p['kind'] : 'image';
    transport = _transportNames.containsKey(p['imageTransport'])
        ? p['imageTransport']
        : 'auto';
    if (kind != 'vision') image.text = _modelFor(p, 'image');
    if (kind != 'image') vision.text = _modelFor(p, 'vision');
    mask = (p['capabilities'] as List? ?? []).contains(_maskSupport);
  }

  @override
  void dispose() {
    for (final c in [name, url, keyInput, image, vision]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get canMask =>
      kind != 'vision' && !_usesAsync(transport, url.text.trim());
  Map<String, String> get selected => {
    if (kind != 'vision') 'image': image.text.trim(),
    if (kind != 'image') 'vision': vision.text.trim(),
  };
  void invalidate() {
    verified = false;
    verifiedBase = '';
    models = [];
  }

  String? validateConnection() {
    if (name.text.trim().isEmpty || name.text.trim().length > 100)
      return '渠道名称须为 1 至 100 个字符。';
    final uri = Uri.tryParse(url.text.trim());
    if (uri == null ||
        !uri.isScheme('https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.hasPort && uri.port != 443))
      return '请填写完整的 HTTPS API 根地址，可包含 /v1 路径。';
    if (keyInput.text.trim().isEmpty || keyInput.text.trim().length > 500)
      return '请填写有效的服务商 API 密钥。';
    return null;
  }

  Future<void> next() async {
    if (sending) return;
    setState(() => error = '');
    if (step == 0) {
      final problem = validateConnection();
      if (problem != null) {
        setState(() => error = problem);
        return;
      }
      if (manual || verified) {
        setState(() => step = 1);
        return;
      }
      setState(() => sending = true);
      try {
        final result = await widget.api.post('/admin/providers/discover', {
          'baseUrl': url.text.trim(),
          'apiKey': keyInput.text.trim(),
        });
        if (!mounted) return;
        final found =
            (result['models'] as List)
                .map((m) => m['id'])
                .whereType<String>()
                .toSet()
                .toList()
              ..sort();
        if (result['connectionVerified'] != true || found.isEmpty)
          throw const FormatException('服务商未返回可选模型，请检查连接信息。');
        setState(() {
          models = found;
          verifiedBase = result['baseUrl'] ?? url.text.trim();
          verified = true;
          for (final c in [image, vision]) {
            if (!found.contains(c.text))
              c.text = found.length == 1 ? found.single : '';
          }
          step = 1;
        });
      } catch (e) {
        if (mounted) setState(() => error = e.toString());
      } finally {
        if (mounted) setState(() => sending = false);
      }
    } else if (step == 1) {
      if (selected.values.any(
        (m) => m.isEmpty || m.length > 200 || !manual && !models.contains(m),
      )) {
        setState(() => error = '请为每个用途选择或填写有效的模型 ID（最多 200 个字符）。');
        return;
      }
      setState(() => step = 2);
    } else {
      setState(() => sending = true);
      final body = <String, dynamic>{
        'name': name.text.trim(),
        'baseUrl': verified && !manual ? verifiedBase : url.text.trim(),
        'apiKey': keyInput.text.trim(),
        'verifyConnection': !manual,
        if (widget.previous != null)
          'providerId': widget.previous!['providerId'],
        if (kind == 'combined') ...{
          'imageModel': image.text.trim(),
          'visionModel': vision.text.trim(),
        } else ...{
          'kind': kind,
          'model': selected.values.single,
        },
        if (kind != 'vision') 'imageTransport': transport,
        'capabilities': [
          if (kind == 'combined') ...['image-edit', 'vision'],
          if (canMask && mask) _maskSupport,
        ],
      };
      try {
        await widget.save(body);
        if (!mounted) return;
        Navigator.pop(context);
      } catch (e) {
        if (mounted) setState(() => error = e.toString());
      } finally {
        if (mounted) setState(() => sending = false);
      }
    }
  }

  Widget input(
    String label,
    TextEditingController controller, {
    String? hint,
    bool secret = false,
    int? limit,
    ValueChanged<String>? changed,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      controller: controller,
      enabled: !sending,
      obscureText: secret,
      enableSuggestions: !secret,
      autocorrect: !secret,
      onChanged: changed,
      decoration: InputDecoration(labelText: label, hintText: hint),
      maxLength: limit,
    ),
  );
  Widget choice(
    String label,
    String selected,
    Map<String, String> options,
    ValueChanged<String> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label-$selected'),
      initialValue: selected,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: options.entries
          .map(
            (e) => DropdownMenuItem(
              value: e.key,
              child: Text(e.value, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: sending
          ? null
          : (val) {
              if (val != null) setState(() => change(val));
            },
    ),
  );
  Future<void> pick(TextEditingController target) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _ModelSelector(models: models, selected: target.text),
    );
    if (result != null && mounted) setState(() => target.text = result);
  }

  @override
  Widget build(BuildContext context) {
    final heading = widget.previous == null ? '添加模型服务商' : '创建渠道新版本';
    return PopScope(
      canPop: !sending,
      child: Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(heading, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                Text(
                  '第 ${step + 1} 步，共 3 步 · ${['连接信息', '模型与能力', '核对配置'][step]}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: (step + 1) / 3,
                  semanticsLabel: '接入进度',
                ),
                const SizedBox(height: 22),
                if (step == 0) ...[
                  input('渠道名称', name, hint: '例如，工作室主图像渠道'),
                  input(
                    'HTTPS API 根地址',
                    url,
                    hint: 'https://api.example.com/v1',
                    changed: (_) => invalidate(),
                  ),
                  input(
                    'API 密钥',
                    keyInput,
                    secret: true,
                    hint: widget.previous == null ? '输入服务商签发的密钥' : '新版本需重新输入密钥',
                    changed: (_) => invalidate(),
                  ),
                  choice(
                    '模型获取方式',
                    manual ? 'manual' : 'discover',
                    {'discover': '从服务商读取模型目录', 'manual': '手动填写模型 ID'},
                    (v) {
                      manual = v == 'manual';
                      invalidate();
                    },
                  ),
                  Text(
                    manual
                        ? '适用于没有模型列表接口的服务商。保存为草稿后，可在版本详情中发起能力测试。'
                        : '使用 OpenAI 兼容的模型列表接口验证地址和凭据。此步骤仅获取目录。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ] else if (step == 1) ...[
                  if (!manual)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Text(
                        '已读取 ${models.length} 个模型 · ${Uri.tryParse(verifiedBase)?.host ?? ''}',
                      ),
                    ),
                  choice('部署用途', kind, _roleNames, (v) => kind = v),
                  for (final pair in [('image', image), ('vision', vision)])
                    if (kind == pair.$1 || kind == 'combined')
                      if (manual)
                        input('${_roleNames[pair.$1]}模型 ID', pair.$2)
                      else
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: OutlinedButton(
                            onPressed: () => pick(pair.$2),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '${_roleNames[pair.$1]}模型　${pair.$2.text.isEmpty ? '选择模型…' : pair.$2.text}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                  if (kind != 'vision') ...[
                    choice(
                      '生图协议',
                      transport,
                      _transportNames,
                      (v) => transport = v,
                    ),
                    if (canMask)
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('支持局部蒙版编辑'),
                        subtitle: const Text('仅在此模型支持蒙版编辑时启用'),
                        value: mask,
                        onChanged: (v) => setState(() => mask = v),
                      )
                    else
                      const Text('异步查单协议不支持局部蒙版编辑。'),
                  ],
                ] else ...[
                  _ProviderFacts('待保存的渠道版本', {
                    '渠道名称': name.text.trim(),
                    '接口地址': manual ? url.text.trim() : verifiedBase,
                    'API 密钥': '已填写 · 隐藏',
                    '用途': _roleNames[kind]!,
                    for (final e in selected.entries)
                      '${_roleNames[e.key]}模型': e.value,
                    if (kind != 'vision') '生图协议': _transportNames[transport]!,
                    if (kind != 'vision') '局部蒙版': canMask && mask ? '启用' : '停用',
                    '保存状态': manual ? '草稿' : '已验证模型目录',
                  }),
                  Text(
                    manual
                        ? '保存后的版本需要通过能力测试才能发布。'
                        : '保存时将重新核对模型目录。发布和真实能力测试可在版本详情中单独操作。',
                  ),
                ],
                if (error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: SelectableText(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (sending)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: LinearProgressIndicator(),
                  ),
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: sending ? null : () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                    if (step > 0)
                      OutlinedButton(
                        onPressed: sending
                            ? null
                            : () => setState(() {
                                step--;
                                error = '';
                              }),
                        child: const Text('上一步'),
                      ),
                    FilledButton(
                      onPressed: sending ? null : next,
                      child: Text(
                        step == 0
                            ? (manual ? '配置模型' : '读取模型目录')
                            : step == 1
                            ? '核对配置'
                            : manual
                            ? '保存草稿'
                            : '保存版本',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModelSelector extends StatefulWidget {
  const _ModelSelector({required this.models, required this.selected});
  final List<String> models;
  final String selected;
  @override
  State<_ModelSelector> createState() => _ModelSelectorState();
}

class _ModelSelectorState extends State<_ModelSelector> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final matches = widget.models
        .where((s) => s.toLowerCase().contains(query.trim().toLowerCase()))
        .toList();
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 530),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '选择模型',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: StudioStyle.groupGap),
              TextField(
                autofocus: true,
                onChanged: (v) => setState(() => query = v),
                decoration: const InputDecoration(
                  hintText: '按模型 ID 搜索',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: 8),
              if (matches.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('没有匹配的模型'),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: matches.length,
                    itemBuilder: (_, i) => StudioListRow(
                      child: ListTile(
                        title: Text(matches[i]),
                        trailing: matches[i] == widget.selected
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.pop(context, matches[i]),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteEditor extends StatefulWidget {
  const _RouteEditor({required this.config, required this.versions});
  final Json config;
  final List<Json> versions;
  @override
  State<_RouteEditor> createState() => _RouteEditorState();
}

class _RouteEditorState extends State<_RouteEditor> {
  late final chosen = {
    for (final r in ['image', 'vision'])
      r: List<String>.from(widget.config[r] ?? []),
  };
  late final lookup = {for (final p in widget.versions) p['id']: p};
  late bool only = widget.config['asyncImageOnly'] == true;
  String role = 'image';
  bool supports(Json p) =>
      p['status'] == 'published' &&
      (p['kind'] == role || p['kind'] == 'combined') &&
      _modelFor(p, role).isNotEmpty &&
      (p['capabilities'] as List? ?? []).contains(
        role == 'image' ? 'image-edit' : 'vision',
      );
  bool async(Json? p) =>
      p != null &&
      _usesAsync(p['imageTransport'] ?? 'auto', p['baseUrl'] ?? '');
  void move(int i, int direction) {
    final chain = chosen[role]!;
    final item = chain.removeAt(i);
    chain.insert(i + direction, item);
  }

  @override
  Widget build(BuildContext context) {
    final list = chosen[role]!;
    final available = widget.versions
        .where(
          (p) =>
              supports(p) &&
              !list.contains(p['id']) &&
              (role != 'image' || !only || async(p)),
        )
        .toList();
    final incompatible =
        only && chosen['image']!.any((id) => !async(lookup[id]));
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('编辑路由策略', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in chosen.keys)
                    ChoiceChip(
                      label: Text(_roleNames[r]!),
                      selected: role == r,
                      onSelected: (_) => setState(() => role = r),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '调用优先级 · ${list.length} / 10',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text('当前用途尚未编排渠道。'),
                ),
              const SizedBox(height: 8),
              for (final (i, id) in list.indexed)
                StudioListRow(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_routeRank(i + 1)}　${lookup[id] == null ? id : _versionTitle(lookup[id]!)}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                lookup[id] == null
                                    ? '—'
                                    : _modelFor(lookup[id]!, role),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              tooltip: '上移',
                              onPressed: i == 0
                                  ? null
                                  : () => setState(() => move(i, -1)),
                              icon: const Icon(Icons.arrow_upward, size: 18),
                            ),
                            IconButton(
                              tooltip: '下移',
                              onPressed: i + 1 == list.length
                                  ? null
                                  : () => setState(() => move(i, 1)),
                              icon: const Icon(Icons.arrow_downward, size: 18),
                            ),
                            IconButton(
                              tooltip: '移出路由',
                              onPressed: () => setState(() => list.remove(id)),
                              icon: const Icon(
                                Icons.remove_circle_outline,
                                size: 18,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('$role-${list.join()}-$only'),
                isExpanded: true,
                decoration: const InputDecoration(labelText: '添加已发布渠道'),
                hint: Text(available.isEmpty ? '没有其他可选渠道' : '选择渠道版本'),
                items: [
                  for (final p in available)
                    DropdownMenuItem(
                      value: p['id'] as String,
                      child: Text(
                        '${_versionTitle(p)} · ${_modelFor(p, role)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: list.length >= 10 || available.isEmpty
                    ? null
                    : (v) {
                        if (v != null) setState(() => list.add(v));
                      },
              ),
              if (role == 'image') ...[
                const SizedBox(height: StudioStyle.groupGap),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('仅异步生图'),
                  subtitle: const Text('优先级列表中的所有生图渠道都须支持查单。'),
                  value: only,
                  onChanged: (v) => setState(() => only = v),
                ),
              ],
              if (incompatible) ...[
                const SizedBox(height: StudioStyle.itemGap),
                const Text('当前列表有同步生图渠道。移出这些渠道或关闭仅异步生图后可保存。'),
              ],
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: incompatible
                        ? null
                        : () => Navigator.pop(context, {
                            ...chosen,
                            'asyncImageOnly': only,
                          }),
                    child: const Text('核对更改'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
