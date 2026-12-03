import 'dart:convert';
import 'tool_cover_image.dart';
import 'studio_api.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'account_controls.dart';
import 'dialog_buttons.dart';

class AdminDirectoryEditor extends StatefulWidget {
  const AdminDirectoryEditor({
    super.key,
    this.api,
    required this.directory,
    required this.save,
  });
  final StudioApi? api;
  final Json directory;
  final Future<void> Function(Json) save;
  @override
  State<AdminDirectoryEditor> createState() => _AdminDirectoryEditorState();
}

class _AdminDirectoryEditorState extends State<AdminDirectoryEditor> {
  late final List<Json> groups = [
    for (final g in widget.directory['categories'])
      {
        ...Json.from(g),
        'tools': [for (final t in g['tools']) Json.from(t)],
      },
  ];
  bool saving = false, dirty = false;
  String? error;
  void edit(VoidCallback fn) => setState(() {
    fn();
    dirty = true;
    error = null;
  });
  Future<void> category([Json? group]) async {
    final fields = await collectFields(
      context,
      group == null ? '新增类目' : '修改类目',
      [InputSpec('name', '类目名称', initial: group?['name'] ?? '')],
    );
    if (!mounted || fields == null) return;
    final name = fields['name']!;
    if (name.length > 60 ||
        groups.any((g) => g != group && g['name'] == name)) {
      setState(() => error = '类目名称须在 60 字内，且不能与现有类目重名');
      return;
    }
    edit(() {
      if (group == null) {
        groups.add({'id': const Uuid().v4(), 'name': name, 'tools': <Json>[]});
      } else {
        group['name'] = name;
      }
    });
  }

  Future<void> tool(Json group, Json item) async {
    final result = await collectFields(context, '编辑目录工具', [
      InputSpec('name', '工具名称', initial: item['name']),
      InputSpec('summary', '卡片简介', initial: item['summary']),
      InputSpec(
        'description',
        '详细描述',
        initial: item['description'],
        multiline: true,
      ),
      InputSpec(
        'aliases',
        '搜索别名（每行一个）',
        initial: (item['searchAliases'] as List? ?? []).join('\n'),
        multiline: true,
        optional: true,
      ),
      InputSpec(
        'group',
        '所属类目',
        initial: group['id'],
        choices: {
          for (final g in groups) g['id'] as String: g['name'] as String,
        },
      ),
    ], submit: '应用');
    if (result == null || !mounted) return;
    if (result['name']!.length > 60 ||
        result['summary']!.length > 160 ||
        result['description']!.length > 1000) {
      setState(() => error = '工具名称最多 60 字，卡片简介最多 160 字，详细描述最多 1000 字');
      return;
    }
    final aliases = (result['aliases'] ?? '')
        .split(RegExp(r'[\n，,]+'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet();
    if (aliases.length > 80 || aliases.any((value) => value.length > 60)) {
      setState(() => error = '最多可设置 80 个别名，每个别名最多 60 字');
      return;
    }
    edit(() {
      item['searchAliases'] = aliases.toList();
      for (final k in ['name', 'summary', 'description']) {
        item[k] = result[k];
      }
      if (result['group'] != group['id']) {
        (group['tools'] as List).remove(item);
        groups.firstWhere((g) => g['id'] == result['group'])['tools'].add(item);
      }
    });
  }

  Future<void> chooseCover(Json item) async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: '示例图',
            extensions: ['webp', 'png', 'jpeg', 'jpg'],
            mimeTypes: ['image/webp', 'image/png', 'image/jpeg'],
            uniformTypeIdentifiers: ['public.image'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      if (await file.length() > 2 * 1024 * 1024)
        throw const FormatException('请选择 2 MB 以内的图片');
      final data = await file.readAsBytes();
      if (!mounted) return;
      edit(() => item['coverUpload'] = base64Encode(data));
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Widget arrows(List<Json> items, int index) {
    Widget arrow(int delta) => IconButton(
      tooltip: delta < 0 ? '上移' : '下移',
      icon: Icon(
        delta < 0 ? Icons.arrow_upward : Icons.arrow_downward,
        size: 18,
      ),
      onPressed: index + delta < 0 || index + delta >= items.length
          ? null
          : () => edit(() {
              final entry = items.removeAt(index);
              items.insert(index + delta, entry);
            }),
    );
    return Row(mainAxisSize: MainAxisSize.min, children: [arrow(-1), arrow(1)]);
  }

  Future<void> publish() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.save({
        'revision': widget.directory['revision'],
        'categories': groups,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          saving = false;
        });
    }
  }

  Widget section(int index) {
    final group = groups[index], items = group['tools'] as List<Json>;
    return Card(
      child: ExpansionTile(
        key: PageStorageKey(group['id']),
        title: Text(group['name']),
        subtitle: Text('${items.length} 个工具'),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: () => category(group),
                  child: const Text('修改类目名称'),
                ),
                if (items.isEmpty)
                  TextButton(
                    onPressed: () => edit(() => groups.remove(group)),
                    child: const Text('移除空类目'),
                  ),
                arrows(groups, index),
              ],
            ),
          ),
          for (var i = 0; i < items.length; i++)
            ListTile(
              key: ValueKey(items[i]['id']),
              title: Text(items[i]['name']),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    items[i]['summary'],
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (items[i]['coverUpload'] case final String encoded)
                    Image.memory(
                      base64Decode(encoded),
                      width: 96,
                      height: 64,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Text('图片无法预览'),
                    ),
                  if (widget.api != null &&
                      items[i]['coverUpload'] == null &&
                      items[i]['cover'] is String)
                    SizedBox(
                      width: 96,
                      height: 64,
                      child: ToolCoverImage(
                        key: ValueKey(items[i]['cover']),
                        api: widget.api!,
                        digest: items[i]['cover'],
                        icon: Icons.image_outlined,
                      ),
                    ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: saving ? null : () => chooseCover(items[i]),
                        child: Text(
                          items[i]['cover'] != null ||
                                  items[i]['coverUpload'] != null
                              ? '更换示例图'
                              : '上传示例图',
                        ),
                      ),
                      if (items[i]['cover'] != null ||
                          items[i]['coverUpload'] != null)
                        TextButton(
                          onPressed: saving
                              ? null
                              : () => edit(() {
                                  items[i].remove('coverUpload');
                                  items[i]['cover'] = null;
                                }),
                          child: const Text('移除示例图'),
                        ),
                    ],
                  ),
                ],
              ),
              onTap: () => tool(group, items[i]),
              trailing: arrows(items, i),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: const Text('编辑创作工具目录'),
      content: SizedBox(
        width: 650,
        height: MediaQuery.sizeOf(context).height * .62,
        child: AbsorbPointer(
          absorbing: saving,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => category(),
                  icon: const Icon(Icons.add),
                  label: const Text('新增类目'),
                ),
              ),
              const Text('展开类目调整顺序，点击工具可编辑文案或移动到其他类目。'),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  itemCount: groups.length,
                  itemBuilder: (_, i) => section(i),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        DialogButtons(
          children: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: saving || !dirty ? null : publish,
              child: Text(saving ? '发布中…' : '发布目录'),
            ),
          ],
        ),
      ],
    ),
  );
}
