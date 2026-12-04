import {runImageBatch} from './image-batch.js';
import {closestStudioAspect,imageAspect,motherInput} from './mother-canvas';
import {garmentDesignDirections,seriesItemBriefs} from './studio-garment-design';
import {transferStudioLight} from './studio-relight.js';
import {titleMoodboard} from './studio-moodboard.js';
import {ApiError, appliesToSingleCategory, detailScreenField, legacyFittingPages, STUDIO_TOOL_PAGES, type StudioToolPage, type TaskSpec, type WorkflowPlan} from '@zhixu/contracts';
import {z} from 'zod';
import sharp from 'sharp';
import type {WorkflowCallbacks, WorkflowImage, WorkflowServices} from './index';
import {libraryPose, poseImage} from './pose-library';
import {validateParameterMetadata} from './parameter-metadata';
import {mirrorRepeat, exactInkPairs, replaceExactInks, lowContrastStructureGuide, placementGuide, boxStencil, protectOutsideMask, doublePattern, cleanPattern, patternLinework, closeRepeatEdges, repeatFlatGround, checkDoubleSize, validateMaskAspect} from './studio-textile-delivery';
import {PHOTO_GARMENT_ONLY} from './photo-garment-only';
import {heroScale,whiteProductHero} from './studio-product-hero';
import {runStudioPixelTool} from './studio-pixel-tools';

export const STUDIO_WORKFLOW_VERSION = 'studio-tools-20261124.1';
const SERIES_SELECTION_VERSION = 'studio-series-selection-20261127.1';
const PATTERN_LINE_REFERENCE_VERSION='studio-pattern-reference-20261127.2';
const PATTERN_REFERENCE_VERSION = 'studio-pattern-reference-20261127.1';
const PATTERN_CUSTOM_PALETTE_VERSION = 'studio-pattern-recolor-20261203.1';
const FITTING_VERSION='studio-model-fitting-20261128.1';
const INPUT_BOUNDARIES_VERSION='studio-input-boundaries-20261203.1';
const fittingTools=new Set(['dynamic-tryon','virtual-fitting']);
const scopedStudioTools=new Set([
 'inspiration','reverse-prompt','outpaint','cutout','relight','hero-optimize',
 ...fittingTools,'print-placement','pattern-drape','pattern-extract','pattern-generate',
 'pattern-recolor','pattern-transfer','pattern-upscale','scene-swap','angle-display',
 'pose-variants','local-redesign','batch-tryon','garment-extract','series-design',
 'lineart-extract','moodboard','detail-page','category-transfer','seamless-repeat','style-blend',
]);
function priorStudioWorkflowVersion(id:string){
 if(id==='dynamic-tryon'||id==='virtual-fitting')return FITTING_VERSION;
 if(id==='pose-variants')return 'studio-pose-selection-20261128.1';
 if(id==='pattern-generate')return PATTERN_LINE_REFERENCE_VERSION;
 if(id==='pattern-recolor')return PATTERN_CUSTOM_PALETTE_VERSION;
 if(id==='series-design')return SERIES_SELECTION_VERSION;
 return STUDIO_WORKFLOW_VERSION;
}
export function studioWorkflowVersion(id:string){
 return scopedStudioTools.has(id)?INPUT_BOUNDARIES_VERSION:priorStudioWorkflowVersion(id);
}

export function studioPage(id:string,version?:string){
 if(version===STUDIO_WORKFLOW_VERSION){
  const legacy=legacyFittingPages.find(page=>page.id===id);
  if(legacy)return legacy;
 }
 return STUDIO_TOOL_PAGES.find(page=>page.id===id);
}
const csv = (v: unknown) => String(v ?? '').split(/[,，]/).map(x => x.trim()).filter(Boolean);
const invalid = (message: string): never => {throw new ApiError('INVALID_WORKFLOW',message,400);};
type Slot = TaskSpec['inputs'][number];
interface Output {label:string; inputs:Slot[]; poseId?:string}

function activeStudioField(
 toolId:string, field:string, choices:TaskSpec['parameters'], referencePose:boolean,
){
 if(toolId==='pattern-generate'&&choices.transfer==='线稿提取'){
  return field==='transfer';
 }
 if(field==='creativePrompt'){
  if(toolId==='lineart-extract'&&choices.lineDetail==='仅外轮廓')return false;
  if(toolId==='pattern-extract'&&choices.extractMode==='去色线稿')return false;
  if(referencePose&&(toolId==='pose-variants'||fittingTools.has(toolId)))return false;
  if(toolId==='hero-optimize'&&csv(choices.optimizations).includes('纯白背景'))return false;
 }
 if(toolId==='series-design'){
  const inherited=csv(choices.inherit);
  if(inherited.includes('配色')&&['paletteDirection','palettePlan'].includes(field))return false;
  if(inherited.includes('材质')&&field==='fabrics')return false;
 }
 return true;
}

const scopedBriefPurposes:Record<string,string>={
 'outpaint':'新增区域的景物、光线与连续性',
 'relight':'照明氛围及需要清楚呈现的纹理',
 'hero-optimize':'所选场景下的摄影布光与摆放细节',
 'print-placement':'所选工艺的针脚、表面光泽和厚薄',
 'pattern-drape':'有效衣片内的纹样排列方式',
 'pattern-extract':'待提取的纹样与细节',
 'pattern-recolor':'色卡的主辅分工、色量与底色',
 'pattern-transfer':'已选风格的笔触强弱与留白程度',
 'pattern-upscale':'需要看清的原图笔触与边缘',
 'scene-swap':'新背景内的布景与环境细节',
 'angle-display':'指定机位的布光与需要展示的衣物细节',
 'local-redesign':'有效范围内的部件修改与接缝细节',
 'batch-tryon':'各配对共用的拍摄环境与灯光',
 'garment-extract':'所选衣物需要还原的细节',
 'series-design':'未锁定的系列共用设计信息',
 'lineart-extract':'当前线条层次内的衣片与可见结构',
 'moodboard':'主题构图、视觉关系和排版氛围',
 'detail-page':'整套详情页的视觉氛围',
 'category-transfer':'已选元素在目标单品上的比例和呼应',
 'seamless-repeat':'所选循环方向内的密度、主题和底色',
 'style-blend':'当前融合方式与部位内的细节',
};

const reversePromptFocus:Record<string,string>={
 '服装版型与工艺':'将可见廓形、衣长、领袖、开合和结构线写成可复用的中文生图提示词。省略人物身份、拍摄环境及不可见工艺。',
 '面料与花型':'将可见面料纹理、组织外观、花型大小、排列、疏密和配色写成可复用的中文生图提示词。未知纤维、克重、纱支留空。',
 '摄影构图与光线':'将取景范围、机位、留白、环境、光向与光线软硬写成可复用的中文摄影指令。省略服装款式、面料和人物身份。',
};

function requestsLockedChange(text:string, attribute:RegExp){
 return text.split(/[，。；、,;\n]|并且|同时|但|并(?=保留|改|换|更换|调整)/u).some(clause=>{
  const wanted=/更换|替换|重做|改变|改掉|改为|改成|调整|去掉|移除|重新设计|改领|改袖|换色|换面料|改\s*(?=圆领|V\s*领|翻领|高领|短袖|长袖)/iu.exec(clause);
  if(!wanted||/(?:不要|不必|无需|别|不用|禁止)\s*$/u.test(clause.slice(0,wanted.index)))return false;
  return attribute.test(clause);
 });
}

function visualBriefWithoutCopy(value:string){
 return value.split(/[\n；;。]/u).map(part=>part.trim()).filter(part=>!/^\s*(?:标题|促销文案|售价|价格|正文|标语)\s*[:：]|^(?:写上|写明|印上|标价|添加(?:标题|文案|售价|标语))/u.test(part)).join('。');
}

type RedesignBox={x:number;y:number;width:number;height:number;note?:string;referenceImageId?:string};

