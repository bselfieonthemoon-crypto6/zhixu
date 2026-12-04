import {type SketchAnalysis, ApiError, verifyConfirmedSketchAnalysis, GARMENT_SKETCH_WORKFLOW, GarmentSketchParametersSchema, type TaskSpec} from '@zhixu/contracts';
import type {WorkflowPart, WorkflowRequest} from './index';
import type {OriginalImage} from './original-runtime';
import {validateParameterMetadata} from './parameter-metadata';
import {cropSketchAnalysisBox,prepareSketchImage} from './three-tools';

export function isGarmentSketch(spec:TaskSpec){
 return spec.toolId==='sketch' && spec.operation==='generate' && spec.parameters.sketchWorkflow===GARMENT_SKETCH_WORKFLOW;
}

export function isSketchResultEdit(spec:TaskSpec){
 return spec.toolId==='sketch' && ['replace','redraw'].includes(spec.operation)
   && spec.inputs.length===1 && spec.inputs[0].role==='base';
}

function invalid(message:string):never {throw new ApiError('INVALID_WORKFLOW',message,400);}

export function validateGarmentSketch(spec:TaskSpec){
 const roles=new Set(spec.inputs.map(input=>input.role));
 // Older requests used the fabric palette implicitly.
 if(roles.has('reference') && spec.parameters.colorSource!=='自定义')delete spec.parameters.garmentColor;
 const parsed=GarmentSketchParametersSchema.safeParse(spec.parameters);
 if(!parsed.success)invalid(parsed.error.issues[0].code==='unrecognized_keys'?'手绘成衣参数包含未支持的选项':parsed.error.issues[0].message);
 if(spec.mode!=='default'||spec.regions.length)invalid('手绘成衣使用默认模式，选区编辑请使用结果重绘');
 if(!roles.has('sketch'))invalid('请添加手绘稿');
 if(roles.size!==spec.inputs.length || [...roles].some(role=>!['sketch','reference','model'].includes(role)))invalid('手绘稿、面料参考和模特参考各限一张');
 if(!parsed.data.sketchView && !parsed.data.creativePrompt && !roles.has('model'))invalid('请填写创作描述或添加模特参考');
 const parameters:TaskSpec['parameters']={sketchWorkflow:GARMENT_SKETCH_WORKFLOW};
 for(const [key,value] of Object.entries(parsed.data))if(value)parameters[key]=value;
 for(const dimension of ['material','pattern','color']){
  const source=parameters[dimension+'Source'];
  if(source==='参考图'&&!roles.has('reference'))invalid('所选面料属性需要参考图');
  if(source==='自定义'&&!parameters[dimension+'Detail']&&!(dimension==='color'&&parameters.garmentColor))invalid('请填写自定义属性');
 }
 if(parameters.analyzeStructure&&!roles.has('reference'))invalid('自动识别需要面料参考图');
 spec.parameters=parameters;
 if(parameters.confirmedAnalysis)verifyConfirmedSketchAnalysis(spec,parameters.confirmedAnalysis);
 validateParameterMetadata(spec,true);
 for(const role of ['sketch','reference']){
  const selected=parameters[role+'Crop'];
  if(!selected)continue;
  const input=spec.inputs.find(image=>image.role===role),{imageId}=JSON.parse(String(selected));
  if(!input || imageId && imageId!==input.inputId)invalid('裁剪依据与当前输入不一致');
 }
 spec.inputs.sort((a,b)=>a.ordinal-b.ordinal);
 return spec;
}

