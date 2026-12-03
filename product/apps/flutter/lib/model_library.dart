import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dialog_buttons.dart';
import 'record_pager.dart';
import 'studio_api.dart';
import 'studio_select.dart';
import 'studio_theme.dart';

class _Portrait {
  final String id, name, region, gender, age;
  _Portrait.fromJson(Map<String, dynamic> row)
    : id = row['id'],
      name = row['name'],
      region = row['region'],
      gender = row['gender'],
      age = row['age'];
}

/// Opens the shared catalog and returns the full WebP for the caller's input slot.
Future<PickedFileData?> pickLibraryModel(
  BuildContext context,
  StudioApi api,
) async {
  final actor = api.signedIn ? (await api.get('/me'))['id'] as String : 'guest';
  if (!context.mounted) return null;
  return showDialog<PickedFileData>(
    context: context,
    builder: (_) => _ModelBook(api: api, accountId: actor),
  );
}

class _ModelBook extends StatefulWidget {
  const _ModelBook({required this.api, required this.accountId});
  final StudioApi api;
  final String accountId;
  @override
  State<_ModelBook> createState() => _ModelBookState();
}

class _ModelBookState extends State<_ModelBook> {
  static const filters = [
    {'all': '全部地区', 'asian': '亚洲', 'european': '欧洲', 'african': '非洲'},
    {'all': '全部性别', 'female': '女', 'male': '男'},
    {
      'all': '全部年龄',
      'infant': '婴儿',
      'child': '小童',
      'older-child': '大童',
      'teen': '青少年',
      'young': '青年',
      'middle': '中年',
      'senior': '老年',
    },
  ];
  final values = ['all', 'all', 'all'];
  Future<List<_Portrait>> loadCatalog() async {
    final response = await widget.api.get('/catalog/models');
    return (response['items'] as List)
        .cast<Map<String, dynamic>>()
        .map(_Portrait.fromJson)
        .toList();
  }

  late var models = loadCatalog();
  final images = <String, Future<Uint8List>>{};
  int page = 0;
  Future<Uint8List> image(_Portrait portrait) {
    final cached = images[portrait.id];
    if (cached != null) return cached;
    if (images.length >= recordPageSize) images.remove(images.keys.first);
    return images[portrait.id] = widget.api.bytes(
      '/catalog/models/${Uri.encodeComponent(portrait.id)}/image',
      maxBytes: 1024 * 1024,
    );
  }

