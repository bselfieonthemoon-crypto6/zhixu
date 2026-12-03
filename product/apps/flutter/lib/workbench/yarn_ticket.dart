const swatchYarnFields = {
  'number': ('纱号 / 品名', '例如商品纱号'),
  'count': ('纱支 / 线密度（含单位）', '例如 2/26 Nm、40 Ne 或 55 tex'),
  'fiber': ('标称成分 / 比例', '按供应商标签填写'),
  'color': ('色号', '按色卡或标签填写'),
  'lot': ('缸号 / 批号', '按本批标签填写'),
};

String yarnSpecification(String note, dynamic ticket) => [
  if (note.trim().isNotEmpty) note.trim(),
  if (ticket is Map)
    for (final e in swatchYarnFields.entries)
      if ((ticket[e.key] ?? '').toString().trim().isNotEmpty)
        '${e.value.$1}：${ticket[e.key].toString().trim()}',
].join('；');
