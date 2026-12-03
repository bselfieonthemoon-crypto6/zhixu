part of 'admin.dart';

List<Json> _catalogRows(dynamic rows) =>
    (rows as List? ?? []).map((r) => Json.from(r as Map)).toList();

String _priceSource(dynamic source) => switch (source) {
  'explicit' => '独立定价',
  'default' => '工具默认价',
  'legacy' => '沿用历史规则',
  _ => '未定价',
};
String _unitPrice(dynamic units, bool enabled) {
  if (units == null) return '未定价';
  if (!enabled) return '已停用（${hundredths(units)} 积分）';
  return BigInt.tryParse(units.toString()) == BigInt.zero
      ? '免费（0 积分）'
      : '${hundredths(units)} 积分';
}

String _toolSummary(Json tool) {
  final ops = _catalogRows(tool['billableOperations']);
  final enabled =
      ops
          .where((r) => r['enabled'] == true && r['unitPrice'] != null)
          .map((r) => BigInt.parse(r['unitPrice'].toString()))
          .toList()
        ..sort();
  final state = tool['visible'] == true ? '前端显示' : '前端隐藏';
  final price = enabled.isEmpty
      ? '暂无可用价格'
      : enabled.first == enabled.last
      ? '${hundredths(enabled.first)} 积分'
      : '${hundredths(enabled.first)}–${hundredths(enabled.last)} 积分';
  return '$state · ${ops.length} 项操作 · $price';
}

class _ToolCatalog extends StatefulWidget {
  const _ToolCatalog({
    required this.api,
    required this.version,
    required this.canEdit,
    required this.history,
    required this.write,
  });
  final StudioApi api;
  final int version;
  final bool canEdit;
  final Widget history;
  final Future<void> Function(String, Json) write;
  @override
  State<_ToolCatalog> createState() => _ToolCatalogState();
}

class _ToolCatalogState extends State<_ToolCatalog> {
  late Future<dynamic> catalog = load();
  bool history = false;
  String? changing;
  Future<dynamic> load() => widget.api.get('/admin/tool-catalog');
  @override
  void didUpdateWidget(_ToolCatalog old) {
    super.didUpdateWidget(old);
    if (widget.version != old.version || widget.api != old.api)
      catalog = load();
  }

  Future<void> toggle(Json tool, bool visible) async {
    if (changing != null) return;
    setState(() => changing = tool['id']);
    try {
      await widget.write('/tools/${tool['id']}/visibility', {
        'visible': visible,
        'expectedVisible': tool['visible'],
      });
    } catch (e) {
      if (mounted) {
        announce(context, e.toString());
        setState(() {
          catalog = load();
        });
      }
    } finally {
      if (mounted) setState(() => changing = null);
    }
  }