  void turnPage(int index) => setState(() {
    page = index;
    selected = null;
  });
  bool choosing = false;
  Future<void> choose() async {
    final portrait = selected;
    if (portrait == null || choosing) return;
    setState(() => choosing = true);
    try {
      final bytes = await image(portrait);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(
          context,
          PickedFileData('${portrait.name}.webp', bytes, 'image/webp'),
        );
      }
    } catch (_) {
      images.remove(portrait.id);
      if (mounted) setState(() => notice = '模特图加载失败，请重试');
    } finally {
      if (mounted) setState(() => choosing = false);
    }
  }

  late final prefs = SharedPreferencesAsync();
  String get key => 'sketch.models.favorites.${widget.accountId}';
  Set<String> favorites = {};
  bool onlyFavorites = false, saving = true;
  String? notice;
  _Portrait? selected;
  @override
  void initState() {
    super.initState();
    loadFavorites();
  }

  Future<void> loadFavorites() async {
    try {
      final saved = await prefs.getStringList(key);
      if (mounted) setState(() => favorites = {...?saved});
    } catch (_) {
      if (mounted) setState(() => notice = '收藏读取失败');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> toggle(String id) async {
    final next = {...favorites};
    if (!next.remove(id)) next.add(id);
    setState(() => saving = true);
    try {
      await prefs.setStringList(key, next.toList());
      if (mounted)
        setState(() {
          favorites = next;
          notice = null;
          if (onlyFavorites && selected?.id == id && !next.contains(id))
            selected = null;
        });
    } catch (_) {
      if (mounted) setState(() => notice = '收藏保存失败');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720, maxHeight: 700),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '模特库',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                CloseButton(),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (int i = 0; i < filters.length; i++)
                  StudioSelect<String>(
                    value: values[i],
                    items: [
                      for (final e in filters[i].entries)
                        DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    onChanged: (v) {
                      if (v != null)
                        setState(() {
                          values[i] = v;
                          page = 0;
                          selected = null;
                        });
                    },
                  ),
                FilterChip(
                  label: const Text('仅收藏'),
                  selected: onlyFavorites,
                  onSelected: (v) => setState(() {
                    onlyFavorites = v;
                    page = 0;
                    selected = null;
                  }),
                ),
              ],
            ),
            if (notice != null) Text(notice!),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder(
                future: models,
                builder: (context, snapshot) {
                  if (snapshot.hasError)
                    return Center(
                      child: TextButton(
                        onPressed: () => setState(() => models = loadCatalog()),
                        child: const Text('模特库加载失败，点击重试'),
                      ),
                    );
                  if (!snapshot.hasData)
                    return const Center(child: CircularProgressIndicator());
                  final rows = snapshot.data!.where((row) {
                    return (values[0] == 'all' || values[0] == row.region) &&
                        (values[1] == 'all' || values[1] == row.gender) &&
                        (values[2] == 'all' || values[2] == row.age) &&
                        (!onlyFavorites || favorites.contains(row.id));
                  }).toList();
                  if (rows.isEmpty)
                    return const Center(child: Text('没有符合条件的模特'));
                  final current = page.clamp(
                    0,
                    (rows.length - 1) ~/ recordPageSize,
                  );
                  final visible = rows
                      .skip(current * recordPageSize)
                      .take(recordPageSize)
                      .toList();
                  return Column(
                    children: [
                      Expanded(
                        child: GridView.builder(
                          key: ValueKey((
                            current,
                            values.join(','),
                            onlyFavorites,
                          )),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 145,
                                mainAxisSpacing: 8,
                                crossAxisSpacing: 8,
                                childAspectRatio: .64,
                              ),
                          itemCount: visible.length,
                          itemBuilder: (_, i) {
                            final r = visible[i], active = selected == r;
                            return Material(
                              color: active
                                  ? Theme.of(
                                      context,
                                    ).colorScheme.primaryContainer
                                  : Theme.of(
                                      context,
                                    ).colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(12),
                              clipBehavior: Clip.antiAlias,
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: InkWell(
                                      onTap: choosing
                                          ? null
                                          : () => setState(() => selected = r),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Expanded(
                                            child: FutureBuilder<Uint8List>(
                                              future: image(r),
                                              builder: (_, snapshot) {
                                                if (snapshot.hasError)
                                                  return IconButton(
                                                    tooltip: '重新加载头像',
                                                    icon: const Icon(
                                                      Icons.refresh,
                                                    ),
                                                    onPressed: () => setState(
                                                      () => images.remove(r.id),
                                                    ),
                                                  );
                                                final data = snapshot.data;
                                                if (data == null)
                                                  return const Center(
                                                    child: Icon(
                                                      Icons.portrait_outlined,
                                                    ),
                                                  );
                                                return Image.memory(
                                                  data,
                                                  cacheWidth: 180,
                                                  width: double.infinity,
                                                  fit: StudioStyle.thumbnailFit,
                                                );
                                              },
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 6,
                                            ),
                                            child: Text(
                                              r.name,
                                              style: Theme.of(
                                                context,
                                              ).textTheme.titleSmall,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    right: 2,
                                    top: 2,
                                    child: IconButton.filledTonal(
                                      tooltip: favorites.contains(r.id)
                                          ? '取消收藏'
                                          : '收藏模特',
                                      onPressed: saving
                                          ? null
                                          : () => toggle(r.id),
                                      icon: Icon(
                                        favorites.contains(r.id)
                                            ? Icons.favorite
                                            : Icons.favorite_border,
                                        color: favorites.contains(r.id)
                                            ? Colors.red
                                            : null,
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                  if (active)
                                    const Positioned(
                                      left: 6,
                                      top: 8,
                                      child: IgnorePointer(
                                        child: Icon(Icons.check_circle),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      RecordPager(
                        page: current,
                        hasNext: (current + 1) * recordPageSize < rows.length,
                        busy: choosing,
                        onPrevious: () => turnPage(current - 1),
                        onNext: () => turnPage(current + 1),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            DialogButtons(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: selected == null || choosing ? null : choose,
                  child: const Text('使用模特'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