function normalizeStudioInputs(s:TaskSpec, parameters:TaskSpec['parameters']){
 if(s.toolId==='inspiration'){
  const locks=csv(parameters.locks);
  const description=String(parameters.creativePrompt??'');
  for(const [lock,attribute] of [
   ['领型',/领型|领口|圆领|V\s*领|翻领|高领|立领/iu],
   ['袖型',/袖型|袖长|长袖|短袖|无袖/u],
   ['门襟',/门襟|单排扣|双排扣|拉链开合/u],
   ['面料',/面料|织物|材质/u],
  ] as const){
   if(locks.includes(lock)&&requestsLockedChange(description,attribute)){
    invalid(`本次已锁定${lock}。请解除锁定或调整创作描述`);
   }
  }
 }
 if(s.toolId==='pattern-transfer'){
  if(parameters.style==='跟随风格参考图'){
   if(!s.inputs.some(input=>input.role==='styleReference'))invalid('请添加风格样张');
  }else{
   s.inputs=s.inputs.filter(input=>input.role!=='styleReference');
  }
 }
 if(s.toolId==='detail-page'&&parameters.copyMode==='留白，后期排字'){
  for(const [key,value] of Object.entries(parameters)){
   if((key==='creativePrompt'||key.startsWith('screenBrief'))&&typeof value==='string'){
    parameters[key]=visualBriefWithoutCopy(value);
   }
  }
  delete parameters.productInfo;
 }
 if(s.toolId==='pattern-generate'){
  const palette=csv(parameters.palette),layout=csv(parameters.layout),texture=csv(parameters.texture);
  if(palette.includes('单色')&&palette.some(option=>['双色撞色','高饱和撞色','白底彩花'].includes(option))){
   invalid('单色与多色配色只能选择一种');
  }
  if(palette.includes('低饱和莫兰迪')&&palette.includes('高饱和撞色')){
   invalid('请选择一个配色饱和度方向');
  }
  if(layout.includes('疏密紧凑')&&layout.includes('稀疏散点')){
   invalid('紧凑排布与稀疏散点只能选择一种');
  }
  if(texture.includes('写实')&&texture.some(option=>['线稿','单线白描'].includes(option))){
   invalid('请选择线稿或写实中的一种画风');
  }
 }
 if(s.toolId==='local-redesign'){
  const parts=csv(parameters.parts),locked=csv(parameters.preserve);
  if(parts.includes('领口')&&locked.includes('领型'))invalid('请在修改领口和保留领型之间选择一种');
  if(parts.includes('口袋')&&locked.includes('口袋'))invalid('请在修改口袋和保留口袋之间选择一种');
  const boxes=JSON.parse(String(parameters.regionNotes??'[]')) as RedesignBox[];
  for(const [i,first] of boxes.entries()){
   for(const [j,second] of boxes.entries()){
    if(j<=i||(first.note?.trim()===second.note?.trim()&&first.referenceImageId===second.referenceImageId))continue;
    const width=Math.min(first.x+first.width,second.x+second.width)-Math.max(first.x,second.x);
    const height=Math.min(first.y+first.height,second.y+second.height)-Math.max(first.y,second.y);
    if(width>0.00001&&height>0.00001)invalid(`选区 ${i+1} 和 ${j+1} 重叠，且修改要求不同。请调整选区或统一说明`);
   }
  }
 }
}

export function studioEditGeometry(spec:TaskSpec, inputs=spec.inputs, protectBoxes=true){
 const {toolId,parameters}=spec;
 const maskedTool=toolId==='local-redesign'||toolId==='pattern-drape';
 const stencilIndex=maskedTool?inputs.findIndex(input=>input.role==='mask'):-1;
 const boxes:{x:number;y:number;width:number;height:number}[]=
  toolId==='local-redesign'&&(protectBoxes||!parameters.parts&&!parameters.partBriefs)
   ?JSON.parse(String(parameters.regionNotes??'[]')):[];
 const doubled=toolId==='pattern-upscale'&&String(parameters.enhancement).startsWith('2x');
 return {stencilIndex,boxes,sourceGeometry:stencilIndex>=0||boxes.length>0||doubled};
}

function outputs(page:StudioToolPage,s:TaskSpec):Output[] {
 const item=(label:string,inputs=s.inputs)=>({label,inputs});
 const p=s.parameters;
 if(page.id==='pose-variants' && s.parameters.poseLibraryIds){
  return String(s.parameters.poseLibraryIds).split(',').map(id=>{
   const pose=libraryPose(id);
   return {...item(pose.name+' · '+pose.angle),poseId:id};
  });
 }
 if(page.id==='pose-variants'&&s.inputs.some(i=>i.role==='poseReference')){
  const models=s.inputs.filter(i=>i.role==='model');
  return s.inputs.filter(i=>i.role==='poseReference').map((ref,i)=>item('参考姿势 '+(i+1),[...models,ref]));
 }
 if(page.id==='angle-display'||page.id==='series-design'){
  const values=csv(page.id==='angle-display'?p.angles:p.garments);
  if(!values.length)invalid('请至少选择一个要生成的项目');
  return values.map(v=>item(v));
 }
 if(page.id==='detail-page'){
  const n=parseInt(String(p.screens),10);
  if(!Number.isInteger(n)||n<1||n>12)invalid('请选择有效的详情页屏数');
  return Array.from({length:n},(_,i)=>item('详情页 第'+(i+1)+'/'+n+'屏'));
 }
 if(page.id==='batch-tryon'){
  const garments=s.inputs.filter(i=>i.role==='garment'), models=s.inputs.filter(i=>i.role==='model');
  const pair=(g:Slot,m:Slot)=>item('服装 '+(garments.indexOf(g)+1)+' · 模特 '+(models.indexOf(m)+1),[g,m]);
  let available:Output[];
  if(p.pairing==='全部组合')available=garments.flatMap(g=>models.map(m=>pair(g,m)));
  else if(p.pairing==='一件服装×多模特'){
   if(garments.length!==1)invalid('当前配对模式需要一件服装');
   available=models.map(m=>pair(garments[0]!,m));
  }else if(p.pairing==='多服装×一个模特'){
   if(models.length!==1)invalid('当前配对模式需要一个模特');
   available=garments.map(g=>pair(g,models[0]!));
  }else{
   if(garments.length!==models.length)invalid('顺序配对要求服装和模特数量相同');
   available=garments.map((g,i)=>pair(g,models[i]!));
  }
  if(p.pairSelection===undefined)return available;
  const key=(output:Output)=>JSON.stringify(output.inputs.map(i=>i.inputId));
  const requested=(JSON.parse(String(p.pairSelection)) as [string,string][]).map(value=>JSON.stringify(value));
  const selected=new Set(requested);
  const deliveries=available.filter(output=>selected.has(key(output)));
  if(deliveries.length!==requested.length)invalid('试穿配对与上传素材不一致，请重新核对');
  return deliveries;
 }
 return [item(page.outputLabel)];
}