  Future<void> editor(Json catalog, [String? toolId]) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PriceEditor(
        catalog: catalog,
        toolId: toolId,
        save: (rules) => widget.write('/prices', {'rules': rules}),
      ),
    );
    if (saved == true && mounted) setState(() => history = true);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final tab in [false, true])
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: history == tab ? consoleGreen : Colors.white,
                foregroundColor: history == tab ? Colors.white : consoleInk,
                minimumSize: const Size(110, 42),
              ),
              onPressed: () => setState(() => history = tab),
              child: Text(tab ? '定价版本' : '工具与积分'),
            ),
        ],
      ),
      const SizedBox(height: 14),
      if (history)
        widget.history
      else
        FutureBuilder<dynamic>(
          future: catalog,
          builder: (context, s) {
            if (s.hasError)
              return ConsolePanel(
                child: Column(
                  children: [
                    Text('工具目录读取失败 · ${s.error}'),
                    TextButton(
                      onPressed: () => setState(() {
                        catalog = load();
                      }),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              );
            if (!s.hasData)
              return const Center(child: CircularProgressIndicator.adaptive());
            final data = Json.from(s.data), tools = _catalogRows(data['tools']);
            final shown = tools.where((t) => t['visible'] == true).length;
            return ConsolePanel(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '工具目录',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                            Text(
                              '共 ${tools.length} 个工具 · 已显示 $shown 个',
                              style: const TextStyle(color: consoleMuted),
                            ),
                          ],
                        ),
                        if (widget.canEdit && data['directory'] is Map)
                          OutlinedButton.icon(
                            onPressed: () => showDialog<bool>(
                              context: context,
                              barrierDismissible: false,
                              builder: (_) => AdminDirectoryEditor(
                                api: widget.api,
                                directory: Json.from(data['directory']),
                                save: (body) =>
                                    widget.write('/tool-directory', body),
                              ),
                            ),
                            icon: const Icon(Icons.view_list_outlined),
                            label: const Text('编辑创作工具目录'),
                          ),
                        if (widget.canEdit && tools.isNotEmpty)
                          FilledButton.icon(
                            onPressed: () => editor(data),
                            icon: const Icon(Icons.edit_outlined, size: 17),
                            label: const Text('编辑定价草稿'),
                          ),
                      ],
                    ),
                  ),
                  if (data['prices'] == null)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Text('尚无已发布的定价版本。'),
                    ),
                  for (final t in tools) ...[
                    const Divider(),
                    ExpansionTile(
                      key: PageStorageKey('pricing-${t['id']}'),
                      maintainState: false,
                      title: Text(
                        t['name'],
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text("${t['id']} · ${_toolSummary(t)}"),
                      leading: Semantics(
                        label: '${t['name']}前端显示',
                        child: Switch.adaptive(
                          value: t['visible'] == true,
                          onChanged: !widget.canEdit || changing != null
                              ? null
                              : (v) => toggle(t, v),
                        ),
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      children: [
                        if (t['id'] == 'elements')
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '生成记录中的高清重绘和指令编辑单独计价，可在对应规则中关闭报价。',
                              style: TextStyle(
                                color: consoleMuted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        for (final op in _catalogRows(t['billableOperations']))
                          _PriceLine(
                            label: op['label'] ?? op['operation'],
                            caption:
                                '按${op['unit']}计费 · ${_priceSource(op['source'])}',
                            amount: _unitPrice(
                              op['unitPrice'],
                              op['enabled'] == true,
                            ),
                          ),
                        if (widget.canEdit)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => editor(data, t['id']),
                              child: const Text('调整此工具定价'),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            );
          },
        ),
    ],
  );
}

class _PriceLine extends StatelessWidget {
  const _PriceLine({
    required this.label,
    required this.caption,
    required this.amount,
    this.onTap,
  });
  final String label, caption, amount;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  caption,
                  style: const TextStyle(color: consoleMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 2,
            child: Text(
              amount,
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: consoleGreen,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (onTap != null)
            const Icon(Icons.chevron_right, size: 17, color: consoleMuted),
        ],
      ),
    ),
  );
}

class _PriceEditor extends StatefulWidget {
  const _PriceEditor({
    required this.catalog,
    required this.toolId,
    required this.save,
  });
  final Json catalog;
  final String? toolId;
  final Future<void> Function(List<Json>) save;
  @override
  State<_PriceEditor> createState() => _PriceEditorState();
}

class _PriceEditorState extends State<_PriceEditor> {
  late final tools = _catalogRows(widget.catalog['tools']);
  late final rules = _catalogRows(widget.catalog['prices']?['rules']);
  late String toolId = widget.toolId ?? tools.first['id'];
  String error = '';
  bool saving = false;
  Json? rule(String key) => rules
      .where((r) => r['toolId'] == toolId && r['operation'] == key)
      .firstOrNull;
  Json? effective(String key) =>
      rule(key) ??
      (toolId == 'elements' && key == 'preview_edit'
          ? rule('preview_hd')
          : null) ??
      rule('*');

  Future<void> edit(Json op) async {
    final key = op['operation'] as String,
        original = rule(key),
        value = effective(key);
    final edited = await showDialog<Json>(
      context: context,
      builder: (_) =>
          _UnitPriceDialog(op: op, value: value, canRemove: original != null),
    );
    if (!mounted || edited == null) return;
    setState(() {
      if (original != null) rules.remove(original);
      if (edited.isNotEmpty)
        rules.add({'toolId': toolId, 'operation': key, ...edited});
      error = '';
    });
  }

