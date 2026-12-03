import {singleFields,categoryGroups,shapeCategories,categoryGuidance,brandGuidance,presentationGuidance} from './single-design';
export {appliesToSingleCategory} from './single-design';
// Public page definitions. Workflow providers and credentials belong on the server.
export const STUDIO_TOOL_IDS = [
  'single-design', 'inspiration', 'reverse-prompt', 'outpaint', 'cutout', 'palette-extract', 'relight',
  'hero-optimize', 'dynamic-tryon', 'print-placement', 'pattern-drape', 'pattern-extract',
  'pattern-generate', 'pattern-recolor', 'pattern-transfer', 'pattern-upscale', 'scene-swap',
  'angle-display', 'pose-variants', 'local-redesign', 'batch-tryon', 'virtual-fitting',
  'garment-extract', 'series-design', 'lineart-extract', 'moodboard', 'color-adjust',
  'detail-page', 'category-transfer', 'seamless-repeat', 'style-blend',
] as const;
export type StudioToolId = typeof STUDIO_TOOL_IDS[number];
export interface StudioInput {
  id: string; label: string; required: boolean; hint: string; max: number; library?: 'model';
  requiredWhen?: Record<string, string[]>;
}
export interface StudioField {
  id: string; label: string; type: 'select' | 'multiselect' | 'textarea' | 'toggle' | 'range';
  defaultValue: string | number | boolean; options?: string[]; min?: number; max?: number;
  previewImages?: Record<string, string>;
  hint?: string; group?: string; when?: Record<string, string>; maxLength?: number;
  minSelections?: number; maxSelections?: number;
}
export interface StudioToolPage {
  id: StudioToolId; name: string; category: string; summary: string; description: string;
  inputs: StudioInput[]; fields: StudioField[]; modes: {id: string; label: string}[];
  action: string; outputCount: number; outputLabel: string; outputKind: 'image' | 'analysis';
  categoryGroups?:Record<string,string[]>; shapeCategories?:typeof shapeCategories;
  categoryGuidance?:Record<string,string>; brandGuidance?:Record<string,string>; presentationGuidance?:string;
  promptPresets?:Record<string,string>;
  instruction: string; poseLibrary?: boolean; colorPresets?: typeof STUDIO_COLOR_PRESETS;
}
function slot(id: string, label: string, hint: string, required = true, max = 1): StudioInput {
  return {id, label, hint, required, max};
}
function select(id: string, label: string, choices: string, value?: string): StudioField {
  const options = choices.split('|');
  return {id, label, type: 'select', options, defaultValue: value ?? options[0]!};
}
function multi(id: string, label: string, choices: string, value = ''): StudioField {
  return {...select(id, label, choices), type: 'multiselect', defaultValue: value};
}
function slider(id: string, label: string, min: number, max: number, value: number): StudioField {
  return {id, label, type: 'range', min, max, defaultValue: value};
}
function note(id: string, label: string, hint: string): StudioField {
  return {id, label, type: 'textarea', defaultValue: '', maxLength: 2000, hint};
}
function section(group: string, ...fields: StudioField[]): StudioField[] {
  return fields.map(field => ({...field, group}));
}

