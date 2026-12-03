import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../module_buttons.dart';
import '../studio_theme.dart';
import 'recolor_picker.dart';

const _assets = 'assets/sketch_library';
const _swatches = {
  '纯白': '#FFFFFF',
  '亮蓝': '#4A90D9',
  '驼色': '#C8A27A',
  '藏青': '#2C3E6B',
  '墨绿': '#2D4A3E',
  '正红': '#CC2936',
  '咖啡': '#6B4C3B',
  '莫兰迪粉': '#D4A5A5',
};

Future<List<List<String?>>> _catalog(String file) async {
  final raw =
      jsonDecode(await rootBundle.loadString('$_assets/$file.json')) as List;
  return raw.map((row) => (row as List).cast<String?>()).toList();
}

Color _color(String hex) =>
    Color(0xff000000 | int.parse(hex.substring(1), radix: 16));

class SketchGarmentPalette extends StatelessWidget {
  const SketchGarmentPalette({
    super.key,
    required this.value,
    required this.onChanged,
    this.fabricSelected = false,
  });
  final String value;
  final ValueChanged<String> onChanged;
  final bool fabricSelected;

  @override
  Widget build(BuildContext context) {
    if (fabricSelected) return const Text('配色由面料参考决定');
    final hexMatch = RegExp(r'#[0-9a-fA-F]{6}$').firstMatch(value.trim());
    final hex = hexMatch?.group(0);
    final label = hexMatch == null
        ? value
        : value.trim().substring(0, hexMatch.start).trimRight();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final entry in _swatches.entries)
              IconButton(
                tooltip: entry.key,
                isSelected: value == '${entry.key} ${entry.value}',
                icon: Container(
                  width: 25,
                  height: 25,
                  decoration: BoxDecoration(
                    color: _color(entry.value),
                    borderRadius: BorderRadius.circular(7),
                    boxShadow: const [
                      BoxShadow(color: Colors.black26, blurRadius: 3),
                    ],
                  ),
                  child: value == '${entry.key} ${entry.value}'
                      ? Icon(
                          Icons.check,
                          size: 18,
                          color: _color(entry.value).computeLuminance() < .4
                              ? Colors.white
                              : Colors.black,
                        )
                      : null,
                ),
                onPressed: () => onChanged(
                  value == '${entry.key} ${entry.value}'
                      ? ''
                      : '${entry.key} ${entry.value}',
                ),
              ),
          ],
        ),
        const SizedBox(height: StudioStyle.itemGap),
        ModuleButtons(
          maxColumns: 2,
          children: [
            OutlinedButton.icon(
              onPressed: () async {
                final chosenHex = await showDialog<String>(
                  context: context,
                  builder: (_) => RecolorPicker(
                    label: '自定义配色',
                    initial: hex ?? '#E85D1A',
                    presets: [
                      for (final e in _swatches.entries)
                        {'name': e.key, 'hex': e.value},
                    ],
                  ),
                );
                if (context.mounted && chosenHex != null)
                  onChanged('自定义色 $chosenHex');
              },
              icon: const Icon(Icons.palette_outlined, size: 18),
              label: const Text('自定义颜色'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final selection = await showDialog<String>(
                  context: context,
                  builder: (_) => const _ColorBook(),
                );
                if (context.mounted && selection != null) onChanged(selection);
              },
              icon: const Icon(Icons.style_outlined, size: 18),
              label: const Text('潘通色卡'),
            ),
          ],
        ),
        if (value.isNotEmpty) ...[
          const SizedBox(height: StudioStyle.itemGap),
          Container(
            decoration: BoxDecoration(
              color: StudioStyle.rowFill,
              borderRadius: BorderRadius.circular(StudioStyle.controlRadius),
            ),
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
            child: Row(
              children: [
                if (hex != null) ...[
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: _color(hex),
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: const [
                        BoxShadow(color: Colors.black12, blurRadius: 3),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (label.isNotEmpty)
                        Text(
                          label,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      if (hex != null)
                        Text(
                          hex.toUpperCase(),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '清除配色',
                  onPressed: () => onChanged(''),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ColorBook extends StatefulWidget {
  const _ColorBook();
  @override
  State<_ColorBook> createState() => _ColorBookState();
}

class _ColorBookState extends State<_ColorBook> {
  final colors = _catalog('colors');
  String query = '', standard = 'TCX';
  @override
  Widget build(BuildContext context) {
    final term = query
        .replaceAll(
          RegExp(r'tcx|tpg|tpx|pantone|潘通|色号', caseSensitive: false),
          '',
        )
        .trim()
        .toLowerCase();
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '潘通色卡',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  CloseButton(),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final s in ['TCX', 'TPG'])
                    ChoiceChip(
                      label: Text(s == 'TCX' ? 'TCX 棉布' : 'TPG 纸版'),
                      selected: s == standard,
                      onSelected: (_) => setState(() => standard = s),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                decoration: const InputDecoration(labelText: '搜索色名、色号或 HEX'),
                onChanged: (text) => setState(() {
                  query = text;
                  final suffix = RegExp(
                    r'tcx|tpg|tpx',
                    caseSensitive: false,
                  ).firstMatch(text);
                  if (suffix != null)
                    standard = suffix.group(0)!.toUpperCase() == 'TCX'
                        ? 'TCX'
                        : 'TPG';
                }),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: FutureBuilder(
                  future: colors,
                  builder: (context, snapshot) {
                    if (snapshot.hasError)
                      return const Center(child: Text('色卡加载失败'));
                    if (!snapshot.hasData)
                      return const Center(child: CircularProgressIndicator());
                    final rows = snapshot.data!
                        .where(
                          (r) =>
                              [
                                r[0],
                                r[0]!.replaceAll('-', ''),
                                r[1],
                                r[2],
                                r[3],
                                if (r.length > 5) r[5],
                              ].whereType<String>().any(
                                (s) => s.toLowerCase().contains(term),
                              ),
                        )
                        .toList();
                    if (rows.isEmpty)
                      return const Center(child: Text('未找到这个颜色，可返回使用自定义颜色'));
                    return ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (_, i) {
                        final r = rows[i],
                            hex = (standard == 'TPG' ? r[3] ?? r[2] : r[2])!
                                .toUpperCase();
                        final label = [
                          r[1],
                          r[0],
                          if (r[3] != null) standard,
                        ].join(' ');
                        return ListTile(
                          leading: CircleAvatar(backgroundColor: _color(hex)),
                          title: Text(label),
                          subtitle: Text(hex),
                          onTap: () => Navigator.pop(context, '$label $hex'),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