  Future<void> save() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = '';
    });
    try {
      await widget.save(rules);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          saving = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = tools.firstWhere((t) => t['id'] == toolId);
    final ops = _catalogRows(t['billableOperations']);
    final defaultOp = {
      'operation': '*',
      'label': '工具默认单价',
      'unit': '应用于未单独定价的计费项',
    };
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: const Text('编辑定价草稿'),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: toolId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '工具'),
                  items: [
                    for (final tool in tools)
                      DropdownMenuItem(
                        value: tool['id'] as String,
                        child: Text(tool['name']),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (id) => setState(() => toolId = id!),
                ),
                const SizedBox(height: 12),
                const Text(
                  '按报价中的交付数量累计积分。保存后，在「定价版本」发布草稿才会生效。',
                  style: TextStyle(color: consoleMuted),
                ),
                const Divider(height: 20),
                for (final op in [defaultOp, ...ops])
                  Builder(
                    builder: (_) {
                      final key = op['operation'] as String,
                          value = effective(key),
                          own = rule(key);
                      final inherited = value == null
                          ? '未定价'
                          : own != null
                          ? '独立定价'
                          : value['operation'] == '*'
                          ? '工具默认价'
                          : '沿用历史规则';
                      return _PriceLine(
                        label: op['label'] ?? key,
                        caption: key == '*'
                            ? op['unit']
                            : '按${op['unit']}计费 · $inherited',
                        amount: _unitPrice(
                          op['analysisOnly'] == true && value != null
                              ? '0'
                              : value?['unitPrice'],
                          value?['enabled'] == true,
                        ),
                        onTap: saving ? null : () => edit(op),
                      );
                    },
                  ),
                if (error.isNotEmpty)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: saving || rules.isEmpty ? null : save,
            child: Text(saving ? '保存中…' : '保存草稿'),
          ),
        ],
      ),
    );
  }
}

class _UnitPriceDialog extends StatefulWidget {
  const _UnitPriceDialog({
    required this.op,
    required this.value,
    required this.canRemove,
  });
  final Json op;
  final Json? value;
  final bool canRemove;
  @override
  State<_UnitPriceDialog> createState() => _UnitPriceDialogState();
}

class _UnitPriceDialogState extends State<_UnitPriceDialog> {
  late final amount = TextEditingController(
    text: widget.op['analysisOnly'] == true
        ? '0'
        : widget.value == null
        ? ''
        : hundredths(widget.value!['unitPrice']),
  );
  late bool enabled = widget.value?['enabled'] != false;
  String? error;
  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  void apply() {
    try {
      final units = toUnits(amount.text.trim());
      if (!RegExp(r'^(0|[1-9]\d{0,11})$').hasMatch(units))
        throw const FormatException('请输入有效的非负积分数，最多两位小数。');
      Navigator.pop(context, {'unitPrice': units, 'enabled': enabled});
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.op['label']),
    content: SizedBox(
      width: 370,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: StudioStyle.groupGap,
          children: [
            TextField(
              controller: amount,
              autofocus: widget.op['analysisOnly'] != true,
              readOnly: widget.op['analysisOnly'] == true,
              decoration: InputDecoration(
                labelText: '积分单价',
                helperText: widget.op['operation'] == '*'
                    ? widget.op['unit']
                    : '每${widget.op['unit']}消耗的积分',
                errorText: error,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('允许报价'),
              value: enabled,
              onChanged: (v) => setState(() => enabled = v),
            ),
            if (widget.canRemove)
              TextButton(
                onPressed: () => Navigator.pop(context, <String, dynamic>{}),
                child: Text(
                  widget.op['operation'] == '*' ? '移除默认单价' : '移除独立规则',
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: apply, child: const Text('应用到草稿')),
    ],
  );
}

class _VersionPrices extends StatelessWidget {
  const _VersionPrices(this.version, this.catalog);
  final Json version;
  final Future<dynamic> catalog;
  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: catalog,
    builder: (context, result) {
      final byId = {
        for (final t in _catalogRows(result.data?['tools'])) t['id']: t,
      };
      final rules = _catalogRows(version['rules']);
      final ids = rules.map((r) => r['toolId']).toSet();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Properties({...version}..remove('rules')),
          const SizedBox(height: 16),
          Text(
            '本版本计价规则 · ${rules.length} 项',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (ids.isNotEmpty) const SizedBox(height: StudioStyle.itemGap),
          for (final id in ids)
            StudioListRow(
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                childrenPadding: const EdgeInsets.symmetric(horizontal: 16),
                title: Text(byId[id]?['name'] ?? id),
                children: [
                  for (final r in rules.where((r) => r['toolId'] == id))
                    Builder(
                      builder: (_) {
                        final op = _catalogRows(byId[id]?['billableOperations'])
                            .where((op) => op['operation'] == r['operation'])
                            .firstOrNull;
                        return _PriceLine(
                          label: r['operation'] == '*'
                              ? '工具默认单价'
                              : op?['label'] ?? r['operation'],
                          caption: op == null ? '按报价交付项计费' : '按${op['unit']}计费',
                          amount: _unitPrice(
                            r['unitPrice'],
                            r['enabled'] == true,
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
        ],
      );
    },
  );
}