export function studioPlan(page:StudioToolPage,s:TaskSpec,version:string):WorkflowPlan {
 const scoped=version===INPUT_BOUNDARIES_VERSION;
 const fitting=version===FITTING_VERSION||scoped&&fittingTools.has(page.id);
 const separateSingleDesign = page.id==='single-design' && page.modes.some(mode=>mode.id===s.mode);
 const retry=s.operation==='retry'&&s.followUp?.action==='retry'&&!!s.outputSelection?.length;
 if((version!==STUDIO_WORKFLOW_VERSION && version!==studioWorkflowVersion(page.id) &&
  version!==priorStudioWorkflowVersion(page.id) && !(page.id==='pattern-generate'&&version===PATTERN_REFERENCE_VERSION))||s.operation!=='generate'&&!retry||(s.mode!=='default'&&!separateSingleDesign)||s.regions.length)invalid('当前工具操作不可用');
 if(separateSingleDesign){
  if(Object.keys(s.parameters).some(key=>key!=='creativePrompt'))invalid('请提交当前生成方式的创作描述');
  if(s.mode==='text'){
   if(s.inputs.length)invalid('文字生成只使用创作描述，请切换到草图生成以使用草图');
   if(!String(s.parameters.creativePrompt??'').trim())invalid('请填写创作描述');
  }else if(!s.inputs.some(input=>input.role==='sketch'))invalid('请导入或绘制草图');
 }
 for(const image of s.inputs)if(!page.inputs.some(slot=>slot.id===image.role) && !(page.id==='local-redesign' && image.role==='regionReference'))invalid('图片用途不可用');
 for(const slot of page.inputs){
  const n=s.inputs.filter(image=>image.role===slot.id).length;
  if(slot.required&&!n)invalid('请添加'+slot.label);
  const limit=page.id==='pose-variants'&&slot.id==='poseReference'&&version===STUDIO_WORKFLOW_VERSION?10:slot.max;
  if(n>limit)invalid(slot.label+'最多可添加 '+limit+' 张');
 }
 s.inputs.sort((a,b)=>a.ordinal-b.ordinal);
 const parameters:TaskSpec['parameters']={};
 const allowed=new Set(page.fields.map(f=>f.id));
 if(page.id==='angle-display'){
  if(!s.inputs.length)invalid('请添加商品拍摄参考');
  for(const key of ['detailReferences','viewRegions','detailType'])allowed.add(key);
  validateParameterMetadata(s);
  const detailSlots=s.inputs.filter(slot=>slot.role==='detailReferences');
  const notes:{imageId:string;part:string}[]=JSON.parse(String(s.parameters.detailReferences??'[]'));
  if(notes.length!==detailSlots.length || new Set(notes.map(ref=>ref.imageId)).size!==notes.length ||
     detailSlots.some(slot=>!notes.some(ref=>ref.imageId===slot.inputId)))invalid('每张细节参考图需要对应一个部位说明');
  for(const key of ['detailReferences','viewRegions','detailType']){
   if(s.parameters[key]!==undefined)parameters[key]=s.parameters[key]!;
  }
 }
 if(page.id==='local-redesign'){allowed.add('regionNotes');allowed.add('partBriefs');}
 if(page.id==='batch-tryon')allowed.add('pairSelection');
 if(page.id==='pose-variants')allowed.add('poseLibraryIds');
 if(page.poseLibrary){allowed.add('poseLibraryId');allowed.add('poseLibraryLabel');}
 for(const key of Object.keys(s.parameters))if(!allowed.has(key))invalid('未知设置：'+key);
 const merged={...Object.fromEntries(page.fields.map(f=>[f.id,f.defaultValue])),...s.parameters};
 // Clients with an older dynamic try-on form always supplied a model photo.
 if(fitting && page.id==='dynamic-tryon' && s.parameters.modelMode===undefined && s.inputs.some(input=>input.role==='model'))merged.modelMode='使用模特照片';
 if(scoped && page.id==='pattern-transfer' && s.parameters.style===undefined &&
    s.inputs.some(input=>input.role==='styleReference'))merged.style='跟随风格参考图';
 if(scoped && page.id==='pattern-recolor' && merged.paletteDirection!=='精确色值替换' &&
    /#[\da-f]{6}\b/i.test(String(merged.colors??'')))merged.paletteDirection='自定义';
 const fixedProof=page.id==='print-placement'&&merged.technique==='平面定位校样' ||
  page.id==='pattern-extract'&&merged.extractMode==='平面原稿描线' ||
  page.id==='seamless-repeat'&&merged.repeatType==='镜像四方连续';
 const referencePose=!!(s.parameters.poseLibraryId||s.parameters.poseLibraryIds||
  s.inputs.some(input=>input.role==='poseReference'));
 for(const f of page.fields){
  if(separateSingleDesign && f.id!=='creativePrompt')continue;
  if(['promptFocus','cutoutDelivery','samplingArea'].includes(f.id) && s.parameters[f.id]===undefined)continue;
  if(['itemBriefs','developmentAxis','lineDetail','audience','elementMapping','blendScope'].includes(f.id) && s.parameters[f.id]===undefined)continue;
  if(page.id==='single-design' && !appliesToSingleCategory(f.id,String(merged.category??'')))continue;
  // Preserve normalized parameters when replaying a series quote created before these controls.
  if(page.id==='series-design' && (f.id==='inherit' || f.group==='延展与呈现' || f.group==='设计 Brief' && !['position','season','priceBand','dna'].includes(f.id)) && s.parameters[f.id]===undefined)continue;
  // Previously issued quotes contain none of the optional composition controls.
  if(['framing','lightingBlend','lay','copyMode'].includes(f.id)&&s.parameters[f.id]===undefined)continue;
  // Published quotes from the original camera tool do not carry a background setting.
  if(page.id==='angle-display'&&f.id==='background'&&s.parameters.background===undefined)continue;
  if(page.id==='pattern-recolor'&&f.id==='edgeTolerance'&&s.parameters.edgeTolerance===undefined)continue;
  if(page.id==='pattern-drape'&&f.id==='printDirection'&&s.parameters.printDirection===undefined)continue;
  if(f.id==='creativePrompt'&&fixedProof)continue;
  if(scoped && !activeStudioField(page.id,f.id,merged,referencePose))continue;
  if(page.id==='pattern-recolor'&&merged.paletteDirection==='精确色值替换'&&['creativePrompt','colors'].includes(f.id))continue;
  if(Object.entries(f.when??{}).some(([k,v])=>merged[k]!==v))continue;
  let v=merged[f.id];
  switch(f.type){
   case 'select': if(!f.options?.includes(String(v)))invalid(f.label+'选项无效');break;
   case 'multiselect': {
    const choices=csv(v);
    if(typeof v!=='string'||choices.some(x=>!f.options?.includes(x)))invalid(f.label+'选项无效');
    const selected=[...new Set(choices)];
    if(page.id!=='series-design' || version!==STUDIO_WORKFLOW_VERSION){
     if(f.minSelections!==undefined && selected.length<f.minSelections)invalid(f.label+'至少选择 '+f.minSelections+' 项');
     if(f.maxSelections!==undefined && selected.length>f.maxSelections)invalid(f.label+'最多选择 '+f.maxSelections+' 项');
    }
    v=selected.join(',');break;
   }
   case 'range': if(v===''||typeof v==='boolean'||!Number.isFinite(Number(v))||Number(v)<f.min!||Number(v)>f.max!)invalid(f.label+'超出范围');v=Number(v);break;
   case 'toggle': if(typeof v!=='boolean')invalid(f.label+'选项无效');break;
   case 'textarea': if(typeof v!=='string'||v.length>(f.maxLength??2000))invalid(f.label+'内容过长');break;
  }
  parameters[f.id]=v;
 }
 if(page.id==='pose-variants' && s.parameters.poseLibraryIds!==undefined){
  const ids=typeof s.parameters.poseLibraryIds==='string'?s.parameters.poseLibraryIds.split(','):[];
  if(!ids.length || ids.length>6 || ids.some(id=>!id) || new Set(ids).size!==ids.length)invalid('请选择 1 至 6 个不同的动作');
  if(s.parameters.poseLibraryId || s.inputs.some(i=>i.role==='poseReference'))invalid('请选择一种姿势参考来源');
  const poses=ids.map(libraryPose);
  parameters.poseLibraryIds=ids.join(',');
  parameters.poseLibraryLabel=poses.map(p=>p.name+' · '+p.angle).join('、');
 }
 if(page.poseLibrary&&s.parameters.poseLibraryId){
  if(scoped&&page.id==='pose-variants'&&s.inputs.some(input=>input.role==='poseReference'))invalid('请选择一种姿势参考来源');
  const pose=libraryPose(s.parameters.poseLibraryId);
  parameters.poseLibraryId=pose.id;parameters.poseLibraryLabel=pose.name+' · '+pose.angle;
 }
 if(page.id==='series-design' && parameters.itemBriefs)seriesItemBriefs(parameters);
 if(page.id==='local-redesign'&&s.parameters.regionNotes){
  let rows:unknown;
  try{rows=JSON.parse(String(s.parameters.regionNotes));}catch{invalid('选区数据无效');}
  const coord=z.number().min(0).max(1);
  const regions=z.array(z.object({x:coord,y:coord,width:coord.positive(),height:coord.positive(),note:z.string().max(2000),referenceImageId:z.string().min(1).max(100).optional()}).strict()
    .refine(v=>v.x+v.width<=1.000001&&v.y+v.height<=1.000001)).max(12).safeParse(rows);
  if(!regions.success)return invalid('选区范围无效');
  for(const region of regions.data){
   if(region.referenceImageId && !s.inputs.some(i=>i.inputId===region.referenceImageId))invalid('选区参考图不存在');
  }
  parameters.regionNotes=JSON.stringify(regions.data);
 }
 if(page.id==='local-redesign'){
  const parts=s.inputs.filter(i=>i.role==='partReferences');
  if(parts.length || s.parameters.partBriefs){
   let raw:unknown;try{raw=JSON.parse(String(s.parameters.partBriefs));}catch{invalid('部位参考说明无效');}
   const parsed=z.array(z.object({imageId:z.string(),description:z.string().trim().min(1).max(2000)}).strict()).max(6).safeParse(raw);
   if(!parsed.success || parsed.data.length!==parts.length || parts.some(i=>!parsed.data.some(row=>row.imageId===i.inputId)))return invalid('请注明每张参考图对应的部位与要求');
   parameters.partBriefs=JSON.stringify(parsed.data);
  }
  const links=new Set((JSON.parse(String(parameters.regionNotes??'[]')) as {referenceImageId?:string}[]).map(r=>r.referenceImageId));
  if(s.inputs.some(i=>i.role==='regionReference'&&!links.has(i.inputId)))invalid('参考图未关联修改部位');
 }
 if(page.id==='batch-tryon'&&s.parameters.pairSelection!==undefined){
  try{
   const submitted=JSON.parse(String(s.parameters.pairSelection));
   const selection=z.array(z.tuple([z.string().min(1).max(100),z.string().min(1).max(100)])).min(1).max(36);
   parameters.pairSelection=JSON.stringify(selection.parse(submitted));
  }catch{invalid('请选择有效的试穿配对');}
 }
 if(page.id==='hero-optimize'){
  const options=csv(parameters.optimizations);
  if(!options.length&&!String(parameters.creativePrompt??'').trim())invalid('请选择优化方向或填写展示要求');
  if(options.includes('纯白背景')&&options.includes('场景展示'))invalid('纯白背景与场景展示只能选择一种');
  if(!options.includes('居中构图'))delete parameters.framing;
 }
 if((page.id==='virtual-fitting'||fitting) && parameters.modelMode==='自动生成模特')s.inputs=s.inputs.filter(i=>i.role!=='model');
 if(page.id==='scene-swap' && parameters.scene!=='自定义')s.inputs=s.inputs.filter(i=>i.role!=='background');
 if(page.id==='scene-swap' && parameters.scene==='自定义' && !s.inputs.some(i=>i.role==='background')&&!String(parameters.creativePrompt??'').trim())invalid('请上传背景参考或描述自定义场景');
 if((page.id==='virtual-fitting'||fitting)&&parameters.modelMode==='使用模特照片'&&!s.inputs.some(i=>i.role==='model'))invalid('请选择模特照片');
 const exactRecolor=page.id==='pattern-recolor'&&parameters.paletteDirection==='精确色值替换';
 if(exactRecolor)try{exactInkPairs(String(parameters.inkPairs??''));}catch(error){invalid((error as Error).message);}
 if(page.id==='pattern-recolor'&&(scoped||version===PATTERN_CUSTOM_PALETTE_VERSION) && parameters.paletteDirection==='自定义' &&
    !String(parameters.colors??'').trim() && !String(parameters.creativePrompt??'').trim()){
  invalid('请输入目标色卡，或描述想要的配色');
 }
 if(page.id==='single-design'){
  if(!parameters.category && Object.entries(parameters).some(([key,value])=>
    !['creativePrompt','brand'].includes(key) && String(value).trim()))invalid('使用设计选项时请先选择服装品类');
 }
 if(page.id==='single-design'||page.id==='inspiration'){
  s.outputSettings??={aspectRatio:'auto',resolution:'2K',count:2};
  if(s.outputSettings.aspectRatio==='3:4')invalid('请选择'+page.name+'支持的出图比例');
 }
 // Previously quoted pattern jobs may have used a description without a reference.
 if(page.id==='pattern-generate'&&(scoped||version===PATTERN_REFERENCE_VERSION||version===PATTERN_LINE_REFERENCE_VERSION))for(const slot of page.inputs){
  const requirements=Object.entries(slot.requiredWhen??{});
  if(version===PATTERN_REFERENCE_VERSION&&parameters.transfer==='线稿提取')continue;
  if(requirements.length && requirements.every(([key,values])=>values.includes(String(parameters[key]))) &&
   !s.inputs.some(image=>image.role===slot.id))invalid('请添加'+slot.label);
 }
 if(scoped){
  normalizeStudioInputs(s,parameters);
  if((page.id==='outpaint'||page.id==='relight')&&s.outputSettings){
   s.outputSettings={...s.outputSettings,aspectRatio:'auto'};
  }
 }
 s.parameters=parameters;
 if(page.id==='pattern-generate'&&!s.inputs.length&&!String(parameters.creativePrompt??'').trim())invalid('请输入创作描述或添加参考图');
 const candidates=outputs(page,s),analysis=page.outputKind==='analysis',settings=s.outputSettings;
 if(parameters.poseLibraryIds && settings && settings.count!==candidates.length)invalid('出图张数须与所选动作数一致');
 const grouped=page.id==='pose-variants'&&(!!parameters.poseLibraryIds||s.inputs.some(i=>i.role==='poseReference'))||['series-design','angle-display','detail-page','batch-tryon'].includes(page.id);
 const pixelEnhancement=page.id==='pattern-upscale'&&s.parameters.enhancement!=='2x放大(增强细节)';
 const limit=analysis||page.id==='color-adjust'||pixelEnhancement||exactRecolor||fixedProof?1:['single-design','inspiration'].includes(page.id)?4:grouped?candidates.length:6;
 if((analysis||page.id==='color-adjust'||exactRecolor||fixedProof)&&settings)invalid('此操作无需设置图片规格');
 if(settings&&settings.count>limit)invalid('张数超过当前工具的可选范围');
 const count=settings?.count??(grouped?limit:1);
 let items=Array.from({length:count},(_,i)=>({key:'result-'+(i+1),label:candidates[i]?.label??page.outputLabel+' '+(i+1),kind:page.outputKind,operation:s.operation}));
 if(s.outputSelection?.length){
  if(s.outputSelection.some(k=>!items.some(x=>x.key===k)))invalid('选中的输出不存在');
  items=items.filter(x=>s.outputSelection!.includes(x.key));
 }
 return {spec:s,version,items,maxOutputCount:limit,capabilities:['palette-extract','color-adjust'].includes(page.id)||pixelEnhancement||exactRecolor||fixedProof?[]:analysis?['vision']:['image-edit']};
}

const patternStyleDirections:Record<string,string>={
 '水彩渲染':'透明薄洗，自然水痕和局部干边，色层可透见纸底。',
 '油画笔触':'用厚实的不透明色块及可见的宽笔触塑形，笔锋沿轮廓转向，在图形内部保留颜料堆叠的肌理。',
 '版画效果':'以木刻刀痕、清晰负形和大块实色构造明暗，保留手工刻印的粗细差异。',
 '水墨国风':'淡墨晕染衔接浓墨和飞白，利用留白塑造形体，避免均匀填色。',
 '像素艺术':'用低分辨率网格上的方块和阶梯形轮廓描绘，使用有限色阶和成组像素，保持边缘清楚。',
 '素描线稿':'用铅笔轮廓、线条轻重和排线构造体积，保留纸白。',
 '水粉插画':'用哑光不透明水粉分块覆盖，明暗平涂交界处可见干笔扫痕，保持轻盈清楚的大色面。',
 '剪纸拼贴':'把每个纹样构成剪切色纸片，表现裁切边、纸片搭接与微小投影，维持原有负空间。',
 '蓝晒印花':'呈现普鲁士蓝感光纸与浅色曝光剪影，边缘有柔和曝光层次。',
 '刺绣纹理':'用方向清晰的绣线填满图形：轮廓沿边走针，内部用并列缎面针，枝条用回针；表现线束反光与底布纹理。',
 '彩绘玻璃':'在原纹样轮廓内用铅条分隔有透光层次的玻璃色片，让轮廓与色片共同塑形。',
 '孔版套印':'使用少量专色色版、可见颗粒网点与轻微套色偏移，原图形轮廓与布局保持稳定。',
};

const sourceLockMeaning:Record<string,string>={廓形:'服装外轮廓',比例:'衣长和各段比例',领型:'领座与领口结构',袖型:'袖山和袖身结构',门襟:'开合方式和门襟结构',配色:'主辅色及其分布关系',面料:'材质与表面肌理',图案:'印花和纹样',细节:'口袋、扣件及装饰细节'};
function inspirationLayout(text:string):'grid'|'row'|undefined {
 const clauses=text.split(/[，,。；;！？\n]/u);
 const requested=(pattern:RegExp)=>clauses.some(clause=>{
  const match=pattern.exec(clause);
  return match && !/(?:不要|不需要|无需|避免|禁止|不用)(?:做成|生成|展示|制作|采用|使用|做|用)?\s*$/u.test(clause.slice(0,match.index));
 });
 if(requested(/(?:四|4)宫格(?:完整)?(?:展示|排版|呈现)/u))return 'grid';
 if(requested(/(?:3|三)\s*(?:款(?!颜色|配色|面料|辅料|纽扣|花纹|花型)|套(?=$|\s|服装|造型|搭配|设计|方案)|个方案|种(?:不同的?)?(?:款式|新款|造型|(?:设计|改款)?方案))/u))return 'row';
}

function singleDesignAspect(p:TaskSpec['parameters'], choice?:string, layout?:'grid'|'row') {
 if(choice && choice!=='auto')return choice;
 const text=String(p.creativePrompt??'');
 const explicit=text.match(/(?:^|[^0-9])((?:9\s*[:：]\s*16|16\s*[:：]\s*9|1\s*[:：]\s*1|2\s*[:：]\s*3|3\s*[:：]\s*2))(?![0-9])/);
 if(explicit)return explicit[1]!.replace(/\s/g,'').replace('：',':');
 if(layout==='row')return '3:2';
 if(/超宽屏|电影宽屏|widescreen/i.test(text))return '16:9';
 if(/横版|横向|横图|横构图|宽幅|并排|横排|三列|左右对比|landscape/i.test(text))return '3:2';
 if(/手机竖屏|短视频封面|vertical wallpaper/i.test(text))return '9:16';
 if(/竖版|竖向|竖图|全身人像|人物全身|海报/.test(text))return '2:3';
 if(/正方形|方形构图|方图|正方画幅|square/i.test(text))return '1:1';
 return layout==='grid'?'1:1':'2:3';
}

export function designCanvasAspect(spec:TaskSpec){
 const choice=spec.outputSettings?.aspectRatio;
 if(choice && choice!=='auto')return choice;
 const mother=motherInput(spec);
 const text=String(spec.parameters.creativePrompt??'');
 const layout=spec.toolId==='inspiration'?inspirationLayout(text):undefined;
 if(mother && !layout)return 'auto';
 return singleDesignAspect(spec.parameters,choice,layout);
}

async function studioAspect(pageId:string,choice:string|undefined,source:WorkflowImage|undefined,poseFrame?:WorkflowImage){
 if(choice && choice!=='auto')return choice;
 const framingSource=poseFrame??source;
 if(framingSource)return imageAspect(framingSource);
 if(['pattern-generate','seamless-repeat','pattern-extract'].includes(pageId))return '1:1';
 return '3:4';
}

export async function executeStudioPage(page:StudioToolPage,plan:WorkflowPlan,uploads:Map<string,WorkflowImage>,services:WorkflowServices,callbacks:WorkflowCallbacks,signal?:AbortSignal){
 const s=plan.spec, settings=s.outputSettings;
 const scoped=plan.version===INPUT_BOUNDARIES_VERSION;
 const fitting=plan.version===FITTING_VERSION||scoped&&fittingTools.has(page.id);
 const candidates=outputs(page,s);
 await runImageBatch(plan.items,async item=>{
  signal?.throwIfAborted();
  const i=Number(item.key.slice(7))-1, output=candidates[i]??candidates[0]!;
  const images=output.inputs.map(d=>uploads.get(d.inputId)??invalid('原始图片尚未完整上传'));
  await callbacks.onItemStart(item.key);
  let result:WorkflowImage & {metadata?:Record<string,unknown>};
  try{
   if(page.id==='palette-extract'||page.id==='color-adjust')result=await runStudioPixelTool(s,images[0]!);
   else if(page.id==='print-placement'&&s.parameters.technique==='平面定位校样'){
    const role=(name:string)=>images[output.inputs.findIndex(input=>input.role===name)]!;
    result=await placementGuide(role('garment'),role('artwork'),s.parameters,true);
   }else if(page.id==='pattern-extract'&&s.parameters.extractMode==='平面原稿描线')result=await patternLinework(images[0]!,true);
   else if(page.id==='seamless-repeat'&&s.parameters.repeatType==='镜像四方连续')result=await mirrorRepeat(images[0]!);
   else if(page.id==='pattern-recolor'&&s.parameters.paletteDirection==='精确色值替换')result=await replaceExactInks(images[0]!,exactInkPairs(String(s.parameters.inkPairs)),Number(s.parameters.edgeTolerance??0));
   else if(page.id==='pattern-upscale'&&s.parameters.enhancement!=='2x放大(增强细节)'){
    result=String(s.parameters.enhancement).startsWith('2x')?await doublePattern(images[0]!,undefined,s.parameters.enhancement==='2x放大(像素画)'):await cleanPattern(images[0]!,String(s.parameters.enhancement));
   }
   else{
    const currentScreen = page.id==='detail-page' ? detailScreenField(String(s.parameters.screens), i) : undefined;
    const fields=page.fields
     .filter(f=>f.id!=='itemBriefs' && !(page.id==='moodboard'&&f.id==='language') &&
      (page.id!=='inspiration'||!['locks','strength','geneLocks'].includes(f.id)) &&
      (!currentScreen || !f.id.startsWith('screenBrief') || f.id===currentScreen) &&
      s.parameters[f.id]!==undefined&&s.parameters[f.id]!=='')
     .map(f=>{
      const purpose=scoped&&f.id==='creativePrompt'?scopedBriefPurposes[page.id]:undefined;
      return purpose
       ? '文字补充（仅用于'+purpose+'；其他方面以本项设置及对应参考图为准）：'+s.parameters[f.id]
       : f.label+'：'+s.parameters[f.id];
     });
    fields.push(...garmentDesignDirections(s,output.label));
    if(page.id==='inspiration'){
     const locks=csv(s.parameters.locks);
     fields.push(locks.length?'从原款图锁定：'+locks.map(x=>sourceLockMeaning[x]).join('、')+'。保留强度 '+s.parameters.strength+'%，越接近100%越应精准保持这些特征。锁定项与品牌基因冲突时，以原图为准。':'未指定锁定项，可以自由调整原款结构。');
     const brandLocks=csv(s.parameters.geneLocks);
     if(brandLocks.length)fields.push('优先延续的品牌特征：'+brandLocks.join('、')+'。其余品牌规则可按新款用途调整；本次原款锁定及明确创作要求优先。');
     const description=String(s.parameters.creativePrompt??'');
     const layout=inspirationLayout(description);
     if(layout==='grid')fields.push('每张交付图排成两行两列，每格仅展示一款。四款均为完整正面、同一尺度，格间留白均匀。');
     else if(layout==='row')fields.push('在同一张画面从左至右完整展示三款不同设计，正面、等比例、互不重叠，三款共同构成本张交付。');
     if(plan.items.length>1)fields.push('第'+(i+1)+'张独立创作。沿用约束，发展不同的结构和细节组合。');
    }
    if(page.id==='single-design'){
     if(s.mode==='sketch'){
      fields.push('图1为手绘草图。按草图的品类、比例、领袖、腰节、下摆与缝线还原成衣。创作描述明确要求修改某部位时，只按描述修改该部位，其他结构沿用草图。面料、颜色、工艺和呈现方式以明确描述为准。成图去除稿纸、绘画笔迹和画布标记。');
     }else if(s.mode==='default'){
      const description=String(s.parameters.creativePrompt??'');
      const notes=[page.categoryGuidance?.[String(s.parameters.category)],page.brandGuidance?.[String(s.parameters.brand)],page.presentationGuidance];
      for(const note of notes)if(note && !description.includes(note))fields.push(note);
      if(images.length)fields.push('图1为设计者的结构草图，优先保留它的外轮廓、衣长比例、领袖、腰节、下摆与内部缝线。生成真实成衣质感，去除临摹底板、绘画笔迹和画布标记。');
     }
     if(plan.items.length>1)fields.push('同一设计条件下的第'+(i+1)+'款独立提案，保留已指定特征，用协调的细节形成差异。');
    }
    if(page.id==='series-design'){
     const composition=fields.findIndex(f=>f.startsWith('系列单品组成：'));
     if(composition>=0)fields[composition]='本张只展示所选系列中的'+output.label+'，母款只作设计参考。';
     if(scoped){
      fields.push('先保留明确勾选的母款特征，再按本款专属要求落实未锁定的属性。系列通用 Brief 与预设只补充本款未指定的属性。');
      if(s.parameters.paletteDirection==='四组配色比较'){
       fields.push('本项交付一张四色对照图。采用等尺寸的 2×2 排布，在四格内展示同一设计的四组配色；沿用同一结构、光线与取景。');
      }
     }
    }
    if(page.id==='pattern-drape'){
     const degrees:Record<string,number>={'顺时针90°':90,'旋转180°':180,'逆时针90°':270};
     const angle=degrees[String(s.parameters.printDirection)];
     if(angle){
      const index=output.inputs.findIndex(input=>input.role==='pattern');
      const oriented=await sharp(images[index]!.bytes).rotate().png().toBuffer();
      images[index]={mime:'image/png',bytes:await sharp(oriented).rotate(angle).png().toBuffer()};
      fields.push('花型参考图已经按指定方向旋转，按此参考在衣片上排布，不要再次旋转。');
     }
    }
    if(page.id==='pattern-drape'&&output.inputs.some(d=>d.role==='mask')){
     const opacity=fields.findIndex(f=>f.startsWith('印花不透明度'));
     if(opacity>=0)fields[opacity]='印花按100%墨层绘制，服装阴影与衣褶仍须可见；交付时由系统按所选不透明度与原布底混合。';
    }
    const lineDelivery=page.id==='pattern-extract'&&s.parameters.extractMode==='去色线稿' ||
     page.id==='pattern-generate'&&(scoped||plan.version===PATTERN_LINE_REFERENCE_VERSION)&&s.parameters.transfer==='线稿提取';
    if(lineDelivery)fields.push(scoped
     ?'保留主体轮廓与可见内部结构线。输出纯白底黑线图，轮廓内保持白色，清除原色填充和阴影。'
     :'仅输出纯白底的黑色轮廓线与少量内部结构线。叶面留白，不填充原色或灰色；纹样主体、叶缘和叶脉仍需可辨。');
    if(page.id==='hero-optimize'&&s.parameters.framing!==undefined){
     fields.push('主体完整居中，等比缩放，最长受限方向约占有效画面 '+Math.round(heroScale(s.parameters.framing)*100)+'%。保留领口、袖口与下摆完整，其他方向的留白以保持比例为准。');
    }
    if(page.id==='hero-optimize'&&csv(s.parameters.optimizations).includes('自然阴影')){
     fields.push(scoped&&!csv(s.parameters.optimizations).includes('纯白背景')
      ?'接地阴影随当前场景的光向、光色和地面变化。边缘自然过渡，衣物轮廓和纹理清晰。'
      :'阴影以浅灰、低反差为主，边缘柔和向白底消失。保留清晰的衣边、袖口与针织纹理，避免沿轮廓画深色描边。');
    }
    if(page.id==='scene-swap'&&s.parameters.lightingBlend==='保留原片光色'){
     fields.push('以原片为主体色彩与曝光依据。仅替换背景并补足接地阴影，主体的肤色、面料色与明暗关系不随背景重调。');
    }
    if(page.id==='garment-extract'&&s.parameters.lay!==undefined){
     fields.push(s.parameters.lay==='自然立体'
      ? '商品摄影式悬空立体呈现，完整保留自然衣褶与廓形。画面中不出现模特、衣架或人体轮廓；遮挡的结构以已见缝线自然延续，不虚构印花、扣件或口袋。'
      : '俯拍正面平铺，将衣片和袖口自然展开，保留衣长、比例与可见细节。缺失部位仅按可见结构延续，不虚构装饰与商标。');
    }
    if(currentScreen){
     const definition=page.fields.find(f=>f.id===currentScreen)!;
     const brief=String(s.parameters[currentScreen]??'').trim();
     if(brief&&brief!==definition.defaultValue){
      const old=fields.findIndex(f=>f.startsWith(definition.label+'：'));
      if(old>=0)fields.splice(old,1);
      fields.push('本屏唯一主视觉和内容按用户指定：'+brief+'。只呈现此屏要求的内容，不额外添加其他屏的穿搭、场景或版块。');
     }
     fields.push('整套沿用相同的外边距、标题字号层级与正文位置，底色随用户选择的视觉风格统一。');
     fields.push('依据商品图、产品资料和本屏指令确定是否展示上身。商品图未提供人物、资料或指令未说明上身及年龄定位时，场景屏以原商品的挂拍、平铺或展示架为主。不得凭衣服比例猜测为童装、孕妇装或其他特定人群产品。');
     if(s.parameters.copyMode==='留白，后期排字'){
      fields.push('本屏仅交付视觉底图。保留一处干净的排字空间。即使资料或逐屏指令中含文字，也不得把字、数字、价格、尺码、标语或伪文字印到画面上；款式本身可见的图案与商标仍准确保留。');
     }else if(String(s.parameters.productInfo??'').trim()){
      fields.push('成图文字可全部省略。如需文字，只可逐字摘录用户的产品资料，或使用画面中可确认的部位名（例如领口、纽扣、袖口、下摆）。逐屏方案是构图指令，不是待印制的销售文案。禁止从照片推断穿着贴合度、舒适度、触感、弹性或功能卖点，不加自行润色的副标题。');
     }else fields.push('无已核实的产品资料，只标注画面上可见的部位名，也可留白。');
    }
    if(page.id==='pattern-transfer'){
     if(output.inputs.some(input=>input.role==='styleReference'))fields.push('主体、数量、方向与排布以原图案为准；风格样张只借用笔触、媒材与色层，不引入其主体和图形。');
     const technique=patternStyleDirections[String(s.parameters.style)];
     if(technique)fields.push('目标风格的视觉特征：'+technique);
    }
    if(scoped&&page.id==='relight'&&String(s.parameters.lightColor??'').trim()){
     fields.push('灯光色值以指定的灯光颜色为准。光影风格仅提供光质与对比，主光方位、高度与光强采用数值设置。');
    }
    if(scoped&&page.id==='moodboard'&&output.inputs.some(input=>input.role==='paletteReference')){
     fields.push('主色、辅色与点缀色以主配色参考为准。主题说明仅补充构图和用色分工。');
    }
    if(scoped&&page.id==='pattern-recolor'&&String(s.parameters.colors??'').trim()){
     fields.push('目标色卡决定颜色范围，补充说明仅安排现有色卡的主辅使用与底色。');
    }
    if(scoped&&page.id==='hero-optimize'&&csv(s.parameters.optimizations).includes('纯白背景')){
     fields.push('画面背景使用纯白 #FFFFFF 实底。只有商品与明确选中的自然接地阴影可以出现在白底上。');
    }
    if(scoped&&page.id==='local-redesign'&&s.parameters.regionNotes){
     fields.push(output.inputs.some(input=>input.role==='mask')
      ?'白色蒙版是可修改范围。选区、部位与参考说明仅指导在白区内如何修改。'
      :'框选是可修改范围。部位与参考说明仅指导各框内如何修改，精确保留框外原图。');
    }
    if(page.id==='local-redesign' && s.parameters.partBriefs){
     for(const part of JSON.parse(String(s.parameters.partBriefs)) as {imageId:string;description:string}[]){
      fields.push('图'+(1+output.inputs.findIndex(i=>i.role==='partReferences'&&i.inputId===part.imageId))+' 仅参考指定部位：'+part.description);
     }
    }
    if(page.id==='local-redesign'&&s.parameters.regionNotes){
     const regions=JSON.parse(String(s.parameters.regionNotes)) as {x:number;y:number;width:number;height:number;note:string;referenceImageId?:string}[];
     for(const [index,r] of regions.entries()){
      const image=output.inputs.findIndex(i=>i.inputId===r.referenceImageId);
      fields.push(`选区 ${index+1}（左上 x/y、宽、高，范围 0–1）：${[r.x,r.y,r.width,r.height].join(', ')}。要求：${r.note}${image>=0?'；仅该部位参考图'+(image+1):''}`);
     }
    }
    const labels=output.inputs.map((d,j)=>'图'+(j+1)+'：'+(d.role==='regionReference'?'选区参考图':page.inputs.find(slot=>slot.id===d.role)!.label));
    if(scoped&&page.id==='scene-swap'&&s.parameters.scene==='自定义'&&output.inputs.some(d=>d.role==='background')){
     fields.push('自定义背景参考只提供布景构图、空间尺度和环境元素。模特、衣物与动作继续以原片为准。');
    }
    if(page.id==='lineart-extract'||page.id==='pattern-extract'){
     const guide=await lowContrastStructureGuide(images[0]!);
     if(guide){
      images.push(guide);
      labels.push('图'+images.length+'：图1的同一照片，仅增强灰阶对比度用于看清细节。款式、纹样原色与构图以图1为准。');
      if(page.id==='lineart-extract' && s.parameters.lineDetail!=='仅外轮廓')fields.push('逐个核对可见纽扣及其纵向位置。区分领座的扣与门襟的扣；不增加用于填充空位的纽扣。');
     }
    }
    if(page.id==='print-placement'){
     const garmentIndex=output.inputs.findIndex(d=>d.role==='garment'),artworkIndex=output.inputs.findIndex(d=>d.role==='artwork');
     images.push(await placementGuide(images[garmentIndex]!,images[artworkIndex]!,s.parameters));
     labels.push('图'+images.length+'：在原款上按工作台坐标绘制的定位预览。严格按预览中的中心、角度和尺寸施加工艺，保持原图构图。预览中的图案底色不作为贴布底色。');
    }
    let poseFrame:WorkflowImage|undefined;
    const poseId=output.poseId??s.parameters.poseLibraryId;
    if(page.poseLibrary&&poseId&&!output.inputs.some(d=>d.role==='poseReference')){
     const reference=await poseImage(libraryPose(poseId));
     images.push(reference);
     if(page.id==='dynamic-tryon'||fitting){
      poseFrame=reference;
      labels.push('图'+images.length+'：姿势与取景依据，'+s.parameters.poseLibraryLabel+'。还原动作、拍摄角度和人体在画框中的可见范围。');
      fields.push('服装图提供款式与材质，原素材裁切不决定成片景别。除非用户明确指定其他景别，按姿势图取景：全身姿势须从头顶到双脚完整入镜，保留鞋底与画面边缘间的余量；半身姿势按参考图的可见范围构图。适配选定画幅时调整拍摄距离和背景留白，让完整动作始终在画框内。');
     }else labels.push('图'+images.length+'：姿势参考，仅参考肢体动作，'+(output.poseId?output.label:s.parameters.poseLibraryLabel));
    }
    if(fitting){
     const photo=s.parameters.modelMode==='使用模特照片';
     fields.push(photo?'以模特照片保持人物身份、五官和发型。':'按所选人物设定生成模特。');
     if(s.parameters.bodyShape==='自动匹配')fields.push(photo?'沿用模特照片中的身材比例。':'采用自然、与年龄相符的身材比例。');
     fields.push('合身度只改变衣物松量，不改变人体体型。按主单品调整相应部位，上装看肩袖与衣身，裤装看腰臀与裤腿，裙装看腰臀与裙摆。');
    }else if(['dynamic-tryon','batch-tryon'].includes(page.id) && s.parameters.fit!=='标准合体'){
     const fit=String(s.parameters.fit);
     const styling:Record<string,string>={
      '宽松慵懒':'肩缝仅轻微下落，衣身留一层宽松余量，下摆保持原款正常长度；袖口可轻微堆叠，勿做大幅落肩。',
      '修身显瘦':'肩缝接近自然肩点，衣身沿躯干收合，袖筒贴合，保持可穿着松量，针织与门襟不勒变形。',
      Oversize:'展示刻意超大尺码的箱形外轮廓：肩缝明显落到上臂，袖筒宽大，袖口遮到手背，下摆盖过髋上缘，身侧有充足空气感。'
     };
     fields.push('合身度在衣服上体现：'+styling[fit]+' 保留原款领型、袖型、门襟与细节。');
    }
    if(page.id==='pose-variants'&&!poseId&&!output.inputs.some(d=>d.role==='poseReference')&&!String(s.parameters.creativePrompt??'').trim()){
     const poses=['身体转向三分之二侧面，一手轻放髋部，露出服装正面','站立将重心移到后腿，双臂自然垂放','自然向前迈一步，双臂随步态摆动','一手整理袖口，视线望向画外','肩部侧向镜头，回头看向镜头','站姿略向前倾，一手轻抬到衣领旁'];
     fields.push('本张摄影动作：'+poses[i%poses.length]);
    }
    if(page.id==='angle-display'){
     if(output.label!=='动态行走')fields.push(PHOTO_GARMENT_ONLY);
     const listIndex=fields.findIndex(field=>field.startsWith('拍摄清单：'));
     if(listIndex>=0)fields.splice(listIndex,1);
     const details: {imageId:string;part:string}[]=JSON.parse(String(s.parameters.detailReferences??'[]'));
     for(const [index,input] of output.inputs.entries()){
      const part=details.find(ref=>ref.imageId===input.inputId)?.part??(input.role==='detail'?s.parameters.detailType:undefined);
      if(part)labels[index]+='（'+part+'）';
     }
     // Transparent catalog cutouts otherwise land on a black backing on some
     // image transports. Resolve that backdrop before supplying camera references.
     const backdrop=s.parameters.background==='浅灰'?'#ededed':'#ffffff';
     for(const [j,image] of images.entries()){
      if((await sharp(image.bytes).metadata()).hasAlpha){
       const bytes=await sharp(image.bytes).rotate().flatten({background:backdrop}).png().toBuffer();
       images[j]={...image,bytes,mime:'image/png'};
      }
     }
     const regions=JSON.parse(String(s.parameters.viewRegions??'{}'));
     const viewKey:Record<string,string>={正面:'front',背面:'back',侧面:'side',领口:'neck',袖口:'cuff',下摆:'hem',面料:'fabric'};
     const region=regions[viewKey[output.label]??'']??regions[output.label];
     const regionRef=region?output.inputs.findIndex(d=>d.inputId===region.imageId || (!region.imageId && d.role===(region.sourceId==='front'?'garment':region.sourceId))):-1;
     if(regionRef>=0){
      const box=region.box??region;
      const source=await sharp(images[regionRef]!.bytes).rotate().png().toBuffer({resolveWithObject:true});
      const left=Math.min(source.info.width-1,Math.floor(source.info.width*box.x)),top=Math.min(source.info.height-1,Math.floor(source.info.height*box.y));
      const width=Math.max(1,Math.min(source.info.width-left,Math.round(source.info.width*(box.width??box.w))));
      const height=Math.max(1,Math.min(source.info.height-top,Math.round(source.info.height*(box.height??box.h))));
      const bytes=await sharp(source.data).extract({left,top,width,height}).resize({width:1600,height:1600,fit:'inside',withoutEnlargement:true}).png().toBuffer();
      images.push({bytes,mime:'image/png'});
      labels.push('图'+images.length+'：从图'+(regionRef+1)+'实际裁出的'+output.label+'取景依据，优先照此构图与还原可见细节');
     }
     const dual=output.label==='正背面',rear=/[背后]/.test(output.label),front=output.label.includes('正面');
     const hasFront=output.inputs.some(d=>d.role==='garment'),hasBack=output.inputs.some(d=>d.role==='back');
     if(dual){
      fields.push('必须在同一张图中并列呈现两件等比例的同款成衣，左侧为正面，右侧为背面，两个视图都显示完整，不重叠，不加文字。');
      if(!hasFront)fields.push('缺少正面实拍，正面只按已知轮廓、纹理与颜色推断，避免擅自增添扣件、口袋、商标或其他结构。');
     }
     const observed=dual?hasFront&&hasBack:regionRef>=0 ||
       (scoped?output.label==='背面':rear) && hasBack ||
       (scoped?output.label==='正面':front) && hasFront
       || details.some(ref=>ref.part.includes(output.label)) || output.inputs.some(d=>d.role==='detail') && s.parameters.detailType===output.label;
     await callbacks.onItemMetadata?.(item.key,{view:output.label,observed,
      ...(scoped&&rear&&hasBack&&!observed?{referenceEvidence:'有背面结构参考，当前机位由 AI 推断'}:{})});
     if(rear)fields.push(output.inputs.some(d=>d.role==='back')
      ?'后背结构须按背面实拍还原。':'缺少背面实拍，后背结构仅作推断，勿编造装饰或商标。');
    }
    const instruction=scoped&&page.id==='reverse-prompt'&&reversePromptFocus[String(s.parameters.promptFocus)]
      ?reversePromptFocus[String(s.parameters.promptFocus)]!
      :scoped&&lineDelivery
      ?'将指定参考图转换为可复用的黑白纹样线稿。'
      :scoped&&page.id==='scene-swap'&&s.parameters.lightingBlend==='保留原片光色'
      ?'只替换背景，保留人物与衣服及其原有曝光和光色。调整人物边缘与接地阴影，使新背景中的空间关系自然。'
      :page.id==='lineart-extract' && s.parameters.lineDetail==='仅外轮廓'
      ?'基于所选提取范围和原图可见视角绘制外轮廓图。白底、不加文字或尺寸。'
      :page.id==='angle-display'&&output.label==='正背面'
      ?'同款成衣正背面对照摄影。保持两视图的结构、颜色、面料和摄影比例一致。':page.instruction;
    if(page.id==='reverse-prompt'&&!scoped){
     const focus=String(s.parameters.promptFocus??'完整画面');
     if(focus==='服装版型与工艺')fields.push('优先描述可见的廓形、衣长、领袖、开合及结构线。省略模特身份与摄影背景，未知成分及不可见工艺不要推测。');
     if(focus==='面料与花型')fields.push('仅写可见纹理、组织外观、图案尺度与疏密、排列和配色，使描述可以迁移到另一款服装。无法验证的成分和纱支不作推断。');
     if(focus==='摄影构图与光线')fields.push('以可迁移到另一商品的摄影指令描述景别、机位、留白、光向、软硬与环境。省略原款的设计和人物身份。');
    }
    const prompt=[instruction,...labels,...fields,'本项交付：'+output.label].join('\n');
    if(page.outputKind==='analysis'){
     const text=(await services.vision({prompt,images,signal,itemKey:item.key})).trim();
     if(!text||text.length>20000)throw Object.assign(new Error('识别结果无效'),{code:'PROVIDER_INVALID_RESPONSE'});
     result={bytes:Buffer.from(JSON.stringify({text})),mime:'application/json',metadata:{analysis:{text}}};
    }else{
     const mask=page.id==='cutout',extend=page.id==='outpaint';
     const {stencilIndex,boxes,sourceGeometry}=studioEditGeometry(s,output.inputs,scoped);
     const garmentGeometry=['print-placement','pattern-drape','local-redesign'].includes(page.id);
     const sourceIndex=garmentGeometry?output.inputs.findIndex(d=>d.role==='garment'):page.id==='pattern-transfer'?output.inputs.findIndex(d=>d.role==='pattern'):0;
     const master=motherInput(s,output.inputs);
     const design=page.id==='single-design'||page.id==='inspiration';
     const choice=design?designCanvasAspect(s):sourceGeometry?'auto':settings?.aspectRatio;
     const ratio=await studioAspect(page.id,choice,master?uploads.get(master.inputId):undefined,poseFrame);
     const localCanvas=sourceGeometry||mask||extend||page.id==='relight';
     const args={prompt,images,outputAspectRatio:ratio,generationConfig:{imageConfig:{imageSize:settings?.resolution??'1K',aspectRatio:ratio}},signal,itemKey:item.key,recoveryMode:(mask||extend?'requires_inputs':'passthrough') as 'requires_inputs'|'passthrough',...(localCanvas?{deliveryCanvas:'local' as const}:{})};
     if(stencilIndex>=0||boxes.length){
      const source=images[sourceIndex]!, stencil=stencilIndex>=0?images[stencilIndex]!:await boxStencil(source,boxes);
      await validateMaskAspect(source,stencil);
      const candidate=await services.edit({...args,recoveryMode:'requires_inputs'});
      result=await protectOutsideMask(source,candidate,stencil,page.id==='pattern-drape'?Number(s.parameters.opacity)/100:1);
     }else if(lineDelivery){
      result=await patternLinework(await services.edit({...args,recoveryMode:'requires_inputs'}));
     }else if(page.id==='seamless-repeat'||page.id==='pattern-generate'&&s.parameters.transfer==='四方连续'||page.id==='pattern-extract'&&s.parameters.extractMode==='无缝平铺'){
      const mode=String(s.parameters.repeatType??'四方连续');
      const [rw,rh]=ratio.split(':').map(Number);
      const edge=parseInt(settings?.resolution??'1K')*1024;
      const flat=page.id==='seamless-repeat'&&!String(s.parameters.creativePrompt??'').trim()
       ?await repeatFlatGround(images[0]!,Math.max(1,Math.round(edge*Math.min(1,rw!/rh!))),Math.max(1,Math.round(edge*Math.min(1,rh!/rw!))))
       :undefined;
      result=flat??await closeRepeatEdges(await services.edit({...args,recoveryMode:'requires_inputs'}),mode);
     }else if(page.id==='pattern-upscale'&&s.parameters.enhancement==='2x放大(增强细节)'){
      await checkDoubleSize(images[0]!);
      const candidate=await services.edit({...args,recoveryMode:'requires_inputs'});
      result=await doublePattern(images[0]!,candidate);
     }else if(mask){
      const source=await sharp(images[0]!.bytes).rotate().toColourspace('srgb').ensureAlpha().raw().toBuffer({resolveWithObject:true});
      const maskAspect=closestStudioAspect(source.info.width,source.info.height);
      const [aw,ah]=maskAspect.split(':').map(Number) as [number,number];
      const longEdge=Math.min(2048,Math.max(source.info.width,source.info.height));
      const units=Math.max(1,Math.round(longEdge/Math.max(aw,ah)));
      const frameW=aw*units,frameH=ah*units;
      const fit=Math.min(frameW/source.info.width,frameH/source.info.height);
      const w=Math.max(1,Math.min(frameW,Math.round(source.info.width*fit)));
      const h=Math.max(1,Math.min(frameH,Math.round(source.info.height*fit)));
      const left=Math.floor((frameW-w)/2),top=Math.floor((frameH-h)/2);
      const ref=await sharp(source.data,{raw:source.info}).resize(w,h,{fit:'fill'}).flatten({background:'#ffffff'})
        .extend({left,top,right:frameW-w-left,bottom:frameH-h-top,background:'#ffffff'}).png().toBuffer();
      const matte=await services.edit({...args,images:[{bytes:ref,mime:'image/png'}],outputAspectRatio:maskAspect,
        generationConfig:{imageConfig:{...args.generationConfig.imageConfig,aspectRatio:maskAspect}},
        prompt:[...labels,...fields.filter(field=>!field.startsWith('抠图模式：')&&!field.startsWith('交付底色：')&&
         (!scoped||!field.startsWith('颜色提示：'))),
         ...(scoped&&String(s.parameters.colorHint??'').trim()
           ?['用以下颜色或对象特征识别前景并将其标成白色：'+s.parameters.colorHint] : []),
         '图像分割。输出与参考画布逐像素对齐的前景蒙版，人物或商品主体为纯白，场景背景为纯黑，边缘灰阶抗锯齿。仅返回灰度蒙版。'].join('\n')});
      // A coloured render is not a segmentation mask; silently deriving luma
      // from it would turn fabric highlights into holes.
      const preview=await sharp(matte.bytes).removeAlpha().toColourspace('srgb').resize({width:96,height:96,fit:'inside',kernel:'nearest',withoutEnlargement:true}).raw().toBuffer();
      let coloured=0;
      for(let j=0;j<preview.length;j+=3){
       const rgb=[preview[j]!,preview[j+1]!,preview[j+2]!];
       if(Math.max(...rgb)-Math.min(...rgb)>20)coloured++;
      }
      if(coloured*3>preview.length*.05)throw Object.assign(new Error('供应商未返回灰度蒙版'),{code:'PROVIDER_INVALID_RESPONSE'});
      const canvas=await sharp(matte.bytes).removeAlpha().greyscale().resize(frameW,frameH,{fit:'fill'}).png().toBuffer();
      const alpha=await sharp(canvas).extract({left,top,width:w,height:h}).resize(source.info.width,source.info.height,{fit:'fill'}).greyscale().raw().toBuffer();
      let minAlpha=255,maxAlpha=0;
      for(let i=0;i<alpha.length;i++){
        const a=i*4+3;
        const coverage=s.parameters.maskMode==='保留背景'?255-alpha[i]!:alpha[i]!;
        const delivered=Math.round(source.data[a]!*coverage/255);
        source.data[a]=delivered;
        minAlpha=Math.min(minAlpha,delivered);maxAlpha=Math.max(maxAlpha,delivered);
      }
      if(maxAlpha-minAlpha<16)throw Object.assign(new Error('蒙版未分离出有效的主体与背景'),{code:'PROVIDER_INVALID_RESPONSE'});
      let cutout=sharp(source.data,{raw:{width:source.info.width,height:source.info.height,channels:4}});
      if(settings){
       const target=parseInt(settings.resolution)*1024;
       const [rw,rh]=settings.aspectRatio==='auto'?[source.info.width,source.info.height]:settings.aspectRatio.split(':').map(Number);
       const width=Math.max(1,Math.round(target*Math.min(1,rw!/rh!))),height=Math.max(1,Math.round(target*Math.min(1,rh!/rw!)));
       cutout=sharp(await cutout.png().toBuffer()).resize(width,height,{fit:'contain',background:{r:0,g:0,b:0,alpha:0}});
      }
      const delivery=s.parameters.cutoutDelivery;
      if(delivery==='白底商品图'||delivery==='浅灰底商品图'){
       cutout=cutout.flatten({background:delivery==='白底商品图'?'#FFFFFF':'#F2F2F2'});
      }
      result={mime:'image/png',bytes:await cutout.png().toBuffer()};
     }else if(page.id==='relight'){
      const modeled=await services.edit({...args,recoveryMode:'requires_inputs'});
      result=await transferStudioLight(images[0]!,modeled,settings?parseInt(settings.resolution)*1024:0,scoped);
     }else if(page.id==='moodboard'){
      const artwork=await services.edit({...args,recoveryMode:'requires_inputs'});
      result=await titleMoodboard(artwork,String(s.parameters.theme),String(s.parameters.language));
     }else if(page.id==='hero-optimize'){
      result=await whiteProductHero(s,images[0]!)??await services.edit(args);
     }else if(extend){
      result=await extendImage(s,images[0]!,services,args);
     }else result=await services.edit({...args,...(master&&settings?.aspectRatio==='auto'?{resolvedMotherAspect:ratio}:{})});
    }
   }
  }catch(error:any){
   if(signal?.aborted)throw error;
   await callbacks.onItemFailed(item.key,{code:error?.code??'WORKFLOW_FAILED',message:'当前项目未能完成，请重试',diagnostic:error?.diagnostic});
   return;
  }
  await callbacks.onItemComplete(item.key,result);
 },signal);
}

async function extendImage(s:TaskSpec,source:WorkflowImage,services:WorkflowServices,args:Parameters<WorkflowServices['edit']>[0]):Promise<WorkflowImage>{
 const src=await sharp(source.bytes).rotate().png().toBuffer({resolveWithObject:true});
 const p=s.parameters,uniform=(parseFloat(String(p.scale))-1)/2;
 const edge=(k:string)=>p.scale==='自定义'?Number(p[k])/100:uniform;
 const sx=1+edge('left')+edge('right'),sy=1+edge('top')+edge('bottom');
 const naturalW=src.info.width*sx,naturalH=src.info.height*sy;
 const chosen=s.outputSettings?.aspectRatio;
 const ratio=chosen&&chosen!=='auto'?Number(chosen.split(':')[0])/Number(chosen.split(':')[1]):naturalW/naturalH;
 const target=parseInt(s.outputSettings?.resolution??'1K')*1024;
 const width=Math.max(1,Math.round(target*Math.min(1,ratio))),height=Math.max(1,Math.round(target*Math.min(1,1/ratio)));
 const zoom=Math.min(width/naturalW,height/naturalH);
 const w=Math.max(1,Math.round(src.info.width*zoom)),h=Math.max(1,Math.round(src.info.height*zoom));
 const left=Math.min(width-w,Math.round((width-naturalW*zoom)/2+w*edge('left'))),top=Math.min(height-h,Math.round((height-naturalH*zoom)/2+h*edge('top')));
 const inner=await sharp(src.data).resize(w,h).png().toBuffer();
 const canvas=await sharp(inner).extend({left,top,right:width-w-left,bottom:height-h-top,background:'#dddddd'}).png().toBuffer();
 // Send the edit region as an ordinary second reference, including on routes
 // that accept multiple images but do not expose a native PNG mask argument.
 const margins={left,top,right:width-w-left,bottom:height-h-top};
 const mask=await sharp({create:{width:w,height:h,channels:3,background:'#000000'}})
   .extend({...margins,background:'#ffffff'}).png().toBuffer();
 const referenceRatio=closestStudioAspect(width,height);
 const extended=await services.edit({...args,outputAspectRatio:referenceRatio,
   generationConfig:{...args.generationConfig,imageConfig:{imageSize:s.outputSettings?.resolution??'1K',aspectRatio:referenceRatio}},
   images:[{bytes:canvas,mime:'image/png'},{bytes:mask,mime:'image/png'}],
   prompt:args.prompt+'。图一是扩展后的画布。图二为同尺寸引导蒙版，白色标出需补全的区域，黑色标出原图。仅延展白色区域，交付完整彩色画面，保持原图位置、接缝、光线和透视。'});
 const rendered=await sharp(extended.bytes).resize(width,height,{fit:'fill'}).toColourspace('srgb').ensureAlpha().raw().toBuffer();
 const original=await sharp(inner).toColourspace('srgb').ensureAlpha().raw().toBuffer();
 const feather=Math.max(3,Math.round(Math.min(w,h)*.06));
 // The model can return a different studio white inside the protected rectangle.
 // Match the local colour cast just outside its edges without changing the subject.
 const right=left+w-1,bottom=top+h-1;
 for(let y=Math.max(0,top-feather);y<=Math.min(height-1,bottom+feather);y++){
  for(let x=Math.max(0,left-feather);x<=Math.min(width-1,right+feather);x++){
   const bx=Math.max(left,Math.min(right,x)),by=Math.max(top,Math.min(bottom,y));
   const distance=Math.hypot(x-bx,y-by);
   if(!distance||distance>=feather)continue;
   const reference=((by-top)*w+bx-left)*4,border=(by*width+bx)*4,pixel=(y*width+x)*4;
   if(original[reference+3]!<245)continue;
   const strength=(1-distance/feather)**2;
   for(let c=0;c<3;c++){
    const shift=Math.max(-40,Math.min(40,original[reference+c]!-rendered[border+c]!));
    rendered[pixel+c]=Math.max(0,Math.min(255,Math.round(rendered[pixel+c]!+strength*shift)));
   }
  }
 }
 return {mime:'image/png',bytes:await sharp(rendered,{raw:{width,height,channels:4}}).composite([{input:inner,left,top}]).png().toBuffer()};
}
