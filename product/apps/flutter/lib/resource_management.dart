import 'workbench/prompt_library.dart' show fetchPromptPage;
import 'management_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'dialog_buttons.dart';
import 'record_pager.dart';
import 'studio_api.dart';
import 'studio_select.dart';
import 'studio_theme.dart';

typedef ResourceRow = Map<String, dynamic>;

enum ResourceKind {
  styles('款式管理', '归档款式与关联图片', Icons.checkroom, Color(0xff167c9a)),
  materials('素材管理', '管理素材分类与图片', Icons.collections_outlined, Color(0xff21866b)),
  prompts('提示词管理', '整理创作中常用的提示词', Icons.chat_bubble_outline, Color(0xff7960b4)),
  briefs(
    '设计 Brief 管理',
    '保存品牌定位、目标客群与设计要求',
    Icons.assignment_outlined,
    Color(0xffb46b22),
  ),
  genes(
    '系列基因库管理',
    '沉淀可复用的廓形、配色与面料特征',
    Icons.layers_outlined,
    Color(0xffb44f75),
  );

  const ResourceKind(this.title, this.description, this.icon, this.color);
  final String title, description;
  final IconData icon;
  final Color color;
}

class ResourceHub extends StatelessWidget {
  const ResourceHub({super.key, required this.open});
  final ValueChanged<ResourceKind> open;
  @override
  Widget build(BuildContext context) => ListView(
    padding: StudioStyle.pageInsets(context),
    children: [
      const StudioPageHeading('资源管理'),
      const SizedBox(height: 16),
      for (final kind in ResourceKind.values)
        StudioListRow(
          child: ListTile(
            leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: kind.color.withValues(alpha: .10),
              ),
              child: Icon(kind.icon, color: kind.color),
            ),
            title: Text(kind.title),
            subtitle: Text(kind.description),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(kind),
          ),
        ),
    ],
  );
}

class ResourceLibrary extends StatefulWidget {
  const ResourceLibrary({
    super.key,
    required this.api,
    required this.kind,
    this.picking = false,
  }) : geneDialog = false,
       selectedGeneId = null,
       selectedGeneName = '';
  const ResourceLibrary.genePicker({
    super.key,
    required this.api,
    this.selectedGeneId,
    this.selectedGeneName = '',
  }) : kind = ResourceKind.genes,
       picking = true,
       geneDialog = true;
  final bool geneDialog;
  final String? selectedGeneId;
  final String selectedGeneName;
  final StudioApi api;
  final ResourceKind kind;
  final bool picking;
  @override
  State<ResourceLibrary> createState() => _ResourceLibraryState();
}

class _ResourceLibraryState extends State<ResourceLibrary> {
  final searchText = TextEditingController();
  @override
  void dispose() {
    searchText.dispose();
    super.dispose();
  }

  String query = '';
  int page = 0;
  bool get prompt => widget.kind == ResourceKind.prompts;
  String get noun => switch (widget.kind) {
    ResourceKind.prompts => '提示词',
    ResourceKind.briefs => '设计 Brief',
    _ => '系列基因',
  };
  String get path => prompt
      ? '/me/prompt-library'
      : '/me/design-resources/${widget.kind.name}';
  late Future<ResourceRow> result = fetch();
  Future<ResourceRow> fetch() async {
    if (!prompt)
      return Map<String, dynamic>.from(
        await widget.api.get(
          Uri(
            path: path,
            queryParameters: {
              'page': '${page + 1}',
              'q': query,
              'includePresets': '1',
            },
          ).toString(),
        ),
      );
    final response = await fetchPromptPage(widget.api, query, page);
    return {
      ...response,
      'fields': [
        {'id': 'text', 'label': '提示词内容', 'maxLength': 20000},
      ],
    };
  }

  void load(int index) {
    setState(() {
      page = index;
      result = fetch();
    });
  }