export async function garmentSketchRequest(
 get:(role:string)=>OriginalImage|undefined,parameters:TaskSpec['parameters'],analysis?:SketchAnalysis,strictSources=false,
):Promise<WorkflowRequest>{
 const parts:WorkflowPart[]=[{text:'根据手绘稿制作一张真实的成衣摄影图。保留手绘的品类、轮廓比例、衣片结构、领口形状、袖型与门襟。按图核对每一颗可见纽扣和每个口袋的数量、顺序及位置，保留领口弧线和第一枚纽扣之间的留量。将线稿还原为有厚度、自然褶皱与缝制结构的实物，避免把稿纸、标注或色卡绘入成片。'}];
 const images:WorkflowRequest['images']=[];
 const add=async(role:string,label:string)=>{
  const input=get(role);
  if(!input)return;
  const source=await prepareSketchImage(input,parameters[role+'Crop']);
  const box=(role==='sketch'||role==='reference')?analysis?.[role].box_2d:undefined;
  const prepared=box?await cropSketchAnalysisBox(source,box):source;
  const image={bytes:Buffer.from(prepared.data,'base64'),mime:prepared.mimeType};
  images.push(image);
  parts.push({text:`图${images.length} · ${label}`},{image});
 };
 await add('sketch','手绘稿，决定成衣的设计和版型。');
 await add('reference',parameters.sketchView?'面料参考，只取下列明确指定的属性，忽略其服装版型。':'面料参考，用于纹理、织法、印花尺度、光泽和垂坠感。忽略参考图中的人物、服装版型和布样边缘。');
 if(!strictSources||!parameters.presentation||parameters.presentation==='模特上身 · 正面'){
  await add('model','模特参考，按人物外观、身形和姿态展示手绘稿设计的成衣，忽略模特原有穿搭的款式和面料。');
 }
 const description=String(parameters.creativePrompt??'');
 // This line was inserted by the old fabric preset and always requested its colors.
 const oldFabricPreset='按面料参考还原颜色、纹理、光泽与垂感，沿线稿的衣片裁切并缝合，保留原版型。';
 const notes=strictSources?description.split('\n').filter(line=>line.trim()!==oldFabricPreset).join('\n').trim():description;
 if(notes)parts.push({text:(strictSources?'成衣补充描述，仅用于下方来源与手绘稿未规定的细节：':'用户创作描述：')+notes});
 if(parameters.sketchView){
  const instructions=['手绘结构：'+parameters.sketchView,'成衣呈现：'+(parameters.presentation||'白底成衣 · 正面')];
  if(get('reference')){
   instructions.push('参考图取样主体：'+(parameters.referenceSubject||'面料特写'));
   for(const [key,label] of [['material','材质'],['pattern','花纹'],['color','配色']]){
    const source=parameters[key+'Source']||'参考图';
    instructions.push(label+'来源：'+source+(source==='自定义'?'（'+(parameters[key+'Detail']||parameters.garmentColor)+'）':''));
    if(['参考图','自定义'].includes(String(source))&&parameters[key+'Strength'])instructions.push(label+'还原程度：'+parameters[key+'Strength']);
   }
   if(parameters.patternScale && ['参考图','自定义'].includes(String(parameters.patternSource)))instructions.push('花纹尺度：'+parameters.patternScale);
  }else if(strictSources){
   for(const [key,label] of [['material','材质'],['pattern','花纹'],['color','配色']]){
    const source=parameters[key+'Source'];
    if(source==='自定义')instructions.push(label+'来源：自定义（'+(parameters[key+'Detail']||parameters.garmentColor)+'）');
    else if(source)instructions.push(label+'来源：'+source);
    else if(key==='color'&&parameters.garmentColor)instructions.push('指定成衣主色：'+parameters.garmentColor);
   }
   if(parameters.patternSource==='自定义'&&parameters.patternScale)instructions.push('花纹尺度：'+parameters.patternScale);
   instructions.push('未指定配色时，从补充描述取色，仍未指定则沿用手绘稿可见配色');
  }else instructions.push(parameters.garmentColor?'指定成衣主色：'+parameters.garmentColor:'沿用手绘稿配色或按用户描述配色');
  for(const [key,label] of [['garmentLength','衣长'],['garmentChest','胸围'],['garmentShoulder','肩宽'],['garmentWaist','腰围'],['garmentSleeve','袖长'],['garmentHem','下摆围']]){
   if(parameters[key])instructions.push(label+' '+parameters[key]+' cm');
  }
  if(analysis){
   const {sketch,reference}=analysis;
   const observed=strictSources?{
    sketch:{category:sketch.category,view:sketch.view,neckline:sketch.neckline,sleeves:sketch.sleeves,frontOpening:sketch.frontOpening,hem:sketch.hem,length:sketch.length},
    reference:{
     ...((parameters.materialSource??'参考图')==='参考图'?{material:reference.material}:{}),
     ...((parameters.patternSource??'参考图')==='参考图'?{pattern:reference.pattern,patternDirection:reference.patternDirection,patternSpacing:reference.patternSpacing}:{}),
     ...((parameters.colorSource??'参考图')==='参考图'?{primaryColor:reference.primaryColor,secondaryColor:reference.secondaryColor}:{}),
    },
   }:analysis;
   instructions.push('结构与面料识别依据：'+JSON.stringify(observed));
  }
  const priority=strictSources
   ? '按上述属性来源独立取样。手绘稿锁定款式结构，已选来源分别锁定材质、花纹和配色，识别摘要只协助理解当前选择。'
   : '按上述属性来源独立取样；指定色优先于面料和创作预设中的配色。';
  parts.push({text:instructions.join('；')+'。'+priority});
 }else parts.push({text:get('reference')
  ?'成衣配色以面料参考为准，保持底色、印花和纱线配色关系以及材料的自然明暗。'
  :parameters.garmentColor
  ?'指定成衣主色：'+parameters.garmentColor+'。按此色值匹配主面料，保留材料质感、明暗层次和图案细节。'
  :'若描述未指定颜色，沿用手绘稿的可见配色。'});
 return {images,parts,prompt:parts.flatMap(part=>'text' in part?[part.text]:[]).join('\n'),generationConfig:{responseModalities:['TEXT','IMAGE']},outputTransport:'inline-image-v1'};
}
