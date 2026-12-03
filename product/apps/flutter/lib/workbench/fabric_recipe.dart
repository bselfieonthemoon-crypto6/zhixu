import 'dart:convert';

const fabricStructures = {
  '针织': ['平针', '1×1 罗纹', '2×2 罗纹', '桂花针', '绞花'],
  '梭织': ['平纹', '斜纹', '经面缎纹'],
};
const fabricPatterns = {
  '针织': ['一起织', '分色条纹', '局部点缀'],
  '梭织': ['交织', '经向条纹', '纬向条纹', '色织格纹'],
};

Map<String, dynamic>? readFabricRecipe(dynamic raw) {
  if (raw is! String) return null;
  try {
    final value = jsonDecode(raw);
    if (value is Map<String, dynamic> &&
        fabricStructures.containsKey(value['method']))
      return value;
  } on FormatException {
    return null;
  }
  return null;
}

Map<String, dynamic> buildFabricRecipe(
  String method,
  Map settings,
  List<String> ids,
) {
  final woven = method == '梭织';
  final pattern = settings['pattern'] ?? fabricPatterns[method]!.first;
  return {
    'method': method,
    'structure': settings['structure'] ?? fabricStructures[method]!.first,
    'pattern': pattern,
    for (final k
        in woven
            ? ['warpDensity', 'weftDensity']
            : ['stitchesPer10Cm', 'rowsPer10Cm'])
      if ((settings[k] ?? '').toString().trim().isNotEmpty)
        k: switch (num.tryParse(settings[k].toString())) {
          final num value when value.isFinite => value,
          _ => settings[k].toString(),
        },
    'yarns': [
      for (final (i, id) in ids.indexed)
        {
          'id': id,
          'role':
              settings['role:$id'] ??
              (woven
                  ? '经纬共用'
                  : i == 0
                  ? '主纱'
                  : pattern == '局部点缀' && i == ids.length - 1
                  ? '点缀纱'
                  : '伴纱'),
          'thickness': settings['thickness:$id'] ?? '按来纱',
          if (pattern == '分色条纹')
            'stripeRows': switch (settings['stripeStyle'] ?? '窄条') {
              '窄条' => 2,
              '宽条' => 8,
              _ => int.tryParse('${settings['stripeRows:$id'] ?? 4}') ?? 0,
            },
          'ends': settings['ends:$id'] ?? 1,
        },
    ],
  };
}

Map<String, dynamic> editFabricRecipe(Map recipe) => {
  for (final key in [
    'pattern',
    'structure',
    'warpDensity',
    'weftDensity',
    'stitchesPer10Cm',
    'rowsPer10Cm',
  ])
    if (recipe.containsKey(key)) key: recipe[key],
  if (recipe['pattern'] == '分色条纹') 'stripeStyle': '自定义',
  for (final yarn in recipe['yarns'])
    if (recipe['pattern'] == '分色条纹')
      "stripeRows:${yarn['id']}": yarn['stripeRows'] ?? 4,
  for (final yarn in recipe['yarns'])
    for (final key in ['role', 'thickness', 'ends'])
      '$key:${yarn['id']}': yarn[key],
};

String? fabricAssignmentIssue(Map recipe) {
  final yarns = (recipe['yarns'] as List).cast<Map>();
  final roles = yarns.map((y) => y['role']).toList();
  final pattern = recipe['pattern'];
  if (recipe['method'] == '梭织') {
    final warp = roles.where((r) => r == '经纱' || r == '经纬共用').length;
    final weft = roles.where((r) => r == '纬纱' || r == '经纬共用').length;
    if (warp == 0 || weft == 0) return '请分别为经向和纬向分配来纱，单纱可选择经纬共用';
    if ((['经向条纹', '色织格纹'].contains(pattern) && warp < 2) ||
        (['纬向条纹', '色织格纹'].contains(pattern) && weft < 2))
      return '请为形成色条的方向分配至少两种来纱';
  } else {
    if (!roles.contains('主纱')) return '请将至少一种来纱设为主纱';
    if (pattern == '分色条纹' &&
        yarns.any(
          (y) => (y['stripeRows'] as int) < 1 || (y['stripeRows'] as int) > 100,
        ))
      return '每种来纱的换色间隔须为 1 至 100 行';
    if (pattern == '分色条纹' && yarns.length < 2) return '分色条纹至少需要两种来纱';
    if (pattern == '局部点缀' && !roles.contains('点缀纱')) return '请添加第二种来纱，并指定点缀纱';
    if (pattern != '局部点缀' && roles.contains('点缀纱')) return '请选择局部点缀，或将点缀纱改为伴纱';
  }
  return null;
}