  Future<void> edit(
    List fields, [
    ResourceRow? item,
    bool copying = false,
  ]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ResourceEditor(
        api: widget.api,
        path: path,
        fields: fields,
        prompt: prompt,
        noun: noun,
        item: item,
        copying: copying,
      ),
    );
    if (saved == true && mounted) load(0);
  }

  bool allows(ResourceRow item, String action) => prompt
      ? const {'view', 'edit', 'delete', 'apply'}.contains(action)
      : (item['actions'] as List? ?? []).contains(action);

  Future<void> viewResource(List fields, ResourceRow item) async {
    final preset = item['isPreset'] == true;
    bool saving = false;
    String? error;
    final editRequested = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => PopScope(
          canPop: !saving,
          child: AlertDialog(
            title: Text(item['name']),
            content: _ResourceDialogFields(
              children: [
                for (final f in fields)
                  if ((item['fields'] as Map).containsKey(f['id']))
                    InputDecorator(
                      isEmpty: false,
                      decoration: InputDecoration(
                        labelText: f['label'],
                        suffixIcon:
                            allows(item, 'setPersonalLocks') &&
                                f['personalLock'] == true
                            ? IconButton(
                                tooltip: item['locks']?[f['id']] == false
                                    ? '个人偏好：锁定${f['label']}'
                                    : '个人偏好：解除锁定${f['label']}',
                                icon: Icon(
                                  item['locks']?[f['id']] == false
                                      ? Icons.lock_open_outlined
                                      : Icons.lock_outline,
                                ),
                                onPressed: saving
                                    ? null
                                    : () async {
                                        final locked =
                                            item['locks']?[f['id']] == false;
                                        update(() {
                                          saving = true;
                                          error = null;
                                        });
                                        try {
                                          final reply = await widget.api.patch(
                                            '$path/${item['id']}/locks',
                                            {
                                              'field': f['id'],
                                              'locked': locked,
                                            },
                                          );
                                          item['locks'] = reply['locks'];
                                        } catch (e) {
                                          error = '锁定设置保存失败：$e';
                                        }
                                        if (ctx.mounted)
                                          update(() => saving = false);
                                      },
                              )
                            : null,
                      ),
                      child: Text(
                        item['fields'][f['id']],
                        style: Theme.of(ctx).textTheme.bodyLarge,
                      ),
                    ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
              ],
            ),
            actions: [
              DialogButtons(
                children: [
                  TextButton(
                    onPressed: saving ? null : () => Navigator.pop(ctx),
                    child: const Text('关闭'),
                  ),
                  if (allows(item, 'edit') || allows(item, 'copy'))
                    FilledButton(
                      onPressed: saving ? null : () => Navigator.pop(ctx, true),
                      child: Text(
                        allows(item, 'edit')
                            ? '编辑'
                            : preset
                            ? '基于预设新建'
                            : '复制',
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && editRequested == true)
      await edit(fields, item, !allows(item, 'edit'));
  }

  Future<void> remove(ResourceRow item) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('删除$noun'),
        content: Text('确定删除「${item['name']}」？'),
        actions: [
          DialogButtons(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(c).colorScheme.error,
                  foregroundColor: Theme.of(c).colorScheme.onError,
                ),
                onPressed: () => Navigator.pop(c, true),
                child: const Text('删除'),
              ),
            ],
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await widget.api.delete('$path/${item['id']}');
      if (mounted) load(0);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('删除失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = ListView(
      padding: widget.geneDialog
          ? EdgeInsets.zero
          : StudioStyle.pageInsets(context),
      children: [
        if (!widget.picking) StudioPageHeading(widget.kind.title),
        const SizedBox(height: 12),
        ResourceSearchField(
          controller: searchText,
          label: '搜索名称或内容',
          maxLength: 200,
          onSearch: (value) {
            if (query == value) return;
            query = value;
            load(0);
          },
        ),
        const SizedBox(height: 12),
        if (widget.geneDialog)
          StudioListRow(
            child: ListTile(
              title: const Text('无'),
              trailing: widget.selectedGeneName.isEmpty
                  ? const Icon(Icons.check)
                  : null,
              onTap: () =>
                  Navigator.pop<({ResourceRow? gene})>(context, (gene: null)),
            ),
          ),
        FutureBuilder<ResourceRow>(
          future: result,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done)
              return const Center(child: CircularProgressIndicator.adaptive());
            if (snap.hasError)
              return TextButton(
                onPressed: () => load(page),
                child: Text('加载失败，点击重试'),
              );
            final data = snap.requireData,
                fields = data['fields'] as List,
                items = data['items'] as List;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!widget.picking)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: () => edit(fields),
                      icon: const Icon(Icons.add),
                      label: Text('新建$noun'),
                    ),
                  ),
                const SizedBox(height: 12),
                if (items.isEmpty)
                  StudioPanel(
                    child: Text(query.isEmpty ? '暂无已保存的$noun' : '没有匹配的结果'),
                  ),
                for (final item in items.cast<ResourceRow>())
                  StudioListRow(
                    child: ListTile(
                      title: Text(
                        item['isPreset'] == true
                            ? "${item['name']} · 预设"
                            : item['name'],
                      ),
                      subtitle: Text(
                        prompt
                            ? item['text']
                            : (item['fields'] as Map).values.join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: !allows(item, widget.picking ? 'apply' : 'view')
                          ? null
                          : () => widget.geneDialog
                                ? Navigator.pop<({ResourceRow? gene})>(
                                    context,
                                    (gene: item),
                                  )
                                : widget.picking
                                ? Navigator.pop(context, item)
                                : !allows(item, 'edit') ||
                                      widget.kind == ResourceKind.genes
                                ? viewResource(fields, item)
                                : edit(fields, item),
                      trailing: widget.geneDialog
                          ? (widget.selectedGeneId != null
                                    ? item['id'] == widget.selectedGeneId
                                    : item['name'] == widget.selectedGeneName)
                                ? const Icon(Icons.check)
                                : null
                          : widget.picking
                          ? allows(item, 'apply')
                                ? const Icon(Icons.chevron_right)
                                : null
                          : item['isPreset'] == true && allows(item, 'copy')
                          ? IconButton(
                              tooltip: '基于预设新建',
                              icon: const Icon(Icons.copy_outlined),
                              onPressed: () => edit(fields, item, true),
                            )
                          : ![
                              'edit',
                              'copy',
                              'delete',
                            ].any((action) => allows(item, action))
                          ? null
                          : PopupMenuButton<String>(
                              tooltip: '更多操作',
                              onSelected: (v) => v == 'copy'
                                  ? edit(fields, item, true)
                                  : v == 'edit'
                                  ? edit(fields, item)
                                  : remove(item),
                              itemBuilder: (_) => [
                                if (allows(item, 'edit'))
                                  StudioMenuItem(
                                    value: 'edit',
                                    child: const Text('编辑'),
                                  ),
                                if (allows(item, 'copy'))
                                  const StudioMenuItem(
                                    value: 'copy',
                                    child: Text('复制'),
                                  ),
                                if (allows(item, 'delete'))
                                  StudioMenuItem(
                                    value: 'delete',
                                    child: const Text('删除'),
                                  ),
                              ],
                            ),
                    ),
                  ),
                RecordPager(
                  page: page,
                  hasNext: data['hasNext'] == true,
                  onPrevious: () => load(page - 1),
                  onNext: () => load(page + 1),
                ),
              ],
            );
          },
        ),
      ],
    );
    if (widget.geneDialog)
      return AlertDialog(
        title: const Text('选择系列基因'),
        content: SizedBox(
          width: 420,
          height: MediaQuery.sizeOf(context).height * .5,
          child: content,
        ),
        actions: [
          DialogButtons(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
            ],
          ),
        ],
      );
    return widget.picking
        ? Scaffold(
            appBar: AppBar(title: Text('选择$noun')),
            body: content,
          )
        : content;
  }
}