// Offsets for brightness, contrast, saturation, hue (degrees) and temperature.
export const STUDIO_COLOR_PRESETS: Record<string, [number, number, number, number, number]> = {
  '原图': [0,0,0,0,0],
  '日系清新': [10,-8,5,0,-5],
  '复古胶片': [-5,15,-20,5,20],
  '电影质感': [-10,25,10,0,-10],
  '黑白经典': [0,20,-100,0,0],
  '暖秋色调': [5,10,15,5,30],
  '冷蓝调': [-5,5,-10,-10,-40],
  '高对比度': [0,40,20,0,0],
  '柔焦梦幻': [15,-15,-5,5,10],
};
const brief = (hint: string) => note('creativePrompt', '创作描述', hint);
const original = slot('source', '原图', '上传需要处理的图片');
const garment = slot('garment', '服装图', '选择能看清服装轮廓与面料细节的图片');
const pattern = slot('pattern', '图案原图', '选择需要处理的花型或纹样');
const model: StudioInput = {...slot('model', '模特照片', '选择清晰的人物全身或半身照'), library: 'model'};
const fit = select('fit', '合身度', '标准合体|宽松慵懒|修身显瘦|Oversize');
export const BODY_SHAPE_PREVIEWS: Record<string, string> = {
  '标准身材': 'standard', '梨形身材': 'pear', '苹果形身材': 'apple', '沙漏型身材': 'hourglass',
  '小个子': 'petite', '高挑身材': 'tall', '倒三角身材': 'inverted-triangle',
  '矩形身材': 'rectangle', '运动型身材': 'athletic', '大码身材': 'plus-size',
};
const shape: StudioField = {
  ...select('bodyShape', '体型参考', Object.keys(BODY_SHAPE_PREVIEWS).join('|')),
  previewImages: Object.fromEntries(Object.entries(BODY_SHAPE_PREVIEWS).map(([label, id]) =>
    [label, '/catalog/body-shapes/' + id + '/image'])),
};
const design = '设计与改款', textile = '图案与面料', fashion = '模特与试衣', commerce = '商品视觉', edit = '图像处理';
const directorySummary: Record<StudioToolId, string> = {
  inspiration:'原款参考 → 创意变款', 'single-design':'设计想法或草图 → 单品效果图', 'reverse-prompt':'参考图 → 提示词', outpaint:'原图 → 延展画面', cutout:'原图 → 透明主体',
  'palette-extract':'服装图 → 色卡', relight:'原图 → 打光效果', 'hero-optimize':'商品图 → 展示主图',
  'dynamic-tryon':'服装与模特 → 试衣图', 'print-placement':'图案 → 印绣花效果', 'pattern-drape':'花型 → 上身效果',
  'pattern-extract':'面料 → 平面纹样', 'pattern-generate':'创意 → 服装图案', 'pattern-recolor':'纹样 → 配色方案',
  'pattern-transfer':'图案 → 风格变体', 'pattern-upscale':'低清纹样 → 高清图', 'scene-swap':'原图 → 新场景',
  'angle-display':'服装图 → 多视角', 'pose-variants':'模特图 → 姿势变体', 'local-redesign':'原款 → 局部改款',
  'batch-tryon':'批量配对 → 试衣图', 'virtual-fitting':'穿搭单品 → 造型图', 'garment-extract':'穿搭图 → 服装单品',
  'series-design':'母款 → 系列设计', 'lineart-extract':'成衣 → 结构线稿', moodboard:'主题 → 灵感板',
  'color-adjust':'原图 → 调色图', 'detail-page':'商品图 → 详情分屏', 'category-transfer':'源款 → 新品类',
  'seamless-repeat':'花型 → 连续纹样', 'style-blend':'主体与参考 → 融合款',
};
function page(
  id: StudioToolId, name: string, category: string, description: string, outputLabel: string,
  inputs: StudioInput[], fields: StudioField[], instruction: string,
  config: Partial<Pick<StudioToolPage, 'promptPresets'|'action'|'outputKind'|'outputCount'|'poseLibrary'|'colorPresets'|'categoryGroups'|'shapeCategories'|'categoryGuidance'|'brandGuidance'|'presentationGuidance'>> = {},
): StudioToolPage {
  return {id, name, category, description, summary:directorySummary[id], inputs, fields, instruction,
    outputLabel, outputKind: 'image', outputCount: 1, action: '生成' + outputLabel,
    modes: [{id: 'default', label: '标准'}], ...config};
}

const garmentTypes: Record<string, string[]> = {
  "上装": ["T恤","衬衫","POLO衫","背心","吊带","罩衫","打底衫","露肩上衣","短上衣","无袖上衣"],
  "针织/毛衫": ["针织衫","羊毛衫","毛衣","开衫","针织背心","罗纹上衣","粗针毛衣","羊绒衫","针织套头衫"],
  "外套": ["羽绒服","西装外套","夹克","风衣","大衣","短外套","牛仔外套","皮衣","马甲","派克服","冲锋衣","防晒外套","针织外套"],
  "下装": ["阔腿裤","直筒裤","西装裤","牛仔裤","休闲裤","运动裤","工装裤","喇叭裤","烟管裤","短裤","百慕大短裤","打底裤"],
  "裙装": ["连衣裙","半身裙","短裙","中长裙","长裙","衬衫裙","针织裙","吊带裙","礼服裙","鱼尾裙","A字裙","包臀裙"],
  "套装/连体": ["西装套装","针织套装","运动套装","休闲套装","裙套装","连体裤","连体短裤","套装外套","套装下装"],
  "运动/家居": ["瑜伽上衣","运动内衣","瑜伽裤","运动短裤","运动外套","卫衣","卫裤","家居服","睡衣套装","泳装","防晒服"],
  "配套单品": ["披肩","围巾","腰封","腰带","内搭背心","打底裤","配饰包","帽子"],
};
const garmentNames = [...new Set(Object.values(garmentTypes).flat())].join("|");

