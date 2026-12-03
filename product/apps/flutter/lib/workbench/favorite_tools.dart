import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../dialog_buttons.dart';
import 'tool_directory.dart';
import '../studio_api.dart';
import 'draft.dart' show WorkCatalog;

/// The directory and home read from one instance for the life of the session.
class FavoriteTools extends ChangeNotifier {
  FavoriteTools(this.api);
  final StudioApi api;
  static const guestKey = 'studio.guest.favoriteTools.v1';
  List<String> ids = [];
  bool loading = false, ready = false;
  bool _disposed = false;
  String? error;
  Future<void>? _pendingLoad;
  int _savedRevision = 0;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> load() =>
      _pendingLoad ??= _read().whenComplete(() => _pendingLoad = null);

  Future<void> _read() async {
    final revision = _savedRevision;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final saved = api.signedIn
          ? List<String>.from(
              (await api.get('/me/favorite-tools'))['tools'] as List,
            )
          : await SharedPreferencesAsync().getStringList(guestKey) ?? [];
      if (revision == _savedRevision) ids = saved;
      ready = true;
    } catch (_) {
      if (revision == _savedRevision) error = '常用工具暂时无法读取';
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> apply(Set<String> before, Set<String> selected) async {
    final add = selected.difference(before),
        remove = before.difference(selected);
    if (add.isEmpty && remove.isEmpty) return;
    if (api.signedIn) {
      final data = await api.patch('/me/favorite-tools', {
        'add': add.toList(),
        'remove': remove.toList(),
      });
      ids = List<String>.from(data['tools']);
    } else {
      final prefs = SharedPreferencesAsync();
      final next = (await prefs.getStringList(guestKey) ?? []).toSet()
        ..removeAll(remove)
        ..addAll(add);
      await prefs.setStringList(guestKey, next.toList());
      ids = next.toList();
    }
    _savedRevision++;
    error = null;
    if (!_disposed) notifyListeners();
  }
}

Future<void> editFavoriteTools(
  BuildContext context,
  FavoriteTools favorites,
  WorkCatalog catalog,
  Map<String, IconData> icons, {
  bool refresh = false,
}) async {
  if (refresh || !favorites.ready) await favorites.load();
  if (!context.mounted) return;
  if (!favorites.ready) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('常用工具暂时无法读取，请重试。')));
    return;
  }
  final before = favorites.ids.toSet();
  final selected = before.map(catalog.directoryId).toSet();
  bool saving = false;
  String? error;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) => PopScope(
        canPop: !saving,
        child: AlertDialog(
          title: const Text('管理常用工具'),
          content: SizedBox(
            width: 448,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '已选 ${catalog.directoryTools.where((t) => selected.contains(t['id'])).length} 项，显示在首页',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  GroupedToolChoices(
                    tools: catalog.directoryTools,
                    icons: icons,
                    selected: selected,
                    onChoose: saving
                        ? null
                        : (id) => update(() {
                            if (!selected.remove(id)) selected.add(id);
                          }),
                  ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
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
                  onPressed: saving ? null : () => Navigator.pop(dialog),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          update(() {
                            saving = true;
                            error = null;
                          });
                          try {
                            final next = before
                                .where(
                                  (id) => selected.contains(
                                    catalog.directoryId(id),
                                  ),
                                )
                                .toSet();
                            final existing = next
                                .map(catalog.directoryId)
                                .toSet();
                            next.addAll(selected.difference(existing));
                            await favorites.apply(before, next);
                            if (dialog.mounted) Navigator.pop(dialog);
                          } catch (_) {
                            if (context.mounted)
                              update(() {
                                saving = false;
                                error = '保存失败，请重试。';
                              });
                          }
                        },
                  child: Text(saving ? '保存中…' : '保存'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