class _ResourceEditor extends StatefulWidget {
  const _ResourceEditor({
    required this.api,
    required this.path,
    required this.fields,
    required this.prompt,
    required this.noun,
    required this.copying,
    this.item,
  });
  final StudioApi api;
  final String path, noun;
  final bool prompt, copying;
  final List fields;
  final ResourceRow? item;
  @override
  State<_ResourceEditor> createState() => _ResourceEditorState();
}

class _ResourceEditorState extends State<_ResourceEditor> {
  late String name = widget.copying
      ? "${widget.item!['name']} 副本"
      : widget.item?['name'] ?? '';
  late final values = Map<String, String>.from(
    widget.prompt
        ? {'text': widget.item?['text'] ?? ''}
        : widget.item?['fields'] ?? {},
  );
  String? error;
  bool saving = false;
  Future<void> save() async {
    final fields = {
      for (final e in values.entries)
        if (e.value.trim().isNotEmpty) e.key: e.value.trim(),
    };
    if (name.trim().isEmpty || fields.isEmpty && widget.noun != '系列基因') {
      setState(() => error = name.trim().isEmpty ? '请填写名称' : '请至少填写一项内容');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final body = {
      'name': name.trim(),
      if (widget.copying &&
          widget.noun == '系列基因' &&
          widget.item?['locks'] != null)
        'locks': widget.item!['locks'],
      if (widget.prompt) 'text': fields['text'] else 'fields': fields,
    };
    try {
      if (widget.item == null || widget.copying) {
        await widget.api.post(widget.path, body);
      } else {
        await widget.api.patch('${widget.path}/${widget.item!['id']}', body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          error = '保存失败：$e';
          saving = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: Text(
        '${widget.item == null || widget.copying ? '新建' : '编辑'}${widget.noun}',
      ),
      content: _ResourceDialogFields(
        children: [
          TextFormField(
            initialValue: name,
            enabled: !saving,
            maxLength: 80,
            decoration: const InputDecoration(labelText: '名称'),
            onChanged: (v) => name = v,
          ),
          for (final f in widget.fields)
            if (f['options'] is List)
              StudioSelect<String>.field(
                initialValue: values[f['id']] ?? '',
                decoration: InputDecoration(labelText: f['label']),
                items: [
                  const DropdownMenuItem(value: '', child: Text('留空')),
                  for (final choice in f['options'])
                    DropdownMenuItem(
                      value: choice as String,
                      child: Text(choice),
                    ),
                ],
                onChanged: saving ? null : (v) => values[f['id']] = v ?? '',
              )
            else
              TextFormField(
                initialValue: values[f['id']] ?? '',
                enabled: !saving,
                maxLength: f['maxLength'] ?? 2000,
                minLines: widget.prompt ? 4 : 1,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: f['label'],
                  hintText: f['hint'],
                  counterText: '',
                ),
                onChanged: (v) => values[f['id']] = v,
              ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
      actions: [
        DialogButtons(
          children: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: saving ? null : save,
              child: Text(saving ? '保存中…' : '保存'),
            ),
          ],
        ),
      ],
    ),
  );
}

class _ResourceDialogFields extends StatelessWidget {
  const _ResourceDialogFields({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 460,
    child: SingleChildScrollView(
      padding: EdgeInsets.only(
        top: MediaQuery.textScalerOf(context).scale(StudioStyle.groupGap),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: StudioStyle.groupGap,
        children: children,
      ),
    ),
  );
}
