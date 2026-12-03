import 'studio_select.dart';
import 'dart:async';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'record_pager.dart';
import 'dialog_buttons.dart';
import 'studio_api.dart';
import 'studio_theme.dart';

class PoseReference {
  const PoseReference(
    this.id,
    this.name,
    this.angle,
    this.category, [
    this.imageVersion = '',
  ]);
  final String id, name, angle, category;
  final String imageVersion;
  String get label => '$name · $angle';
  factory PoseReference.fromMap(Map data) => PoseReference(
    data['id'],
    data['name'],
    data['angle'],
    data['category'],
    data['imageVersion'] ?? '',
  );
}

class PoseLibraryPage extends StatefulWidget {
  const PoseLibraryPage({
    super.key,
    required this.api,
    this.selectedId,
    this.initialSelection,
  });
  final StudioApi api;
  final String? selectedId;
  final Map<String, String>? initialSelection;

  static Future<Map<String, String>?> pickMultiple(
    BuildContext context,
    StudioApi api,
    Map<String, String> selected,
  ) => Navigator.of(context).push<Map<String, String>>(
    MaterialPageRoute(
      builder: (_) => PoseLibraryPage(api: api, initialSelection: selected),
    ),
  );

  static Future<PoseReference?> pick(
    BuildContext context,
    StudioApi api, {
    String? selectedId,
  }) => Navigator.of(context).push<PoseReference>(
    MaterialPageRoute(
      builder: (_) => PoseLibraryPage(api: api, selectedId: selectedId),
    ),
  );
  @override
  State<PoseLibraryPage> createState() => _PoseLibraryState();
}

