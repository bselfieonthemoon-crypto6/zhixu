import '../record_pager.dart';
import '../management_widgets.dart';
import 'package:material_ui/material_ui.dart';
import '../account_controls.dart' show InputSpec, collectFields;
import '../dialog_buttons.dart';
import '../studio_api.dart';
import '../studio_theme.dart';
import 'draft.dart';

Future<bool> saveStudioPrompt(
  BuildContext context,
  StudioApi api,
  String text, {
  String name = '',
}) async {
  final fields = await collectFields(context, '保存常用提示词', [
    InputSpec('name', '提示词名称', initial: name),
    InputSpec('text', '内容', initial: text, multiline: true),
  ], submit: '保存');
  if (fields == null || !context.mounted) return false;
  try {
    await api.post('/me/prompt-library', fields);
    if (context.mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已加入提示词库')));
    return true;
  } catch (e) {
    if (context.mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('保存失败：$e')));
    return false;
  }
}

class StudioPromptActions extends StatelessWidget {
  const StudioPromptActions({
    super.key,
    required this.api,
    required this.text,
    required this.apply,
  });
  final StudioApi api;
  final String text;
  final ValueChanged<String> apply;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: StudioStyle.itemGap,
    children: [
      TextButton.icon(
        onPressed: () async {
          final selected = await showDialog<String>(
            context: context,
            builder: (_) => _PromptLibrary(api),
          );
          if (selected != null && context.mounted) apply(selected);
        },
        icon: const Icon(Icons.library_books_outlined, size: 18),
        label: const Text('常用提示词'),
      ),
      TextButton.icon(
        onPressed: text.trim().isEmpty
            ? null
            : () => saveStudioPrompt(context, api, text),
        icon: const Icon(Icons.bookmark_add_outlined, size: 18),
        label: const Text('保存提示词'),
      ),
    ],
  );
}

Future<Json> fetchPromptPage(StudioApi api, String query, int page) async =>
    Json.from(
      await api.get(
        Uri(
          path: '/me/prompt-library',
          queryParameters: {'page': '${page + 1}', 'q': query},
        ).toString(),
      ),
    );

class _PromptLibrary extends StatefulWidget {
  const _PromptLibrary(this.api);
  final StudioApi api;
  @override
  State<_PromptLibrary> createState() => _PromptLibraryState();
}

class _PromptLibraryState extends State<_PromptLibrary> {
  int page = 0;
  String query = '';
  final searchText = TextEditingController();
  late Future<Json> items = fetchPromptPage(widget.api, query, page);
  void load(int index) => setState(() {
    page = index;
    items = fetchPromptPage(widget.api, query, page);
  });
  @override
  void dispose() {
    searchText.dispose();
    super.dispose();
  }

  Future<void> remove(Json item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除提示词'),
        content: Text('删除「${item['name']}」？'),
        actions: [
          DialogButtons(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('删除'),
              ),
            ],
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.delete(
        '/me/prompt-library/${Uri.encodeComponent(item['id'] as String)}',
      );
      if (mounted) load(0);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('删除失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('常用提示词'),
    content: SizedBox(
      width: 420,
      height: MediaQuery.sizeOf(context).height * .4,
      child: Column(
        spacing: StudioStyle.itemGap,
        children: [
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
          Expanded(
            child: FutureBuilder<Json>(
              future: items,
              builder: (_, snapshot) {
                if (snapshot.hasError)
                  return Center(
                    child: TextButton(
                      onPressed: () => load(page),
                      child: const Text('加载失败，点击重试'),
                    ),
                  );
                if (snapshot.connectionState != ConnectionState.done ||
                    !snapshot.hasData)
                  return const Center(
                    child: CircularProgressIndicator.adaptive(),
                  );
                final choices = records(snapshot.data!['items']);
                if (choices.isEmpty)
                  return Center(
                    child: Text(query.isEmpty ? '暂无常用提示词' : '没有匹配的提示词'),
                  );
                return Column(
                  children: [
                    Expanded(
                      child: ListView.builder(
                        itemCount: choices.length,
                        itemBuilder: (c, i) {
                          final item = choices[i];
                          return StudioListRow(
                            child: ListTile(
                              title: Text(item['name']),
                              subtitle: Text(
                                item['text'],
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => Navigator.pop(context, item['text']),
                              trailing: IconButton(
                                tooltip: '删除提示词',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => remove(item),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    RecordPager(
                      page: page,
                      hasNext: snapshot.data!['hasNext'] == true,
                      onPrevious: () => load(page - 1),
                      onNext: () => load(page + 1),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      DialogButtons(
        children: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    ],
  );
}
