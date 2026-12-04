import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../dialog_buttons.dart';
import '../studio_api.dart';
import '../studio_theme.dart';
import 'draft.dart';

const whitePreferredOutputKey = '_whitePreferredOutput';
const _presetFields = {
  'background',
  'brightness',
  'optimizePage',
  'enhanceDetails',
};

Future<bool> manageWhitePreset(
  BuildContext context,
  StudioApi api,
  WorkDraft work,
) async {
  final owner = api.signedIn ? (await api.get('/me'))['id'] as String : 'guest';
  if (!context.mounted) return false;
  final key = 'studio.whitePreset.v1.${api.base}.$owner';
  final storage = SharedPreferencesAsync();
  final raw = await storage.getString(key);
  final saved = raw == null ? null : jsonDecode(raw) as Json;
  if (!context.mounted) return false;
  final choice = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('常用商品图设置'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: StudioStyle.itemGap,
        children: [
          const Text('保存背景、细节增强和出图规格，可在本设备的新工作页套用。'),
          if (saved != null)
            StudioListRow(
              child: ListTile(
                title: Text(saved['fields']['background'] ?? '背景使用工具默认值'),
                subtitle: Text(
                  "${saved['output']['aspectRatio'] == 'auto' ? '自适应' : saved['output']['aspectRatio']} · "
                  "${saved['output']['resolution']}",
                ),
              ),
            ),
        ],
      ),
      actions: [
        DialogButtons(
          children: [
            if (saved != null)
              OutlinedButton(
                onPressed: () => Navigator.pop(dialog, 'apply'),
                child: const Text('套用已保存'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, 'save'),
              child: Text(saved == null ? '保存当前设置' : '用当前设置替换'),
            ),
          ],
        ),
      ],
    ),
  );
  if (!context.mounted || choice == null) return false;
  if (choice == 'apply' && saved != null) {
    for (final field in _presetFields) {
      if (saved['fields'][field] != null) {
        work.params[field] = saved['fields'][field];
      }
    }
    work.params[whitePreferredOutputKey] = saved['output'];
    return true;
  }
  final output = work.params[whitePreferredOutputKey] as Map?;
  await storage.setString(
    key,
    jsonEncode({
      'fields': {for (final field in _presetFields) field: work.params[field]},
      'output': {
        'resolution': output?['resolution'] ?? '1K',
        'aspectRatio': output?['aspectRatio'] ?? 'auto',
      },
    }),
  );
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('常用商品图设置已保存')));
  }
  return false;
}