// Editorial sequence for each page length. Only the selected sequence is
// exposed in the form, and each delivery consumes its own editable brief.
const screenBriefs = {
  '商品主视觉':'以完整商品作为画面中心，用简短商品名称建立识别。',
  '款式卖点':'从参考图可见特征中选取一个主要卖点，用局部视图和短句说明。',
  '版型结构':'展示服装整体轮廓、衣身比例或适用的结构线。',
  '面料质感':'以放大视图呈现真实纹理、光泽与垂感，成分只引用产品资料。',
  '工艺细节':'挑选可见缝线、扣件或收边工艺，以特写配简短标注。',
  '局部设计':'突出与商品辨识度相关的领袖、口袋或装饰细节。',
  '背面与侧面':'补充有参考依据的侧面或背面造型；资料不足时改用已知细节。',
  '穿搭提案':'展示与目标平台一致的使用场景，保持商品款式可辨。',
  '商品资料':'以简洁信息排版呈现已提供的参数，省略无法核实的数据。',
  '系列收尾':'以商品与局部呼应收束系列，保持前后视觉语言一致。',
};
type ScreenComponent = keyof typeof screenBriefs;
const screenLayouts: Record<string, ScreenComponent[]> = {
  '3':['商品主视觉','款式卖点','穿搭提案'],
  '5':['商品主视觉','版型结构','面料质感','工艺细节','穿搭提案'],
  '8':['商品主视觉','款式卖点','版型结构','面料质感','工艺细节','局部设计','穿搭提案','商品资料'],
  '10':['商品主视觉','款式卖点','版型结构','面料质感','工艺细节','局部设计','背面与侧面','穿搭提案','商品资料','系列收尾'],
};
export function detailScreenField(count: string, index: number) {
  return 'screenBrief' + count + '_' + (index + 1);
}
const screenFields = Object.entries(screenLayouts).flatMap(([count, layout]) =>
  layout.map((component, index) => ({
    ...note(detailScreenField(count, index), '第' + (index + 1) + '屏 · ' + component, '填写本屏的标题、主视觉和排版要求'),
    defaultValue: screenBriefs[component], when:{screens:count}, group:'逐屏方案',
  })),
);

export const seriesGeneFields:StudioField[] = [
  note('palettePlan','品牌色','主色、辅色和点缀色'),note('silhouette','廓形','版型、松量与衣长'),
  note('collar','领型','固定的领口结构'),note('pockets','口袋','位置、形状和数量'),
  note('fabrics','面料','材质、肌理与光泽'),note('trims','辅料','扣件、拉链与织带'),
  note('craft','工艺语言','结构线、明线与装饰工艺'),note('avoid','补充规则','适用场景、人群及禁用元素'),
  note('coreStyle','核心风格','可选的系列风格关键词'),note('dna','设计 DNA','其他长期设计特征'),
];
export const lockableGeneFields=seriesGeneFields.filter(f=>!['coreStyle','dna','avoid'].includes(f.id));
const inspirationPresets = {
  延伸变款:'沿用原款的设计语言，开发四款可组成同一系列的新品。四款正面、等大，四宫格完整展示。',
  风格复刻:'提取原款的比例、细节节奏和配色关系，把这套风格应用于一个新的服装品类。',
  细节重组:'保留原款的整体轮廓，重新组织领袖、门襟与下摆，形成四款不同的细节组合，四款正面、等大，四宫格完整展示。',
  场景适配:'设计四款适合通勤、晚宴、周末与运动四种场景的穿着方案，让各款保有共同的原款特征，四款正面、等大，四宫格完整展示。',
  面料演绎:'围绕相同结构探索不同面料，分别以真丝、亚麻、羊毛与皮革体现垂感、支撑度与表面肌理的差别。四款正面、等大，四宫格完整展示。',
  配色拓展:'以原款为起点，探索柔和低饱和、明快撞色、黑白与大地色等不同配色方案。四款正面、等大，四宫格完整展示。',
};

export const legacyFittingPages: StudioToolPage[] = [
  page('dynamic-tryon','模特试衣',fashion,'根据模特体型与合身度生成服装试穿图。','试衣效果图',
    [model,garment], [fit,shape,brief('描述动作、姿势与试衣场景')],
    '在所选人物身上穿入服装，根据体型、合身度与人物动态计算衣料垂坠、褶皱及遮挡，保留身份和衣物细节。',{poseLibrary:true}),
  page('virtual-fitting','服装上身 · 虚拟试衣',fashion,'为服装组合搭配模特、鞋履与配饰，展示整体造型。','虚拟试衣图',
    [slot('top','上装 / 连衣裙','上传上装或连衣裙'),slot('bottom','下装','可选裤装或裙装',false),slot('shoes','鞋子','可选鞋款参考',false),
      slot('accessories','配饰','可选包袋、帽子或首饰',false,3),{...model,required:false}],
    [select('modelMode','模特来源','自动生成模特|使用模特照片'),...section('模特设定', select('region','地区','亚洲|欧洲|非洲'),
      select('gender','模特类型','女性|男性'),slider('age','年龄',0,85,25),
      note('appearance','模特外观','描述脸型、发型及妆发')).map(f=>({...f,when:{modelMode:'自动生成模特'}})),note('scene','拍摄场景','说明环境和布光'),brief('描述整套穿搭的姿态与氛围')],
    '按各素材槽位穿着相应单品，保留衣服细节、鞋型与配饰。提供模特图时保持人物身份，否则生成符合参数的模特。',{poseLibrary:true}),
];
function fittingPage(id: 'dynamic-tryon'|'virtual-fitting'):StudioToolPage {
  const styling=legacyFittingPages.find(page=>page.id==='virtual-fitting')!;
  const main=id==='virtual-fitting'?'top':'garment';
  return {...page(id,'模特试衣',fashion,'用一件服装直接试穿，也可加入其他服装、鞋和配饰展示整套穿搭。','试衣效果图',
    [slot(main,'试穿单品','上衣、外套、裤装、半裙或连衣裙均可'),
     {...model,required:false},slot('bottom','搭配服装','可添加内搭、外套或上下装',false,2),
     ...styling.inputs.filter(input=>['shoes','accessories'].includes(input.id))],
    [...section('选择模特',...styling.fields.filter(field=>field.id==='modelMode')),...styling.fields.filter(field=>field.group==='模特设定'),
     ...section('体型与合身度',{...shape,options:['自动匹配',...shape.options!],defaultValue:'自动匹配'},fit),
     ...section('姿势与拍摄',...styling.fields.filter(field=>['scene','creativePrompt'].includes(field.id)))],
    '将试穿单品穿在正确的身体部位并作为画面重点。按实际提供的搭配图加入对应服装、鞋与配饰，保持各件款式、色彩和面料，符合真实穿着层次。缺少的搭配使用低调基础款。',{poseLibrary:true}),
    summary:'单件服装或整套穿搭 → 模特试衣图'};
}

