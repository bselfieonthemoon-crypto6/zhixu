import 'package:material_ui/material_ui.dart';
import 'admin_console.dart';
import 'studio_api.dart';

class AdminEffectiveRules extends StatefulWidget {
  const AdminEffectiveRules({
    super.key,
    required this.api,
    required this.version,
    required this.open,
  });
  final StudioApi api;
  final int version;
  final ValueChanged<String> open;
  @override
  State<AdminEffectiveRules> createState() => _AdminEffectiveRulesState();
}

class _AdminEffectiveRulesState extends State<AdminEffectiveRules> {
  late Future<dynamic> rules = load();
  String query = '';
  int page = 0;
  static const pageSize = 16;
  Future<dynamic> load() => widget.api.get('/admin/effective-rules');

  @override
  void didUpdateWidget(AdminEffectiveRules oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version != widget.version || oldWidget.api != widget.api) {
      rules = load();
      page = 0;
    }
  }

  @override
  Widget build(BuildContext context) => ConsolePanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          decoration: const InputDecoration(
            labelText: '搜索规则、工具 ID、来源或生效值',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (text) => setState(() {
            query = text.trim().toLowerCase();
            page = 0;
          }),
        ),
        const SizedBox(height: 14),
        FutureBuilder<dynamic>(
          future: rules,
          builder: (context, snapshot) {
            if (snapshot.hasError)
              return Column(
                children: [
                  Text('读取规则失败 · ${snapshot.error}'),
                  TextButton(
                    onPressed: () => setState(() {
                      rules = load();
                    }),
                    child: const Text('重试'),
                  ),
                ],
              );
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final matches = (snapshot.data['items'] as List)
                .cast<Map>()
                .where(
                  (row) => ['key', 'title', 'scope', 'value', 'source'].any(
                    (key) => row[key].toString().toLowerCase().contains(query),
                  ),
                )
                .toList();
            if (matches.isEmpty) return const Text('没有匹配的规则');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('共 ${matches.length} 条规则'),
                for (final row
                    in matches.skip(page * pageSize).take(pageSize)) ...[
                  const Divider(),
                  Text(
                    row['title'],
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  SelectableText(row['value']),
                  Text(
                    '${row['scope']} · ${row['source']}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  SelectableText(
                    row['key'],
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (row['updatedAt'] != null)
                    Text(
                      '最近修改 ${DateTime.tryParse(row['updatedAt'])?.toLocal().toString().split('.').first ?? row['updatedAt']}'
                      '${row['updatedBy'] == null ? '' : ' · 操作人 ${row['updatedBy']}'}',
                    ),
                  if (row['editor'] case final String editor)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => widget.open(editor),
                        child: const Text('前往管理入口'),
                      ),
                    ),
                ],
                if (matches.length > pageSize)
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      IconButton(
                        tooltip: '上一页',
                        onPressed: page == 0
                            ? null
                            : () => setState(() => page--),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text(
                        '${page + 1} / ${(matches.length / pageSize).ceil()}',
                      ),
                      IconButton(
                        tooltip: '下一页',
                        onPressed: (page + 1) * pageSize >= matches.length
                            ? null
                            : () => setState(() => page++),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}
