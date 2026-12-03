/// Chapters follow the original apparel tools. Each entry names the fields it
/// owns; conditional fields and input roles are resolved by WorkDraft.
typedef ToolChapter = ({String title, List<String> fields});

const toolInputs = <String, String>{
  'revision': '原款与改款参考',
  'knit': '毛织原款与材质参照',
  'sketch': '参考图片',
  'recolor': '原款图片',
  'elements': '服装原图',
  'region': '原款与框选区域',
  'swatch': '纱线素材',
  'tryon': '款式与面料小样',
  'white': '服装与局部细节',
  'photo': '正背面与细节依据',
  'look': '服装、人物与场景参考',
  'outfit': '原始单品',
  'production': '款式资料',
};

const toolChapters = <String, List<ToolChapter>>{
  'revision': [
    (
      title: '改款方向与创意',
      fields: ['silhouetteSource', 'creativePrompt', 'revisionConstraints'],
    ),
  ],
  'knit': [
    (title: '毛织结构与版型方向', fields: ['silhouetteSource', 'creativePrompt']),
  ],
  'region': [],
  'recolor': [],
  'elements': [],
  'sketch': [
    (title: '识别与确认', fields: ['sketchView', 'referenceSubject']),
    (
      title: '材质融合',
      fields: ['materialSource', 'materialStrength', 'materialDetail'],
    ),
    (
      title: '花纹融合',
      fields: [
        'patternSource',
        'patternStrength',
        'patternDetail',
        'patternScale',
      ],
    ),
    (title: '配色融合', fields: ['colorSource', 'colorStrength', 'colorDetail']),
    (
      title: '成衣尺寸（cm）',
      fields: [
        'garmentLength',
        'garmentChest',
        'garmentShoulder',
        'garmentWaist',
        'garmentSleeve',
        'garmentHem',
      ],
    ),
    (title: '呈现方式与补充说明', fields: ['presentation', 'notes']),
  ],
  'swatch': [
    (
      title: '探索偏好',
      fields: [
        'explorationMode',
        'mix',
        'stitches',
        'gauge',
        'densities',
        'strandCounts',
        'stripeSteps',
      ],
    ),
    (title: '实物小样规格', fields: ['sampleSize', 'notes']),
  ],
  'tryon': [
    (title: '试布效果', fields: ['scope', 'customScope', 'color', 'presentation']),
    (title: '小样尺寸与取样', fields: ['swatchSize']),
    (title: '花型与面料表现', fields: ['scale', 'direction', 'drape', 'notes']),
  ],
  'white': [
    (title: '立体重塑与背景', fields: ['background']),
    (
      title: '画质与版面优化',
      fields: ['optimizePage', 'removeWatermark', 'enhanceDetails'],
    ),
  ],
  'photo': [
    (title: '拍摄清单', fields: ['views', 'detailType']),
    (title: '摄影背景与补充要求', fields: ['background', 'notes']),
  ],
  'look': [
    (
      title: '人物与姿态',
      fields: [
        'modelMode',
        'modelType',
        'poseSource',
        'pose',
        'expression',
        'accessories',
      ],
    ),
    (title: '场景与光线', fields: ['sceneMode', 'scene', 'time', 'lighting']),
    (
      title: '镜头与拍摄方案',
      fields: ['composition', 'dof', 'lookbookPreset', 'notes'],
    ),
  ],
  'outfit': [
    (title: '原款定位与目标品类', fields: ['sourceCategory', 'targets']),
    (
      title: '搭配方向',
      fields: ['style', 'season', 'paletteDirection', 'strength', 'locks'],
    ),
    (
      title: '呈现与背景',
      fields: [
        'presentation',
        'backgroundTheme',
        'backgroundMode',
        'backgroundDensity',
        'backgroundNotes',
        'notes',
      ],
    ),
  ],
  'production': [
    (title: '尺码依据', fields: ['chartId', 'sizes', 'referenceHeight']),
    (
      title: '款式结构与松量',
      fields: [
        'category',
        'fit',
        'sleeve',
        'length',
        'bustEase',
        'waistEase',
        'hipEase',
        'shoulderEase',
      ],
    ),
    (
      title: '款式档案与工艺要求',
      fields: [
        'code',
        'name',
        'customer',
        'contact',
        'colors',
        'material',
        'craft',
        'notes',
      ],
    ),
  ],
};

String productionFactName(String key) =>
    const {
      'garmentName': '款名',
      'name': '款名',
      'category': '款式类型',
      'fit': '版型',
      'sleeve': '袖长',
      'length': '衣长',
      'color': '颜色',
      'colors': '实际颜色',
      'fabric': '面料',
      'material': '面料要求',
      'craft': '工艺要求',
      'neckline': '领型',
      'sleeveType': '袖长类型',
      'lengthType': '长度类型',
      'silhouette': '廓形',
      'summary': '识别摘要',
      'uncertainties': '待人工核对',
      'notes': '备注',
    }[key] ??
    key;