class _PoseLibraryState extends State<PoseLibraryPage> {
  late final selected = Map<String, String>.of(widget.initialSelection ?? {});
  final search = TextEditingController();
  Timer? debounce;
  int revision = 0, page = 0, total = 0;
  bool busy = true;
  String? error;
  final filters = {'series': '', 'category': '', 'angle': ''};
  Map<String, List<String>> options = {};
  List<PoseReference> rows = [];
  @override
  void initState() {
    super.initState();
    load(0);
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> load(int index) async {
    debounce?.cancel();
    final token = ++revision;
    setState(() {
      busy = true;
      error = null;
      rows = [];
      page = index;
    });
    try {
      final query = Uri(
        queryParameters: {
          'page': '${index + 1}',
          'q': search.text.trim(),
          ...filters,
        },
      ).query;
      final result = await widget.api.get('/catalog/poses?$query');
      if (!mounted || token != revision) return;
      setState(() {
        total = result['total'];
        rows = [for (final row in result['items']) PoseReference.fromMap(row)];
        options = {
          for (final entry in {
            'series': 'series',
            'category': 'categories',
            'angle': 'angles',
          }.entries)
            entry.key: List<String>.from(result[entry.value]),
        };
      });
    } catch (e) {
      if (mounted && token == revision) setState(() => error = e.toString());
    } finally {
      if (mounted && token == revision) setState(() => busy = false);
    }
  }

  Future<void> choose(PoseReference pose) async {
    if (widget.initialSelection != null) {
      if (!selected.containsKey(pose.id) && selected.length >= 6) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('最多选择 6 个动作，可先取消一个')));
        return;
      }
      setState(() {
        if (selected.containsKey(pose.id)) {
          selected.remove(pose.id);
        } else {
          selected[pose.id] = pose.label;
        }
      });
      return;
    }
    final apply = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(pose.name),
        content: SizedBox(
          width: 320,
          child: AspectRatio(
            aspectRatio: 3 / 4,
            child: _PoseImage(api: widget.api, pose: pose, original: true),
          ),
        ),
        actions: [
          DialogButtons(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('返回'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text('使用${pose.angle}姿势'),
              ),
            ],
          ),
        ],
      ),
    );
    if (mounted && apply == true) Navigator.pop(context, pose);
  }

  Widget buildToolbar(BuildContext context, BoxConstraints box) {
    final facets = [
      if ((options['series']?.length ?? 0) > 1)
        ('series', '体系', Icons.layers_outlined),
      ('category', '分类', Icons.grid_view_rounded),
      ('angle', '视角', Icons.view_in_ar_outlined),
    ];
    final width = box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
    final singleRow = width >= 300 + facets.length * 160;
    final showIcons = singleRow || width / facets.length >= 140;
    final searchField = TextField(
      controller: search,
      maxLength: 120,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search),
        hintText: '搜索姿势、分类或编号',
        counterText: '',
        suffixIcon: search.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清空搜索',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () {
                  search.clear();
                  load(0);
                },
              ),
      ),
      onChanged: (_) {
        debounce?.cancel();
        ++revision;
        setState(() {
          busy = true;
          rows = [];
        });
        debounce = Timer(const Duration(milliseconds: 280), () => load(0));
      },
    );
    final selectors = Row(
      spacing: StudioStyle.itemGap,
      children: [
        for (final (key, name, icon) in facets)
          Expanded(
            child: StudioSelect<String>.field(
              key: ValueKey(key),
              initialValue: filters[key],
              decoration: InputDecoration(
                fillColor: filters[key]!.isEmpty ? null : StudioStyle.lilacSoft,
                prefixIcon: showIcons ? Icon(icon, size: 18) : null,
                prefixIconConstraints: const BoxConstraints(minWidth: 40),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                constraints: const BoxConstraints(
                  minHeight: kMinInteractiveDimension,
                ),
              ),
              items: [
                DropdownMenuItem(value: '', child: Text('全部$name')),
                for (final v in options[key] ?? <String>[])
                  DropdownMenuItem(
                    value: v,
                    child: Text(v, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) {
                filters[key] = value ?? '';
                load(0);
              },
            ),
          ),
      ],
    );
    if (singleRow) {
      return Row(
        spacing: StudioStyle.groupGap,
        children: [
          Expanded(flex: 2, child: searchField),
          Expanded(flex: facets.length, child: selectors),
        ],
      );
    }
    return Column(
      spacing: StudioStyle.itemGap,
      children: [searchField, selectors],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('姿势库')),
    bottomNavigationBar: widget.initialSelection == null
        ? null
        : SafeArea(
            minimum: const EdgeInsets.all(12),
            child: FilledButton(
              onPressed: () => Navigator.pop(context, selected),
              child: Text('确认选择（${selected.length}/6）'),
            ),
          ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: StudioPanel(
                  padding: const EdgeInsets.all(12),
                  child: LayoutBuilder(builder: buildToolbar),
                ),
              ),
              Expanded(
                child: busy
                    ? const Center(child: CircularProgressIndicator.adaptive())
                    : error != null
                    ? Center(
                        child: TextButton.icon(
                          onPressed: () => load(page),
                          icon: const Icon(Icons.refresh),
                          label: const Text('加载失败，点击重试'),
                        ),
                      )
                    : rows.isEmpty
                    ? Center(
                        child: Text(
                          search.text.isEmpty &&
                                  filters.values.every((v) => v.isEmpty)
                              ? '姿势库暂无素材'
                              : '没有匹配的姿势',
                        ),
                      )
                    : LayoutBuilder(
                        builder: (c, box) {
                          final columns = (box.maxWidth / 155).floor().clamp(
                            2,
                            6,
                          );
                          final w =
                              (box.maxWidth - 32 - 10 * (columns - 1)) /
                              columns;
                          return GridView.builder(
                            key: ValueKey(revision),
                            padding: const EdgeInsets.all(16),
                            itemCount: rows.length,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 10,
                                  mainAxisExtent:
                                      w / StudioStyle.thumbnailAspect +
                                      MediaQuery.textScalerOf(c).scale(46) +
                                      12,
                                ),
                            itemBuilder: (_, i) {
                              final row = rows[i];
                              return Material(
                                borderRadius: BorderRadius.circular(14),
                                clipBehavior: Clip.antiAlias,
                                color: StudioStyle.surface,
                                child: InkWell(
                                  onTap: () => choose(row),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      AspectRatio(
                                        aspectRatio:
                                            StudioStyle.thumbnailAspect,
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            _PoseImage(
                                              key: ValueKey((
                                                row.id,
                                                row.imageVersion,
                                              )),
                                              api: widget.api,
                                              pose: row,
                                            ),
                                            if (row.id == widget.selectedId ||
                                                selected.containsKey(row.id))
                                              const Align(
                                                alignment: Alignment.topRight,
                                                child: Icon(
                                                  Icons.check_circle,
                                                  color: StudioStyle.ink,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 6,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              row.name,
                                              style: Theme.of(
                                                c,
                                              ).textTheme.titleSmall,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            Text(
                                              '${row.category} · ${row.angle}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(c)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color: StudioStyle.muted,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
              ),
              if (!busy && error == null)
                RecordPager(
                  page: page,
                  hasNext: (page + 1) * recordPageSize < total,
                  onPrevious: () => load(page - 1),
                  onNext: () => load(page + 1),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PoseImage extends StatefulWidget {
  const _PoseImage({
    super.key,
    required this.api,
    required this.pose,
    this.original = false,
  });
  final StudioApi api;
  final PoseReference pose;
  final bool original;
  @override
  State<_PoseImage> createState() => _PoseImageState();
}

class _PoseImageState extends State<_PoseImage> {
  Future<Uint8List> fetch() {
    final pose = widget.pose;
    final path =
        '/catalog/poses/${pose.id}/${widget.original ? 'original' : 'preview'}';
    return widget.api.bytes(
      Uri(
        path: path,
        queryParameters: pose.imageVersion.isEmpty
            ? null
            : {'v': pose.imageVersion},
      ).toString(),
    );
  }

  late Future<Uint8List> data = fetch();
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: data,
    builder: (_, s) {
      if (s.hasData)
        return Image.memory(
          s.data!,
          fit: widget.original ? BoxFit.contain : StudioStyle.thumbnailFit,
        );
      if (s.hasError)
        return Center(
          child: IconButton(
            tooltip: '重新加载图片',
            onPressed: () => setState(() => data = fetch()),
            icon: const Icon(Icons.refresh),
          ),
        );
      return const Center(child: Icon(Icons.image_outlined));
    },
  );
}