export const STUDIO_TOOL_PAGES: StudioToolPage[] = [
  page('single-design','单品设计',design,'从设计描述或手绘草图开始，设计一款服装并生成真人穿着效果图。','单品设计图',
    [slot('sketch','手绘草图','可从空白画布开始，也可导入图片',false)], singleFields,
    '设计并拍摄一款原创可穿着的成衣。以所选品类、材质、色彩、场景和结构要求为约束，从廓形、分割、功能细节、工艺或纹样中组合至少三处有制作依据的设计，形成一个视觉重点和两处呼应。由符合所选年龄、人群的原创真人模特自然站立展示成衣。成人模特体现挺拔舒展的时装摄影比例，儿童与婴儿保留真实年龄体态；五官自然且不模仿真实名人。服装的松量、活动量与缝制关系合理，面料光泽、垂感和克重可辨。品牌参考仅用于设计语言，不添加商标、签名或文字。',
    {outputCount:2,categoryGroups,shapeCategories,categoryGuidance,brandGuidance,presentationGuidance}),
  page('inspiration','以款创款',design,'从一张原款开发不同的新款，可保留指定结构并应用系列基因。','创意变款图',
    [slot('garment','原款参考图','上传一张可辨认廓形和细节的服装图')],
    [multi('locks','原款结构保留','廓形|比例|领型|袖型|门襟|配色|面料|图案|细节','廓形,比例'),
     slider('strength','保留强度',50,100,85),select('developmentAxis','重点开发方向','按创作描述|领袖结构|口袋与开合|面料组合|长度与比例'),brief('描述希望从原款发展出的新设计'),
     note('geneName','品牌/系列基因','所选基因名称'),multi('geneLocks','品牌锁定项',lockableGeneFields.map(f=>f.label).join('|')),...seriesGeneFields],
    '从图1的服装设计语言出发开发可打版生产的新款。优先遵守本次明确要求及锁定的原款特征，再应用系列基因。尽量在未锁定的版型、领袖、门襟口袋、结构分割、面料肌理或细节中形成至少三处实质改动；若可改空间有限，优先保留锁定项。只变换背景、模特或颜色不足以构成新款。',
    {outputCount:2,promptPresets:inspirationPresets}),
  page('reverse-prompt', 'AI 反推提示词', edit, '从参考图提取可复用的创作描述。', '提示词',
    [original], [select('promptFocus','准备复用什么','完整画面|服装版型与工艺|面料与花型|摄影构图与光线'),select('detail', '描述详略', '简洁|详细')],
    '把参考图写成可直接用于生图的中文提示词，覆盖主体、款式、构图、材质、配色与光线；根据反推模式控制篇幅。', {outputKind:'analysis',action:'反推提示词'}),
  page('outpaint', 'AI 智能扩图', edit, '向指定方向延展画布，补全背景与透视。', '扩展图',
    [original], [select('scale', '扩图倍率', '1.2倍|1.5倍|2倍|自定义'),
      ...section('精确边距', ...[['top','上'],['bottom','下'],['left','左'],['right','右']].map(([id,label]) =>
        ({...slider(id!, label+'侧延展（原边长 %）',0,150,25),when:{scale:'自定义'}}))),
      ...section('新增区域要求', brief('描述新增区域的光线、景物和透视'))],
    '在原画面外扩展。按各边留量或倍率安排原图在新画布中的位置，透视、水平线与光色连续，原主体造型保持一致。'),
  page('cutout', 'AI 智能抠图', edit, '分离图片主体或背景，提取指定颜色。', '抠图结果',
    [original], [select('cutoutDelivery','交付底色','透明素材|白底商品图|浅灰底商品图'),
      ...section('指定保留内容',select('maskMode','抠图模式','智能主体|保留背景'),note('colorHint','颜色提示','可选，例如保留酒红色衣片'))],
    '按保留对象提取主体或背景；精细处理毛发、衣缘、网纱与镂空，移除区域导出为透明。'),
  page('palette-extract', 'AI 色卡提取', edit, '分析服装配色，提取主色、辅色与点缀色。','服装色卡',
    [garment], [select('scheme','配色方案','原图色卡|互补色|邻近色|同色系'),
      ...section('取色范围与色数', select('samplingArea','取色范围','自动排除纯色背景|包含整个画面'),select('colorCount','提取色数','3|4|5|6|7|8|9|10|11|12','5'))],
    '分析服装自身颜色，排除背景光斑与肤色。列出指定数量的颜色、主辅角色、HEX、RGB、近似 CMYK 及使用部位；如选择配色方案，单列建议。',{outputKind:'analysis',action:'提取色卡'}),
  page('relight','AI 重新打光',edit,'调整主光方向、强度和色温，重塑服装摄影光影。','打光效果图',
    [original], [select('lighting','光影风格','自然柔光|电影质感|电商棚拍|高级画册|日落暖光|清晨窗光|戏剧侧光|伦勃朗光|冷调科技|柔雾氛围'),
      ...section('光源设置', slider('azimuth','主光水平角（°）',-180,180,-45),slider('elevation','主光高度角（°）',-90,90,20),
      slider('intensity','光源强度（%）',10,100,55),note('lightColor','灯光颜色','例如暖柔光 #FFD8A8'),brief('描述需要保留的肤色或面料细节'))],
    '保持人物、服装及摄影背景。把原片当作固定机位的同一次拍摄：轮廓、领口、扣位、针脚、裁切与背景材质逐一对齐。仅改变照明造成的亮度、色温和阴影；纯色影棚仍为原来的纯色影棚。光影风格控制光质，主光位置遵从用户设置（水平负值在画面左侧，正值在右侧，高度正值在上方）。电影质感通过明暗比与高光过渡表现，保留原场景，不添加窗框、布景或道具。'),
  page('hero-optimize','主图优化',commerce,'整理服装商品图的背景、阴影与主体构图。','商品主图',
    [garment], [multi('optimizations','优化方向','纯白背景|自然阴影|居中构图|场景展示','纯白背景,自然阴影,居中构图'),
      select('framing','主体留白','标准留白|宽松留白|紧凑留白'),brief('补充商品展示要求')],
    '按商品本身重做电商主图；保留商标、色彩、结构和真实面料纹理，使边缘干净、阴影合理。'),
  fittingPage('dynamic-tryon'),
  page('print-placement','印绣花贴图',textile,'将图案或 Logo 按工艺、位置与大小贴到服装上。','印绣花效果图',
    [garment,slot('artwork','图案 / Logo','上传待贴合的独立图案')],
    [select('technique','工艺','刺绣|胶印|贴布绣|镂空|烫金|植绒|钉珠亮片|蕾丝镶边|平面定位校样'),
      ...section('图案定位', slider('positionX','水平位置（%）',5,95,50),slider('positionY','垂直位置（%）',5,95,52),
      slider('size','图案大小（%）',5,100,50),slider('rotation','旋转角度（°）',0,360,0)),brief('补充针脚、光泽或厚薄要求')],
    '以服装图左上角为位置原点，将图案中心置于指定坐标，按比例和角度贴合衣面，呈现所选工艺质感。'),
  page('pattern-drape','图案上身',textile,'把花型按密度与透明度贴合服装裁片。','花型上身图',
    [garment,pattern,slot('mask','局部蒙版','可选，白色标记允许贴花的区域',false)],
    [select('printDirection','花型朝向','沿用原图|顺时针90°|旋转180°|逆时针90°'),slider('density','花型密度（%）',10,200,100),slider('opacity','印花不透明度（%）',10,100,100),brief('指定贴合衣片、排列与透底效果')],
    '沿服装纹理方向、透视与衣褶连续投射花型，只在服装或蒙版白区内印花，保留面料阴影与未选中部位。'),
  page('pattern-extract','图案提取',textile,'从印花服装或面料中分离平面纹样。','提取图案',
    [original],[select('extractMode','提取模式','完整提取|去色线稿|无缝平铺|局部提取|简化提取|平面原稿描线'),brief('指出目标区域、需要保留的纹样与细节')],
    '提取原图中的纹样，纠正透视和褶皱，剔除背景与衣物结构。依模式还原独立纹样、线稿或平铺单元。独立纹样置于平整纯白实底，禁止绘制灰白透明棋盘格、布边和阴影。'),
  page('pattern-generate','图案生成',textile,'从文字构思或参考图设计服装纹样。','图案',
    [{...slot('reference','参考图案','忠实迁移、同风格变体与线稿提取需要参考图，其余模式可选',false),requiredWhen:{transfer:['忠实迁移','同风格变体','线稿提取']}}],
    [brief('描述主题、画风、配色与排布'),select('transfer','参考迁移','自由创作|忠实迁移|同风格变体|单独纹样|四方连续|线稿提取|刺绣效果'),
      ...section('纹样细节', multi('texture','画风与工艺','平涂|单线白描|线稿|扁平化|写实|复古手绘|国潮|水墨|欧式复古|轻奢简约|数码印花|胶印|刺绣绣花|提花|植绒|镂空烫金|针织提花'),
      multi('palette','色彩','单色|双色撞色|低饱和莫兰迪|高饱和撞色|复古配色|大地色系|白底彩花'),
      multi('layout','排布细节','疏密紧凑|稀疏散点|均匀排布|边缘规整|细小纹样|大花主图案'))],
    '根据创作描述生成可用于服饰的平面图案，按选定的画风、配色、排布和面料工艺组织纹样，仅输出图案。'),
  page('pattern-recolor','图案配色变体',textile,'沿用原纹样，为同一图案开发配色方案。','配色变体',
    [pattern], [select('paletteDirection','配色方向','莫兰迪色系|高饱和撞色|经典黑白灰|大地色系|渐变色系|自定义|精确色值替换'),
      note('colors','目标色卡','可填写多个 HEX 颜色或色名'),{...note('inkPairs','原色 → 目标色','每行一组，如 #BB4B3F → #5A9276。默认精确匹配。若透明 PNG 出现旧色细边，可调整半透明边缘容差。'),when:{paletteDirection:'精确色值替换'}},{...slider('edgeTolerance','半透明边缘容差（RGB 色阶）',0,32,0),when:{paletteDirection:'精确色值替换'}},brief('说明主辅色与底色关系')],
    '锁定原图案的纹样、线条、布局和边界，逐色替换原色组，协调主辅色并保持图案可读性。'),
  page('pattern-transfer','图案风格迁移',textile,'保留纹样主题，以新的绘画或工艺语言重绘。','风格图案',
    [pattern,slot('styleReference','风格样张','可选，提供笔触、上色或表面工艺参考',false)], [select('style','目标风格','水彩渲染|油画笔触|版画效果|水墨国风|像素艺术|素描线稿|水粉插画|剪纸拼贴|蓝晒印花|刺绣纹理|彩绘玻璃|孔版套印'),brief('补充笔触、材质与留白要求')],
    '保留纹样主体、轮廓关系与图形布局，根据目标风格重绘笔触、表面材质与色层。'),
  page('pattern-upscale','图案高清放大',textile,'改善低分辨率图案的边缘、噪点和纹样细节。','高清图案',
    [pattern],[select('enhancement','增强方式','2x放大(保真)|2x放大(增强细节)|2x放大(像素画)|去除噪点|边缘锐化'),{...brief('补充需要保真的轮廓与色块'),when:{enhancement:'2x放大(增强细节)'}}],
    '放大原纹样，清理压缩噪点和锯齿；保真模式忠实原笔触，增强模式补足合理细节，保持色块及重复关系。'),
  page('scene-swap','场景切换',commerce,'为模特或服装摄影更换影棚和实景背景。','场景图',
    [original,slot('background','自定义背景','可选，提供实景或布景照片',false)],
    [select('scene','目标场景','白色影棚|都市街拍|极简室内|海边日落|奢华酒店|艺术画廊|花园草坪|工业风|粉色渐变|雪景户外|现代办公室|玻璃会议室|设计工作室|精品咖啡馆|城市天台|自定义'),
      select('lightingBlend','主体光色','融入新场景|保留原片光色'),brief('说明场景与模特的空间关系')],
    '替换背景并协调主体边缘、落地阴影、光向和空间透视，保留人物身份、服装版型及原图商品细节。'),
  page('angle-display','多角度展示',commerce,'为同一件服装生成指定机位的系列展示图。','角度展示图',
    [{...garment,required:false,label:'正面参考'},slot('back','背面参考','提供实拍背面，用于核对后背结构',false),
      slot('detail','历史细节参考','款式细节',false),slot('detailReferences','细节参考图','选择并标注部位',false,6)],
     [multi('angles','拍摄清单','正面|背面|侧面|领口|袖口|下摆|面料|正面广角|高机位|低机位|左前45°|全身远景|左侧面|右侧面|正背面|左后45°|右后45°|右前45°|左前30°|全身俯拍|全身仰拍|动态行走','正面广角'),select('background','摄影背景','沿用参考|纯白|浅灰'),brief('补充视角或展示形式')],
    '为当前指定视角重新拍摄同件服装，保持结构、细节、色彩与面料一致，输出单一机位画面。'),
  page('pose-variants','姿势裂变',fashion,'使用姿势库或动作参考图延展模特拍摄姿势。','姿势变体',
    [model,slot('poseReference','姿势参考图','每张对应一个动作，最多 6 张',false,6)],
    [brief('说明期望的站姿、坐姿、动作或景别')],
    '保留原模特、服装与拍摄环境，按姿势参考仅调整关节、重心和肢体朝向，衣褶与动态保持自然。',{poseLibrary:true}),
  page('local-redesign','局部改款',design,'指定服装部位和改款方向，保留原款其他设计。','局部改款图',
    [garment,slot('mask','修改范围','可上传绘制好的蒙版，白色为可修改区域',false),slot('reference','整体改款参考','可提供整体样式参考',false),slot('partReferences','部位参考图','逐张注明部位与修改要求',false,6)],
    [select('category','服装类型','上装|裤装|连衣裙'),multi('parts','改款部位','领口|肩部|袖口|袖型|门襟|口袋|下摆|裤型|裤脚|腰头|裙摆'),
      ...section('品牌与保留要求', note('brand','品牌或系列','填写品牌定位与需要保留的设计语言'),multi('preserve','保留特征','品牌色|廓形|领型|口袋|面料|辅料|工艺语言')),
      brief('例如将领口改成浅 V 领，保留原面料、肩线和衣长')],
    '以服装图为底，仅修改框选、蒙版或文字指定的部位。维持其余结构、背景和品牌元素，合理接续缝线、纹理与光照。'),
  page('batch-tryon','批量上身工作台',fashion,'将多件服装和多位模特按配对规则分别试穿。','批量试衣图',
    [{...garment,max:6},{...model,max:6}],
    [select('pairing','配对方式','顺序一对一|一件服装×多模特|多服装×一个模特|全部组合'),fit,shape,brief('设置整批共用的背景与拍摄要求')],
    '针对当前配对的服装与模特生成单张试穿图。保持人物身份和衣服细节，统一整批的摄影尺度、背景和光线。',{poseLibrary:true}),
  fittingPage('virtual-fitting'),
  page('garment-extract','服装提取',commerce,'从穿搭照片中提取上装、下装或完整套装。','服装提取图',
    [original],[select('target','提取类型','上衣提取|下装提取|连衣裙提取|全套服装提取'),
      select('lay','展示方式','正面平铺|自然立体'),brief('描述须保留的门襟、层叠、口袋或其他细节')],
    '仅提取所选衣物并展示完整结构，去除人体、道具和原场景，保留面料、门襟、口袋、印花和配色。'),
  page('series-design','服装系列设计',design,'由一张母款图延展多件单品，共用设计语言。','系列单品图',
    [slot('master','款式基准图','上传用于继承设计 DNA 的母款')],
    [{...multi('garments','系列单品组成',[...new Set([...garmentNames.split('|'),'短袖上衣','外套','长裤','半裙'])].join('|'),'连衣裙,阔腿裤'),minSelections:1,maxSelections:36},
      {...note('itemBriefs','逐款设计要求','每行填写 单品名称：本款要解决的设计问题'),maxLength:14000},
      multi('inherit','延续母款特征','领型|袖型|配色|材质|图案|设计元素'),
      ...section('设计 Brief',
        note('position','品牌定位','填写品牌定位与产品线'),
        note('customer','目标客群','为哪类消费者设计'),
        select('season','季节','春夏|秋冬|早春|盛夏|初秋|冬季|未指定'),
        note('occasion','使用场景','例如通勤、商务会面或周末社交'),
        select('priceBand','价格带','大众商业|中高端|轻奢|高定感|未指定'),
        note('coreStyle','核心风格','描述系列的风格关键词'),
        note('silhouette','廓形方向','说明版型、比例与结构线'),
        note('palettePlan','色彩规划','说明主色、辅色与配色比例'),
        note('fabrics','面料体系','填写材料、质感与面料组合'),
        note('dna','设计 DNA','列出需要继承的廓形、领袖、门襟或面料特征'),
        note('avoid','避免事项','说明整个系列应避免的细节')),
      ...section('延展与呈现',select('direction','延展幅度','适度延展|轻度延展|大胆延展'),
        select('styling','风格','沿用母款|通勤简约|休闲日常|法式优雅|轻户外|新中式|甜美浪漫|街头潮流'),
        select('paletteDirection','配色方向','沿用母款|同色层次|邻近配色|明暗对比|局部点色|四组配色比较'),
        select('presentation','呈现方式','白底成衣|模特上身'),
        select('backgroundTheme','背景与场景','默认白底|海岛度假|海边日落|法式街区|城市通勤|咖啡馆日常|花园田园|山野户外|新中式庭院|复古室内|轻奢酒店|节日派对|自定义'),
        select('backgroundMode','应用方式','场景背景|白底点缀'),
        {...select('backgroundDensity','点缀程度','适中|轻点缀|丰富'),when:{backgroundMode:'白底点缀'}},
        {...note('backgroundNotes','自定义背景','填写背景要求'),when:{backgroundTheme:'自定义'}}),
      brief('补充系列指令与其他要求')],
    '读取母款造型，提炼其廓形、结构线、材质与图案 DNA，针对当前目标单品形成同品牌系列中的一款独立设计。'),
  page('lineart-extract','服装线稿提取',design,'从成衣图片提取结构清晰的服装线稿。','服装线稿',
    [garment],[select('lineStyle','线稿样式','黑白线稿|彩色线稿'),select('scope','提取范围','提取整套|提取上衣|提取下装'),select('lineDetail','线条层次','轮廓与结构线|含可见明线与辅料|仅外轮廓'),brief('说明需要保留的衣片、缝线或部件')],
    '提取目标服装轮廓和关键结构，按原图可见视角与部件数量绘制款式平面图，只描出有依据的门襟、缝线、口袋和下摆。白色底，无文字、标注、尺寸表、推测的背面、纸样或细节分解图。'),
  page('moodboard','服装设计灵感板',design,'整合主题、色彩、面料和参考素材，生成设计灵感板。','设计灵感板',
    [slot('references','主题参考','上传表达主题、人物或场景的图片',false,6),slot('paletteReference','主配色参考','从这张图提取主色、辅色与点缀色',false),slot('materialReference','面料外观参考','提供面料纹理、光泽与表面特写',false)],
    [select('theme','灵感主题','色彩趋势|面料组合|风格主题|季节灵感'),select('language','文字语言','中文|英文|中英文'),
      note('audience','穿着者与场合','例如城市通勤者，春季骑行上下班'),brief('填写主题、色彩与面料关键词')],
    '以指定主题及语言编排一张服装设计灵感板，结合色卡、材质小样、造型参考与简短标注，构图有层次。标注只使用用户给出的材料事实、可见颜色和外观，如“格纹、针织纹理、斜纹外观、几何印花”。输入未注明时，不可从照片推断棉、羊毛、真丝、用料比例、克重、认证、价格或已验证的趋势。英文也只标注外观，如 Plaid、Knit Texture、Geometric Print。'),
  page('color-adjust','色彩调整',edit,'通过预设滤镜和五项色彩参数调整图片。','调色图',
    [original],[select('filter','预设滤镜',Object.keys(STUDIO_COLOR_PRESETS).join('|')),
      ...section('手动调色', slider('brightness','亮度',-100,100,0),slider('contrast','对比度',-100,100,0),slider('saturation','饱和度',-100,100,0),
      slider('hue','色相（°）',-180,180,0),slider('temperature','色温',-100,100,0))],
    '在原像素构图上应用选定滤镜及色彩偏移，保留图像尺寸、形状与纹理。',{action:'应用色彩调整',colorPresets:STUDIO_COLOR_PRESETS}),
  page('detail-page','详情页制作',commerce,'按平台、风格和屏数编排服装商品详情页。','详情页分屏',
    [slot('product','商品图','上传可展示款式、卖点和面料细节的商品图',true,6)],
    [select('platform','销售平台','淘宝|抖音|Amazon|Shopify'),select('style','视觉风格','简约干净|韩系温柔|日系清新|国潮新中式|高级轻奢|街头机能|极简欧美|纯色商务'),
      select('screens','屏数','3|5|8|10','5'),select('copyMode','成图文字','只用已核实资料|留白，后期排字'),note('productInfo','产品资料','填写已核实的面料成分、卖点、尺码或场景'),
      brief('填写整套详情页的品牌语气与整体要求'),...screenFields],
    '根据商品图规划主视觉、版型、面料、工艺和场景的顺序，生成指定屏的详情页图像。各屏使用统一网格、色系与字体；仅采用已提供的商品参数。'),
  page('category-transfer','跨品类迁移',design,'把一件服装的设计元素迁移到另一品类。','跨品类设计图',
    [slot('source','设计源图','上传含目标元素的服装图'),slot('targetBlock','目标基础款','可选，提供目标品类的结构、比例与开合参考',false)],
    [select('element','迁移元素','领型|袖型|印花图案|配色方案|面料材质|廓形风格|全元素迁移'),
      select('targetCategory','目标大类',Object.keys(garmentTypes).join('|')),
      ...Object.entries(garmentTypes).map(([category, items], i) => ({
        ...select('targetItem'+i,'目标单品',items.join('|')), when:{targetCategory:category},
      })),note('elementMapping','源部位与目标落点','例如把夹克胸袋的褶裥转到半裙侧袋'),brief('说明需要保留的配色、尺度与比例')],
    '在指定目标单品的正确结构上应用源款元素，保持目标品类的穿着方式，合理重构面料、接缝和结构细节。'),
  page('seamless-repeat','面料花型循环',textile,'制作四方连续或横纵二方连续的印花单元。','连续纹样单元',
    [pattern],[select('repeatType','花型循环类型','四方连续|二方连续（横）|二方连续（纵）|镜像四方连续'),brief('补充花型密度、主题与底色')],
    '仅输出一个可重复使用的纹样单元；四方连续需左右及上下边缘均能衔接，二方连续按指定轴衔接。遇条纹、格纹与几何连续线，必须满幅跨边接续且保持线宽和相位，严禁在四周套一圈齐切的纯底边框。准确核对每一处跨边界的纹样，不能在相对边缘精确接回的花朵和叶片完整放入单元内；对散点花型，所有独立纹样错落且完整，四边各留短边约3%的均匀底色；末端不碰边，不留孤立细线、半片叶或碎花。'),
  page('style-blend','风格融合',design,'将参考款的结构、面料或元素融合进主体服装。','融合设计图',
    [slot('garment','主体服装','提供需要保留整体结构的服装'),slot('style','风格参考','提供要借鉴的风格、材质或元素')],
    [select('blendMode','融合方式','结构嫁接|面料置换|元素点缀|风格融合'),select('blendScope','参考应用范围','按融合方式决定|整件衣身|领口与门襟|袖身与袖口|腰部与下摆|口袋与局部装饰'),brief('描述主体款需要保留的特征与参考款的借鉴部位')],
    '分别识别主体和风格参考，按指定方式融合。保持主体服装可辨，借鉴参考图的设计语言，同时确保结构合理、材质连续。'),
];
