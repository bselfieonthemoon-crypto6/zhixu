import 'package:material_ui/material_ui.dart';

Map<String, String> readSeriesItemBriefs(String value) {
  final entries = <String, String>{};
  for (final line in value.split('\n')) {
    final separator = line.indexOf(RegExp('[：:]'));
    if (separator > 0) {
      entries[line.substring(0, separator).trim()] = line
          .substring(separator + 1)
          .trim();
    }
  }
  return entries;
}

String writeSeriesItemBriefs(Map<String, String> entries) => entries.entries
    .where((e) => e.value.trim().isNotEmpty)
    .map((e) => '${e.key}：${e.value.trim()}')
    .join('\n');

class SeriesItemBriefFields extends StatelessWidget {
  const SeriesItemBriefFields(
    this.garments,
    this.value,
    this.changed, {
    super.key,
  });
  final List<String> garments;
  final String value;
  final ValueChanged<String> changed;

  @override
  Widget build(BuildContext context) {
    final entries = readSeriesItemBriefs(value);
    return Column(
      spacing: 8,
      children: [
        for (final garment in garments)
          TextFormField(
            key: ValueKey(garment),
            initialValue: entries[garment],
            maxLength: 300,
            decoration: InputDecoration(
              labelText: '$garment · 本款要求（选填）',
              hintText: '填写这件单品的用途、版型或差异细节',
              counterText: '',
            ),
            onChanged: (text) {
              entries[garment] = text;
              changed(writeSeriesItemBriefs(entries));
            },
          ),
      ],
    );
  }
}
