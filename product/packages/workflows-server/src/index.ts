import {AsyncLocalStorage} from 'node:async_hooks';
import {runImageBatch} from './image-batch.js';
import {motherInput,imageAspect,standardAspects} from './mother-canvas';
import {canComposeWhiteHero} from './studio-product-hero.js';
import {designCanvasAspect,studioEditGeometry,studioPage,studioPlan,executeStudioPage,studioWorkflowVersion} from './studio-pages';
import {STUDIO_TOOL_PAGES} from '@zhixu/contracts';
import {libraryPose,poseImage} from './pose-library';
export {libraryPose, listLibraryPoses, poseImage, poseSummary} from './pose-library';
import {garmentSketchRequest, isGarmentSketch, isSketchResultEdit, validateGarmentSketch} from './sketch-garment';
import {comparisonSamples,fabricRecipe,fabricRequest} from './fabric-swatch';
import {squareSwatch} from './swatch-output';
import {DIRECT_REDESIGN_VERSION, directRedesignRequest, redesignLabels} from './direct-redesign';
import {revisionFabricRequest} from './revision-fabric';
import {applyOutfitPalette, outfitPaletteOptions} from './outfit-palette.js';
import {validateElementsGuidance,elementsGuidance,elementsPointLocator} from './elements-guidance';
import {inlineImage} from './inline-image';
import vm from 'node:vm';
import {THREE_TOOLS_VERSION,SketchAnalysisSchema,verifyConfirmedSketchAnalysis} from '@zhixu/contracts';
import {expandedSwatchPool,chooseSwatchCandidates,standardSketchCanvas,sketchQualityReview,installSwatchPool,swatchSettings,prepareSketchInputs,cropSketchAnalysisBox,regionPixels,fullRegionCanvas,compositeFullRegion} from './three-tools';
import {createHash} from 'node:crypto';
import {validateOutputImage,providerReferenceImage,createRegionMask,validateRegionMask,REGION_MASK_CAPABILITY,type RegionMaskTransport} from '@zhixu/providers-server';
import {ApiError,TaskSpecSchema,type TaskSpec,type WorkflowPlan,type PlanItem} from '@zhixu/contracts';
import {createOriginal,originalImage,dataImage,crop,composite,requestDigest,prepareLocator,contactSheet,type OriginalImage} from './original-runtime';
import {photoReference,photoCrop} from './photo-input';
import {PHOTO_GARMENT_ONLY} from './photo-garment-only';
import {tryonInput,tryonTargetGuide,validateTryonTarget,measuredPrompt} from './tryon-input';
import {uploadInput} from './upload-input';
import {finishWhiteBackdrop} from './white-backdrop';
import configs from './extracted/public-fields.json';
import {productionAnalysisTransport,verifyOriginalProductionAnalysis} from './production-transport';
import {validateParameterMetadata} from './parameter-metadata';
import {remainingKnit,uniqueVariants,variantShortage} from './variant-dedup';
export type WorkflowImage={id?:string;bytes:Uint8Array;mime:string;providerCanvas?:string};
export type WorkflowPart={text:string}|{image:WorkflowImage};
export type PostGenerationAnalysis={itemKey:string;sha256:string};
export type WorkflowRequest={resolvedMotherAspect?:string;outputAspectRatio?:string;itemKey?:string;recoveryMode?:'passthrough'|'requires_inputs';deliveryCanvas?:'local';validateResponse?:(text:string)=>void;postGenerationAnalysis?:PostGenerationAnalysis;analysisProfile?:'knit-analysis-v1';outputTransport?:'inline-image-v1';regionMask?:RegionMaskTransport;visionTransport?:ReturnType<typeof productionAnalysisTransport>;signal?:AbortSignal;compatibilityProfile?:'look-gemini-image-0.25-v1';prompt:string;images:WorkflowImage[];parts?:WorkflowPart[];systemPrompt?:string;aspectRatio?:string;generationConfig?:Record<string,unknown>};
export type WorkflowServices={vision:(request:WorkflowRequest)=>Promise<string>;edit:(request:WorkflowRequest)=>Promise<WorkflowImage>};
export type WorkflowCallbacks={onPostGenerationAnalysis?:(target:PostGenerationAnalysis,metadata:Record<string,unknown>)=>Promise<void>|void;onKnitPerception?:(analysis:string)=>void;onItemMetadata?:(key:string,metadata:Record<string,unknown>)=>Promise<void>|void;onItemStart:(key:string)=>Promise<void>|void;onItemComplete:(key:string,result:WorkflowImage&{metadata?:Record<string,unknown>})=>Promise<void>|void;onItemFailed:(key:string,error:{code:string;message:string;diagnostic?:Record<string,unknown>})=>Promise<void>|void};
export const WORKFLOW_VERSION='original-20261027.1';
export const LEGACY_WORKFLOW_VERSION=WORKFLOW_VERSION;
export {THREE_TOOLS_VERSION};
export const operationRegistry:Record<string,string[]>={...Object.fromEntries(STUDIO_TOOL_PAGES.map(p=>[p.id,['generate','retry']])),revision:['generate','append','retry'],knit:['generate','append','retry'],sketch:['generate','analyze','replace','redraw'],recolor:['generate','retry'],elements:['generate','analyze','refresh','hd','preview_hd','preview_edit'],region:['generate','redraw','retry'],swatch:['generate','append','retry','fill'],tryon:['generate','retry'],white:['generate','retry'],photo:['generate','append','retry','replace'],look:['generate','append','retry','pose','extend','replace','redraw','hd'],outfit:['generate','append','retry'],production:['generate','analyze']};
const extras:Record<string,string[]>={revision:['historyLabels','history','revisionConstraints'],knit:['historyLabels','history'],sketch:['sketchCrop','referenceCrop','sketchAnalysisConfirmed','analysis','editInstruction'],recolor:['selectedFamilyId','selectedFamilyColorId','smartCategory','smartThemeId','replacements','manualRules','recolorFamilyId','recolorColorId','twoToneOverride'],elements:['baseImageId','parentResultId','originalBaseId','suggestionsVersion','usedSuggestions','baseVersion','elementCategory','elementDetail','elementPlacement','elementPlacementPoint','elementReferences'],region:['parentResultId'],swatch:['yarnSpecs','history','plans','materials','batchKey'],tryon:['poseLibraryId','poseLibraryLabel','swatchCrop','uncroppedSwatchId','garmentRegion','swatchMeasurement'],white:['detailReferences'],photo:['viewRegions','viewEvidence','detailReferences'],look:['parentResultId','resultInstruction','extendPose','detailReferences','poseLibraryId','poseLibraryLabel'],outfit:['history','acceptedHistory','retryPlans','retryOriginalHistory','paletteDirection'],production:[]};
const split=(x:any)=>String(x??'').split(/[,，]/).map(v=>v.trim()).filter(Boolean);
const json=(x:any,fallback:any)=>{if(x===undefined||x==='')return fallback;try{return JSON.parse(String(x))}catch{throw new ApiError('INVALID_PARAMETERS','扩展参数格式无效',400)}};
const map=(v:any,dict:Record<string,string>)=>dict[String(v)]??v;
const swatchPlanMap=(value:any):Record<string,any>=>{const plans=json(value,null);if(!plans)return {};if(Array.isArray(plans))return Object.fromEntries(plans.map((entry:any,index:number)=>[entry.itemKey||`swatch-${index+1}`,entry.plan||entry]));if(typeof plans==='object'){if(Object.keys(plans).some(key=>!/^swatch-[1-6]$/.test(key)))bad('原批次方案槽位无效');return plans;}bad('原批次方案格式无效');};
function swatchPlanningPool(o:any,yarns:any[],settings:any,history:any[],known:Record<string,any>){
 const pool=expandedSwatchPool(o,yarns,settings,history);
 if(swatchSettings(settings).explorationMode!=='粗细对照'||!Object.keys(known).length)return chooseSwatchCandidates(o,pool,settings);
 const pairKey=(plan:any)=>o.canonical({...plan,gauge:'coarse'});
 const groups=new Map<string,any[]>();for(const plan of pool){const key=pairKey(plan),group=groups.get(key)||[];group.push(plan);groups.set(key,group);}
 const pinned=[...new Set(Object.values(known).map(pairKey))];
 if(pinned.length>3||pinned.some(key=>new Set((groups.get(key)||[]).map(plan=>plan.gauge)).size!==2))bad('原批次粗细对照方案无法恢复成完整三组');
 const remaining=chooseSwatchCandidates(o,pool.filter(plan=>!pinned.includes(pairKey(plan))),settings);
 return [...pinned.flatMap(key=>groups.get(key)!),...remaining.slice(0,(3-pinned.length)*2)];
}
function bad(message:string):never{throw new ApiError('INVALID_WORKFLOW',message,400)}
function normalized(spec:TaskSpec,v2=false,strictSources=false):TaskSpec{
 const s=TaskSpecSchema.parse(spec);if(s.toolId==='elements'&&s.operation==='preview_hd'&&(Object.keys(s.parameters).length||s.inputs.length!==1||s.inputs[0].role!=='originalImage'||s.regions.length))bad('高清重绘仅接受一张原图');if(s.toolId==='elements'&&s.operation==='preview_edit'&&(Object.keys(s.parameters).length!==1||typeof s.parameters.instruction!=='string'||!s.parameters.instruction.trim()||s.parameters.instruction.length>4000||s.inputs.length!==1||s.inputs[0].role!=='originalImage'||s.regions.length))bad('文字编辑需要一张原图和有效的修改要求');for(const input of s.inputs)if(input.role==='parentResult')input.role='base';const config=configs.find(t=>t.id===s.toolId)!;s.mode=s.mode||config.modes?.[0]?.id||'default';if(s.mode==='default'&&config.modes)s.mode=config.modes[0].id;
 if(config.modes&&!config.modes.some(x=>x.id===s.mode))bad('当前模式不可用');
 if(!operationRegistry[s.toolId].includes(s.operation))bad('当前操作不可用');
 if(isGarmentSketch(s)){
  if(!v2)bad('手绘成衣工作流版本不可用');
  return validateGarmentSketch(s);
 }
 const baseOnlyEdit=v2&&isSketchResultEdit(s);
 if(baseOnlyEdit){
  const region=s.regions[0];
  if(s.regions.length!==1||region.x+region.width>1.000001||region.y+region.height>1.000001||region.referenceImageId)bad('请提供结果基图上的一个有效修改选区');
 }
 const allowed=new Set([...config.fields.map(f=>f.id),...(extras[s.toolId]||[]),...(s.toolId==='elements'&&s.operation==='preview_edit'?['instruction']:[]),...(v2&&s.toolId==='sketch'?['confirmedAnalysis']:[]),...(v2&&s.toolId==='swatch'?['explorationMode','densities','strandCounts','stripeSteps','fabricRecipe','compareGoal','compareOffset']:[])]);for(const k of Object.keys(s.parameters))if(!allowed.has(k))bad(`参数不可用：${k}`);
 s.parameters=s.toolId==='elements'&&s.operation==='preview_hd'?{}:s.toolId==='elements'&&s.operation==='preview_edit'?{instruction:String(s.parameters.instruction).trim()}:{...Object.fromEntries(config.fields.map(f=>[f.id,f.defaultValue])),...s.parameters};const p=s.parameters;
 if(s.toolId==='revision' && p.revisionConstraints!==undefined){
  if(typeof p.revisionConstraints!=='string' || p.revisionConstraints.trim().length>600)bad('工艺与保留要求最多可填写600字');
  p.revisionConstraints=p.revisionConstraints.trim();
  if(!p.revisionConstraints)delete p.revisionConstraints;
 }
 if(s.toolId==='outfit' && p.paletteDirection!==undefined && !outfitPaletteOptions.includes(String(p.paletteDirection)))bad('请选择有效的配套配色方向');
 if(s.toolId==='revision'&&p.silhouetteSource==='reference')p.silhouetteSource='上传参考图';
 const reference=s.mode==='silhouette'&&['上传参考图','reference'].includes(String(p.silhouetteSource));
 if(['revision','knit'].includes(s.toolId)){if(s.mode!=='creative')delete p.creativePrompt;if(s.mode!=='silhouette')delete p.silhouetteSource;if(!reference)s.inputs=s.inputs.filter(i=>!['styleImage','materialImage'].includes(i.role));}
 if(s.toolId==='look'){
  if(p.poseLibraryId!==undefined){
   if(s.mode!=='single'||!['generate','retry'].includes(s.operation))bad('姿势库用于单张生成');
   const ref=libraryPose(p.poseLibraryId);
   p.poseLibraryLabel=ref.name+' · '+ref.angle;
   p.poseSource='指定姿态';
  }else delete p.poseLibraryLabel;
  if(!['参考人物','reference','upload'].includes(String(p.modelMode)))s.inputs=s.inputs.filter(i=>i.role!=='modelImage');else delete p.modelType;
  if(!['参考场景','reference'].includes(String(p.sceneMode)))s.inputs=s.inputs.filter(i=>i.role!=='sceneImage');else for(const k of ['scene','time','lighting'])delete p[k];
  if(s.mode!=='lookbook')delete p.lookbookPreset;if(s.operation!=='redraw')delete p.resultInstruction;
 }
 if(s.toolId==='sketch')for(const d of ['material','pattern','color']){if(p[d+'Source']!=='自定义')delete p[d+'Detail'];if(!['参考图','自定义'].includes(String(p[d+'Source'])))delete p[d+'Strength'];} 
 if(s.toolId==='tryon'){
  if(p.presentation==='模特上身'){
   if(s.inputs.filter(i=>i.role==='modelImage').length>1)bad('请选择一位模特');
   if(p.poseLibraryId!==undefined){
    const pose=libraryPose(p.poseLibraryId);
    p.poseLibraryLabel=pose.name+' · '+pose.angle;
   }else delete p.poseLibraryLabel;
  }else{
   s.inputs=s.inputs.filter(i=>i.role!=='modelImage');
   delete p.poseLibraryId;
   delete p.poseLibraryLabel;
  }
 }
 if(s.toolId==='tryon'&&p.scope!=='指定部位')delete p.customScope;
 validateTryonTarget(s);
 if(s.toolId==='outfit'){if(s.mode==='outfit'){delete p.strength;p.targets=split(p.targets).slice(0,1).join(',');}if(p.backgroundTheme!=='自定义')delete p.backgroundNotes;}
 if(s.toolId==='recolor'){if(s.mode!=='manual'){delete p.replacements;delete p.manualRules;}if(s.mode!=='smart'){delete p.smartThemeId;delete p.smartCategory;}if(s.mode!=='family')for(const k of ['selectedFamilyId','selectedFamilyColorId','recolorFamilyId','recolorColorId','useToneOverride','deepTone','lightTone','twoToneOverride'])delete p[k];}
 if(s.toolId==='white')delete p.brightness;
 if(s.toolId==='sketch'&&!['参考图','自定义'].includes(String(p.patternSource)))delete p.patternScale;
 if(s.toolId==='look'&&['pose','extend','replace','redraw','hd'].includes(s.operation)&&!s.inputs.some(i=>i.role==='base'))bad('请提供要继续编辑的结果基图');
 for(const field of config.fields){const value=p[field.id];if(value===undefined)continue;
  if(field.type==='select'&&'options'in field&&field.options&&!(field.options as string[]).includes(String(value)))bad(`${field.label}选项无效`);
  if(field.type==='multiselect'&&'options'in field&&field.options?.length&&split(value).some(x=>!(field.options as string[]).includes(x)))bad(`${field.label}选项无效`);
  if(['number','range'].includes(field.type)&&value!==''&&(!Number.isFinite(Number(value))||('min'in field&&field.min!==undefined&&Number(value)<field.min)||('max'in field&&field.max!==undefined&&Number(value)>field.max)))bad(`${field.label}数值无效`);
  if(field.type==='toggle'&&typeof value!=='boolean')bad(`${field.label}选项无效`);
 }

 const allowedRoles=new Set([...config.inputs.map(i=>i.id),...(s.toolId==='tryon'?['modelImage']:[]),...(s.toolId==='elements'?['elementReferenceImage']:[]),...(['white','look','photo'].includes(s.toolId)?['detailReferences']:[]),'base','history','regionReference',...s.regions.filter(r=>r.referenceImageId).map(r=>`region:${r.id}`)]);
 for(const input of s.inputs)if(!allowedRoles.has(input.role))bad('图片用途不可用');
 for(const def of config.inputs){const required=def.required||(s.toolId==='look'&&def.id==='modelImage'&&['参考人物','reference','upload'].includes(String(p.modelMode)))||(s.toolId==='look'&&def.id==='sceneImage'&&['参考场景','reference'].includes(String(p.sceneMode)));
  if(['styleImage','materialImage'].includes(def.id)&&!reference)continue;if(required&&!baseOnlyEdit&&!s.inputs.some(i=>i.role===def.id))bad(`请添加${def.label}`);if(s.inputs.filter(i=>i.role===def.id).length>('multiple'in def&&def.multiple?6:1))bad('同一用途的图片过多');}
 if(['revision','knit'].includes(s.toolId)&&reference&&!s.inputs.some(i=>['styleImage','materialImage'].includes(i.role)))bad(s.toolId==='revision'?'请添加款式参考图或固定面料参考图':'请添加款式或材质参考图');
 if(s.toolId==='region'){
  if(!s.regions.length||s.regions.length>8)bad('请添加1至8个修改范围');
  for(const r of s.regions){
   if(r.x+r.width>1.000001||r.y+r.height>1.000001||r.width<.01||r.height<.01||r.note.length>600)bad('修改范围或批注无效');
   if(r.referenceImageId&&!s.inputs.some(i=>i.inputId===r.referenceImageId))bad('选区参考图不存在');
  }
  if(strictSources)for(const [index,region] of s.regions.entries())for(const other of s.regions.slice(0,index)){
   const differentInstructions=region.note.trim()!==other.note.trim()||region.referenceImageId!==other.referenceImageId;
   const overlapX=Math.min(region.x+region.width,other.x+other.width)-Math.max(region.x,other.x);
   const overlapY=Math.min(region.y+region.height,other.y+other.height)-Math.max(region.y,other.y);
   if(differentInstructions&&overlapX>0.000001&&overlapY>0.000001)bad('两个重叠选区的要求不同，请拆成两次修改或合并要求');
  }
 }
 if(s.toolId==='recolor'&&s.mode==='manual'){
  const rules=json(p.replacements??p.manualRules,[]);
  if(!Array.isArray(rules)||!rules.length||rules.length>24||rules.some(r=>!/^#[\da-f]{6}$/i.test(r?.sourceColor)||!/^#[\da-f]{6}$/i.test(r?.targetColor)))bad('请添加有效的颜色替换规则');
  if(strictSources){
   const targetBySource=new Map<string,string>();
   for(const {sourceColor,targetColor} of rules){
    const source=sourceColor.toUpperCase(),target=targetColor.toUpperCase();
    if(targetBySource.has(source)&&targetBySource.get(source)!==target)bad(`原色 ${source} 只能对应一种目标色`);
    targetBySource.set(source,target);
   }
   delete p.colorStrategy;
  }
 }
 if(s.toolId==='elements'&&!['analyze','refresh','hd','preview_hd','preview_edit'].includes(s.operation)&&!String(p.inputText||'').trim())bad('请填写设计想法');
 if(s.toolId==='tryon'){
  if(p.presentation==='模特上身'){
   if(s.inputs.filter(i=>i.role==='modelImage').length>1)bad('请选择一位模特');
   if(p.poseLibraryId!==undefined){
    const pose=libraryPose(p.poseLibraryId);
    p.poseLibraryLabel=pose.name+' · '+pose.angle;
   }else delete p.poseLibraryLabel;
  }else{
   s.inputs=s.inputs.filter(i=>i.role!=='modelImage');
   delete p.poseLibraryId;
   delete p.poseLibraryLabel;
  }
 }
 if(s.toolId==='tryon'&&p.scope==='指定部位'&&!String(p.customScope||'').trim())bad('请填写指定部位');
 if(s.toolId==='sketch'&&s.operation==='generate')for(const key of ['garmentLength','garmentChest'])if(!Number(p[key])||Number(p[key])<=0||Number(p[key])>500)bad('请填写有效的成衣衣长和胸围');
 validateElementsGuidance(s);validateParameterMetadata(s,v2);if(['white','look','photo'].includes(s.toolId)){const refs=json(p.detailReferences,[]),images=s.inputs.filter(i=>i.role==='detailReferences');if(images.length+s.inputs.filter(i=>i.role===(s.toolId==='look'?'garmentDetail':s.toolId==='photo'?'detail':'__legacy_detail__')).length>6||refs.length!==images.length||new Set(images.map(i=>i.inputId)).size!==images.length||new Set(refs.map((r:any)=>r.imageId)).size!==refs.length||refs.some((r:any)=>!images.some(i=>i.inputId===r.imageId)))bad('细节参考图与部位必须一一对应，最多6张');}if(s.toolId==='knit'&&s.mode==='silhouette'&&s.operation!=='retry'&&!reference&&remainingKnit(json(p.history,[]).map((x:any)=>x.label)).length<6)bad('毛织版型预设池剩余不足 6 个新方案，请更换模式或设计方向');if(v2&&s.toolId==='sketch'&&p.confirmedAnalysis)verifyConfirmedSketchAnalysis(s,p.confirmedAnalysis);s.inputs.sort((a,b)=>a.ordinal-b.ordinal);return s;
}
function photoViews(p:TaskSpec['parameters']){const ids=split(p.views).map(x=>map(x,{'正面':'front','正面图':'front','背面':'back','背面图':'back','侧面':'side','侧面图':'side','领口':'neck','领口细节':'neck','袖口':'cuff','下摆':'hem','面料':'fabric'}));if(!ids.length||ids.some(x=>!['front','back','side','neck','cuff','hem','fabric'].includes(x)))bad('请选择有效补图视角');return [...new Set(ids)];}
export function outputKind(tool:TaskSpec['toolId'],operation:string):PlanItem['kind'] {
 const page=studioPage(tool);if(page)return page.outputKind;
 return tool==='production' || (['elements','sketch'].includes(tool) && ['analyze','refresh'].includes(operation)) ? 'analysis' : 'image';
}
const EXTENDED_SWATCH_VERSION='swatch-comparison-v1';
const SOURCE_PRIORITY_VERSION='original-source-priority-v1';
const sourcePriorityTools=new Set(['revision','knit','sketch','recolor','elements','region','swatch','tryon','white','photo','look','outfit']);
const useDirectRedesign=(version:string,toolId:string)=>version===DIRECT_REDESIGN_VERSION
 ||version===SOURCE_PRIORITY_VERSION&&['revision','knit'].includes(toolId);
const modernOriginal=(version:string,toolId:string)=>version===THREE_TOOLS_VERSION||version===EXTENDED_SWATCH_VERSION
 ||version===SOURCE_PRIORITY_VERSION&&['sketch','region','swatch'].includes(toolId);
function defaultWorkflowVersion(spec:TaskSpec){
 if(studioPage(spec.toolId))return studioWorkflowVersion(spec.toolId);
 if(spec.toolId==='recolor'&&spec.mode!=='manual')return WORKFLOW_VERSION;
 return sourcePriorityTools.has(spec.toolId)?SOURCE_PRIORITY_VERSION:WORKFLOW_VERSION;
}
function redesignVariantCount(spec:TaskSpec){
 return spec.mode==='silhouette'&&['上传参考图','reference'].includes(String(spec.parameters.silhouetteSource))?1:6;
}

/** Describe the normal generation dialog without altering previously stored quotes. */
export function generationQuantity(plan:WorkflowPlan){
 const {spec,items,maxOutputCount}=plan,{toolId,mode,parameters,inputs,operation}=spec;
 const fixed=(count:number)=>({recommended:count,minimum:count});
 const comparison=(recommended:number,minimum=1)=>({recommended,minimum:Math.min(minimum,recommended)});
 if(spec.outputSelection?.length||['retry','fill'].includes(operation)||items.some(item=>item.kind==='analysis'))return fixed(items.length);
 if(toolId==='swatch'){
  if(parameters.compareGoal!==undefined)return comparison(comparisonSamples(spec).length,2);
  return parameters.fabricRecipe!==undefined?fixed(1):comparison(6);
 }
 if(toolId==='revision'||toolId==='knit')return comparison(redesignVariantCount(spec));
 if(toolId==='outfit')return comparison(4);
 if(toolId==='single-design'||toolId==='inspiration')return comparison(2);
 if(toolId==='photo')return fixed(photoViews(parameters).length);
 const fixedSet=['angle-display','series-design','detail-page','batch-tryon'].includes(toolId)
  ||toolId==='pose-variants'&&(!!parameters.poseLibraryIds||inputs.some(input=>input.role==='poseReference'));
 if(fixedSet)return fixed(maxOutputCount??items.length);
 if(toolId==='look'&&mode==='lookbook'&&['generate','append'].includes(operation))return fixed(maxOutputCount??items.length);
 return fixed(1);
}

export function validateAndPlan(input:TaskSpec,version:string=defaultWorkflowVersion(input)):WorkflowPlan{
 const page=studioPage(input.toolId,version);if(page)return studioPlan(page,TaskSpecSchema.parse(input),version);
 if(!input.inputs.length)bad('请添加至少一张图片');
 const strictSources=version===SOURCE_PRIORITY_VERSION;
 if(version===DIRECT_REDESIGN_VERSION&&!['revision','knit'].includes(input.toolId)||![WORKFLOW_VERSION,THREE_TOOLS_VERSION,DIRECT_REDESIGN_VERSION,EXTENDED_SWATCH_VERSION,SOURCE_PRIORITY_VERSION].includes(version)||version===THREE_TOOLS_VERSION&&!['sketch','region','swatch'].includes(input.toolId)||version===EXTENDED_SWATCH_VERSION&&(input.toolId!=='swatch'||input.parameters?.compareGoal===undefined)||strictSources&&!sourcePriorityTools.has(input.toolId))bad('工作流版本不可用');
 const v2=modernOriginal(version,input.toolId);const spec=normalized(input,v2,strictSources),p=spec.parameters,t=spec.toolId;let keys:string[]=['result'];const kind=outputKind(t,spec.operation);
 if(t==='swatch' && p.compareOffset!==undefined && p.compareGoal===undefined)bad('缺少对照目标');
 const samples=t==='swatch' && p.compareGoal!==undefined?comparisonSamples(spec):undefined;
 if(kind==='analysis')keys=['analysis'];
 else if(['revision','knit'].includes(t))keys=Array.from({length:redesignVariantCount(spec)},(_,i)=>`variant-${i+1}`);
 else if(t==='swatch'){
  const total=samples?.length??6;
  const extended=version===EXTENDED_SWATCH_VERSION||strictSources&&samples&&(spec.outputSettings?.count??0)>6;
  keys=Array.from({length:extended?total:Math.min(6,total)},(_,i)=>`swatch-${i+1}`);
 }
 else if(t==='outfit')keys=Array.from({length:4},(_,i)=>`outfit-${i+1}`);
 else if(t==='photo'){if(!spec.inputs.some(i=>['front','back','detail','detailReferences'].includes(i.role)))bad('请添加至少一张实拍参考图');keys=photoViews(p);}
 else if(t==='look'&&spec.mode==='lookbook'&&['generate','append'].includes(spec.operation)){const runtime=createOriginal('look',{},()=>{throw new Error('offline')});const presets=runtime.original.LOOKBOOK_PRESETS;const item=presets.find((x:any)=>x.id===p.lookbookPreset||x.label===p.lookbookPreset||x.name===p.lookbookPreset||x.title===p.lookbookPreset)||presets[0];keys=item.poses.map((_:any,i:number)=>`pose-${i+1}`);}
 const maxOutputCount=!samples&&keys.length===1?6:keys.length;
 const settings=spec.outputSettings;
 if(settings){
  if(settings.count>maxOutputCount)bad('超过当前工具出图上限');
  if(kind!=='image')bad('此操作不生成图片');
  if(t==='region'&&settings.aspectRatio!=='auto')bad('框选修改保留原图比例');
  if(keys.length===1 && settings.count>1){
   const base=keys[0];
   keys=Array.from({length:settings.count},(_,i)=>i===0?base:base+'~'+(i+1));
  }else{
   if(settings.count>keys.length)bad('张数超过当前方案或视角数');
   keys=keys.slice(0,settings.count);
  }
 }
 if(spec.outputSelection?.length){if(spec.outputSelection.some(k=>!keys.includes(k)))bad('选中的输出不存在');keys=keys.filter(k=>spec.outputSelection!.includes(k));}
 if(v2&&t==='swatch' && p.fabricRecipe!==undefined){fabricRecipe(spec);}
 else if(v2&&t==='swatch'){
  const o=createOriginal('swatch',{},()=>{throw new Error('offline')}).original;
  const settings={...o.DEFAULT_SETTINGS,...p,gauge:map(p.gauge,{'自动探索':'auto','粗针':'coarse','细针':'fine'}),stitches:split(p.stitches).map(x=>Object.entries(o.STITCHES).find(([,v])=>v===x)?.[0]||x),mix:map(p.mix,{'自动探索 · 单纱 / 并织 / 条纹':'auto','仅单纱':'single','仅多纱 · 并织 / 条纹':'combined'}),sampleSize:parseInt(String(p.sampleSize))};swatchSettings(settings);
  const known=['retry','fill'].includes(spec.operation)?swatchPlanMap(p.plans):{};
  const base=expandedSwatchPool(o,spec.inputs.filter(i=>i.role==='yarns').map(i=>({id:i.inputId})),settings);
  const valid=new Set(base.map(x=>o.canonical(x)));
  const knownKeys=Object.values(known).map((x:any)=>o.canonical(x));
  if(knownKeys.some(x=>!valid.has(x))||new Set(knownKeys).size!==knownKeys.length)bad('原批次方案与当前纱线设置不一致');
  if(keys.some(key=>!known[key])){
   const eligible=swatchPlanningPool(o,spec.inputs.filter(i=>i.role==='yarns').map(i=>({id:i.inputId})),settings,json(p.history,[]),known);
   if(eligible.length<6)bad(`当前范围只剩 ${eligible.length} 个新组合，请调整探索范围`);
  }
 }
 return{spec,version,...(samples||settings||t==='photo'?{maxOutputCount}:{}),items:keys.map(key=>({key,operation:spec.operation,label:samples?samples[Number(key.slice(7))-1].label:key.includes('~')?'生成图 '+key.split('~')[1]:kind==='analysis'?'款式分析':key.startsWith('variant-')?'设计方案 '+key.split('-')[1]:key.startsWith('swatch-')?'小样方案 '+key.split('-')[1]:key.startsWith('outfit-')?'搭配方案 '+key.split('-')[1]:key.startsWith('pose-')?'套图 '+key.split('-')[1]:({front:'正面',back:'背面',side:'侧面',neck:'领口',cuff:'袖口',hem:'下摆',fabric:'面料',result:'生成结果'} as Record<string,string>)[key]||key,kind})),capabilities:kind==='analysis'?['vision']:['image-edit',...(!useDirectRedesign(version,t)&&!(t==='swatch'&&p.fabricRecipe)&&['revision','knit','swatch','sketch','elements'].includes(t)&&(!isGarmentSketch(spec)||spec.parameters.analyzeStructure===true&&!spec.parameters.confirmedAnalysis)&&!isSketchResultEdit(spec)&&!(t==='elements'&&['hd','preview_hd','preview_edit'].includes(spec.operation))?['vision']:[])]};
}
// The client can preview the same canvas using its already-loaded source dimensions.
export function autoCanvasHint(spec:TaskSpec){
 if(!spec.outputSettings||spec.toolId==='outpaint')return;
 const input=motherInput(spec);
 if(spec.toolId==='relight'&&input)return {inputId:input.inputId};
 if(spec.outputSettings.aspectRatio!=='auto')return;
 if(!input || (['dynamic-tryon','virtual-fitting'].includes(spec.toolId) && spec.parameters.poseLibraryId) ||
    (spec.toolId==='hero-optimize' && canComposeWhiteHero(spec)))return;
 if(['inspiration','single-design'].includes(spec.toolId) && designCanvasAspect(spec)!=='auto')return;
 if(spec.toolId==='batch-tryon' && spec.inputs.filter(i=>i.role==='garment').length>1)return {perGarment:true};
 if(spec.toolId==='cutout')return {inputId:input.inputId};
 return {inputId:input.inputId,ratios:standardAspects};
}

export function quotedImageCanvas(spec:TaskSpec){
 const settings=spec.outputSettings;
 if(!settings || spec.toolId==='hero-optimize' && canComposeWhiteHero(spec))return;
 if(['single-design','inspiration'].includes(spec.toolId))return {...settings,aspectRatio:designCanvasAspect(spec)};
 // These workflows select an intermediate canvas from the uploaded geometry.
 // Only the requested resolution is known before the files arrive.
 if(['cutout','outpaint','relight'].includes(spec.toolId)||studioEditGeometry(spec).sourceGeometry){
  return {...settings,aspectRatio:'auto'};
 }
 return settings;
}

type WorkflowRuntimeOptions={transportWatchdogMs?:number;signal?:AbortSignal;providerCapabilities?:readonly string[];knitAnalysis?:string;lookbookMaster?:WorkflowImage;whiteRetryDelay?:(ms:number,signal?:AbortSignal)=>Promise<void>};
export async function executeWorkflow(plan:WorkflowPlan,inputs:Map<string,WorkflowImage>,services:WorkflowServices,callbacks:WorkflowCallbacks,runtimeOptions:WorkflowRuntimeOptions={}):Promise<void>{
 const keep=plan.spec.keepDetails?.trim();
 if(!keep)return runWorkflow(plan,inputs,services,callbacks,runtimeOptions);
 const attach=(request:WorkflowRequest,note:string):WorkflowRequest=>({...request,
  prompt:request.prompt+'\n'+note,...(request.parts?{parts:[...request.parts,{text:note}]}:{})});
 return runWorkflow(plan,inputs,{
  edit:request=>services.edit(attach(request,(plan.version===SOURCE_PRIORITY_VERSION
   ?'在本次已选模式和图片分工允许的范围内，尽量保留下列额外细节：'
   :'主方案保留要求（请对照输入款图逐项保持）：')+keep)),
  vision:request=>services.vision(attach(request,'设计师希望保留以下细节，请根据图片核对，以可见证据为准，保持原有输出格式：'+keep)),
 },callbacks,runtimeOptions);
}
async function runWorkflow(plan:WorkflowPlan,inputs:Map<string,WorkflowImage>,services:WorkflowServices,callbacks:WorkflowCallbacks,runtimeOptions:WorkflowRuntimeOptions={}):Promise<void>{
 const original=(tool:string,overrides:Record<string,any>,fetcher:Function)=>createOriginal(tool,overrides,fetcher,{transportWatchdogMs:runtimeOptions.transportWatchdogMs??570000,...(tool==='elements'?{trackAsync:true}:{}),...(tool==='knit'&&callbacks.onKnitPerception?{onStateChange:(name:string,value:any)=>{if(name==='aiAnalysis'&&typeof value==='string'&&value.trim()&&plan.spec.mode!=='creative'&&value!==runtimeOptions.knitAnalysis)callbacks.onKnitPerception?.(value);}}:{})});
 if(!plan.version)bad('工作流版本不可用');const strictSources=plan.version===SOURCE_PRIORITY_VERSION;const v2=modernOriginal(plan.version,plan.spec.toolId);const checked=validateAndPlan(plan.spec,plan.version);if(checked.items.length!==plan.items.length||checked.items.some((item,index)=>['key','operation','label','kind'].some(field=>item[field as keyof typeof item]!==plan.items[index]?.[field as keyof typeof item])))bad('工作流报价版本已失效');
 const page=studioPage(checked.spec.toolId,checked.version);if(page)return executeStudioPage(page,checked,inputs,services,callbacks,runtimeOptions.signal);
 const settings=plan.spec.outputSettings;
 if(settings && plan.items.some(item=>item.key.includes('~'))){
  await runImageBatch(plan.items,async item=>{
   runtimeOptions.signal?.throwIfAborted();
   const key=item.key;
   const sub=validateAndPlan({...plan.spec,outputSettings:{...settings,count:1},outputSelection:[key.split('~')[0]]},plan.version);
   await runWorkflow(sub,inputs,{
    edit:r=>services.edit({...r,itemKey:key}),
    vision:r=>services.vision({...r,itemKey:key,...(r.postGenerationAnalysis?{postGenerationAnalysis:{...r.postGenerationAnalysis,itemKey:key}}:{})}),
   },{
    ...callbacks,onItemStart:()=>callbacks.onItemStart(key),onItemComplete:(_,result)=>callbacks.onItemComplete(key,result),
    onItemFailed:(_,error)=>callbacks.onItemFailed(key,error),onItemMetadata:(_,meta)=>callbacks.onItemMetadata?.(key,meta),
    onPostGenerationAnalysis:(target,meta)=>callbacks.onPostGenerationAnalysis?.({...target,itemKey:key},meta),
   },runtimeOptions);
  },runtimeOptions.signal);
  return;
 }
 const mother=settings?.aspectRatio==='auto'?motherInput(plan.spec):undefined;
 const sourceImage=mother && inputs.get(mother.inputId);
 const requestedRatio=settings?.aspectRatio==='auto'?(sourceImage?await imageAspect(sourceImage):undefined):settings?.aspectRatio;
 const undersizedRegionItems=new Set<string>();
 if(settings){
  const originalEdit=services.edit;
  services={...services,edit:async request=>{
   const generation=request.generationConfig??{};
   const config=(generation.imageConfig??{}) as Record<string,unknown>;
   const ratio=requestedRatio??(plan.spec.toolId==='swatch'?'1:1':String(config.aspectRatio??'3:4'));
   const result=await originalEdit({...request,...(sourceImage?{resolvedMotherAspect:ratio}:{}),aspectRatio:ratio,outputAspectRatio:ratio,generationConfig:{...generation,imageConfig:{...config,imageSize:settings.resolution,aspectRatio:ratio}}});
   if(plan.spec.toolId==='region'){
    const {width,height}=await validateOutputImage(result.bytes,result.mime);
    const [expectedWidth,expectedHeight]=result.providerCanvas?.split('x').map(Number)??[];
    const expectedLongEdge=expectedWidth&&expectedHeight?Math.max(expectedWidth,expectedHeight):parseInt(settings.resolution,10)*1024;
    if(Math.max(width,height)<expectedLongEdge)undersizedRegionItems.add(request.itemKey??'result');
   }
   return result;
  }};
 }
 const s=plan.spec,p=s.parameters,t=s.toolId,done=new Set<string>(),started=new Set<string>(),errors=new Map<string,any>(),cache=new Map<string,Promise<any>>();let regionMask:RegionMaskTransport|undefined,regionMaskDiagnostic:Record<string,unknown>|undefined;let editIndex=0,app:any,runtime:any,visionError:any,elementsTarget:PostGenerationAnalysis|undefined,elementAutoAnalysis:any;
 const checkAbort=()=>{if(runtimeOptions.signal?.aborted)throw new DOMException('请求已取消','AbortError');};
 let whiteEditAttempts=0;
 const whiteRetryable=(e:any)=>!runtimeOptions.signal?.aborted&&!(e?.networkCode==='REQUEST_ABORTED'||e?.code==='CANCELLED'||e?.message==='CANCELLED'||e?.name==='AbortError')&&(
  (e?.diagnostic?.dispatch==='not_sent'&&e?.diagnostic?.stage==='image_request'&&e?.diagnostic?.operationDispatch!=='sent'&&['PROVIDER_TIMEOUT','PROVIDER_UNCERTAIN'].includes(e?.code))||(e?.code==='PROVIDER_HTTP_ERROR'&&e?.diagnostic?.httpStatus===429&&e?.diagnostic?.stage!=='output_download'&&e?.diagnostic?.operationDispatch!=='sent'));
 const waitWhiteRetry=(ms:number,signal?:AbortSignal)=>new Promise<void>(resolve=>{if(signal?.aborted)return resolve();let timer:ReturnType<typeof setTimeout>;const finish=()=>{clearTimeout(timer);signal?.removeEventListener('abort',finish);resolve();};timer=setTimeout(finish,ms);signal?.addEventListener('abort',finish,{once:true});});
 const all:Record<string,OriginalImage[]>={};for(const d of s.inputs){const im=inputs.get(d.inputId);if(!im)bad('上传图片不完整');if(v2&&createHash('sha256').update(im.bytes).digest('hex')!==d.sha256)bad('上传图片与确认依据不一致');(all[d.role]??=[]).push(await uploadInput(t,t==='elements'&&Number(p.baseVersion||0)>0?'base':d.role,await originalImage(im.bytes,im.mime,d.inputId)));}
 const get=(role:string)=>all[role]?.[0];const base=get('base');const source=get('originalImage')||get('refImage')||get('image')||get('source')||get('garmentPhoto')||get('garmentFront')||get('front')||base;
 // The original tool already recognized this reference during generation.
 // Retain only displayable garment properties, bound to the quoted reference.
 const garmentFacts=()=>{
  if(t!=='revision'&&t!=='knit')return undefined;
  const clean=(value:unknown)=>typeof value==='string'&&value.trim()&&value.length<=4000&&!/(?:https?:\/\/|data:|base64|apiKey|systemPrompt|[A-Za-z0-9+/]{160})/i.test(value)?value.trim():undefined;
  if(t==='knit'){const summary=clean(runtime?.states?.aiAnalysis??runtimeOptions.knitAnalysis);return s.mode!=='creative'&&summary?{summary}:undefined;}
  const values=runtime?.states?.garmentAnalysis;
  if(!values)return undefined;
  const facts=Object.fromEntries(['material','category','silhouette','summary'].map(key=>[key,clean(values[key])]).filter(([,v])=>v));
  return Object.keys(facts).length?facts:undefined;
 };
 const success=async(key:string,image:WorkflowImage,metadata:Record<string,unknown>={})=>{
  if(done.has(key))return;
  if(undersizedRegionItems.has(key))metadata={...metadata,regionRenderUndersized:true};
  const facts=garmentFacts();
  const deliverable=v2&&t==='swatch'&&(!settings||['auto','1:1'].includes(settings.aspectRatio))?await squareSwatch(image):image;
  await callbacks.onItemComplete(key,{...deliverable,metadata:facts?{...metadata,analysis:facts}:metadata});done.add(key);
 };
 const start=async(key:string)=>{if(!started.has(key)){await callbacks.onItemStart(key);started.add(key);}};
 const fail=async(key:string,e:any)=>{if(done.has(key))return;errors.set(key,e);await callbacks.onItemFailed(key,{code:(typeof e?.code==='string'?e.code:undefined)||(/^PROVIDER_[A-Z_]+$/.test(String(e?.message))?String(e.message):'WORKFLOW_FAILED'),message:(String(e?.code||'').startsWith('PROVIDER_')||(v2&&t==='region'&&e instanceof ApiError&&e.code==='REGION_TOO_SMALL')||e?.code==='VARIANT_DEDUP_INSUFFICIENT')?String(e.message):'本项未能完成，请检查图片和参数后重试',...(/^PROVIDER_[A-Z_]+$/.test(String(e?.code))&&e?.diagnostic?{diagnostic:e.diagnostic}:{})});done.add(key);};
 if(t==='swatch' && p.fabricRecipe!==undefined){
  const r=fabricRecipe(s), samples=p.compareGoal!==undefined?comparisonSamples(s,strictSources):undefined;
  const fixed=samples?undefined:await fabricRequest(s,inputs,undefined,strictSources);
  await runImageBatch(plan.items,async item=>{
   checkAbort();
   try{
    await start(item.key);
    const sample=samples?.[Number(item.key.slice(7))-1];
    const request=fixed??await fabricRequest(s,inputs,sample,strictSources);
    const metadata=sample?{label:sample.label,plan:{fabricRecipe:sample.recipe,density:sample.density,comparisonTotal:Number(p.compareOffset??0)+samples!.length}}:{label:r.structure+' · '+r.pattern};
    if(sample) await callbacks.onItemMetadata?.(item.key,metadata);
    const image=await services.edit({...request,itemKey:item.key,recoveryMode:'passthrough',signal:runtimeOptions.signal});
    checkAbort();
    await success(item.key,image,metadata);
   }catch(error){await fail(item.key,error);}
  },runtimeOptions.signal);
  return;
 }
 if(useDirectRedesign(plan.version,t)){
  const style=get('styleImage'),fabric=get('materialImage');
  const labels=redesignLabels(s,style,fabric);
  await runImageBatch(plan.items,async item=>{
   checkAbort();
   const label=labels[Number(item.key.slice('variant-'.length))-1];
   try{
    await start(item.key);
    await callbacks.onItemMetadata?.(item.key,{label});
    const request=directRedesignRequest(s,label,source!,style,fabric,strictSources);
    const image=await services.edit({...request,itemKey:item.key,recoveryMode:'passthrough',signal:runtimeOptions.signal});
    checkAbort();
    await callbacks.onItemComplete(item.key,{...image,metadata:{label}});
   }catch(error){await fail(item.key,error);}
  },runtimeOptions.signal);
  return;
 }
 type PhotoEvidence={linkedPhotoDetail?:string;supplementalPhotoProof?:string};
 const itemContext=new AsyncLocalStorage<{key:string;deliverInline?:boolean;variantIndex?:number}&PhotoEvidence>();
 const fetcher=async(_url:string,options:any)=>{
  if(v2||t==='white')checkAbort();const scope=itemContext.getStore(),currentKey=scope?.key,hold=!!scope&&!scope.deliverInline;
  const {linkedPhotoDetail,supplementalPhotoProof}=scope??{};
  const body=JSON.parse(options.body),digest=(currentKey??'')+'|'+requestDigest(body);if(cache.has(digest))return cache.get(digest);
  const promise=(async()=>{
   const raw=body.contents?.flatMap((x:any)=>x.parts||[])||[],parts:WorkflowPart[]=raw.filter((v:any)=>v.text!==undefined||v.inlineData).map((v:any)=>v.inlineData?{image:inlineImage(v.inlineData.data)}:{text:v.text});
   const cfg=body.generationConfig||{};
   if(strictSources&&cfg.responseModalities?.includes('IMAGE')){
    if(t==='recolor'&&s.mode==='manual')for(const part of parts)if('text'in part){
     part.text=part.text
      .replace(/^2\. STRATEGY - [\s\S]*?(?=\n3\. SCOPE:)/m,'2. MANUAL COLOR REPLACEMENT: Apply each listed rule to matching yarn, fabric, or trim in the original image within the selected scope. Leave unmatched colors and materials unchanged. Evaluate all rules against original colors before applying any replacement. Additional notes only describe how to render the listed changes; the source and target colors in the rules control the mapping.')
      .replace('SCOPE: Harmoniously style the entire coordinated outfit as instructed.','SCOPE: Search all garments in the outfit for the listed source colors and replace only those matches.');
    }
    if(t==='white')for(const part of parts)if('text'in part){
     part.text=part.text.replace(
      'WATERMARK REMOVAL (URGENT): CRITICAL: Completely remove any visible watermarks, logos, text overlays, date stamps, or translucent text from both the clothing surface and the background. The final result must be clean and unbranded.',
      'WATERMARK REMOVAL: Remove photo overlays such as printing dates, floating captions and translucent watermarks. Preserve garment details such as woven labels, printed graphics, embroidered logos and branded hardware, even when a photo overlay crosses them.',
     );
    }
   }
   if(t==='swatch'&&requestedRatio&&requestedRatio!=='1:1'&&cfg.responseModalities?.includes('IMAGE')){
    for(const part of parts)if('text'in part){
     part.text=part.text.replace('1:1正方形的真实毛织小样产品摄影',requestedRatio+'画幅的真实毛织小样产品摄影').replace('约占画面90%','方形织片在画面短边方向约占90%，在长边方向自然留白');
    }
   }
   if((t==='knit'||t==='revision')&&s.mode==='creative'&&cfg.responseModalities?.includes('IMAGE')){
    const brief=String(p.creativePrompt??'').trim();
    if(brief)parts.push({text:`用户的原创设计要求：${brief}。本张按前述选中的方案执行，用户明确要求保留的部件、数量、位置与禁止修改范围必须逐项落实。若原款是透明底抠图且用户没有指定背景，采用明亮中性的摄影棚背景，保持深色纱线与衣片边缘清晰可辨。不要在成图上绘制说明文字。`});
   }
   if(t==='revision' && p.revisionConstraints && cfg.responseModalities?.includes('IMAGE')){
    parts.push({text:'本次改款的工艺与保留要求：'+p.revisionConstraints+'。在本次已选改款方向内执行，在所有方案中保持这些细节可辨认，不将文字绘制到图片上。'});
   }
   if(t==='elements'&&s.operation==='generate'&&cfg.responseModalities?.includes('IMAGE')){
    const guidance=elementsGuidance(strictSources&&p.elementPlacementPoint?{...p,elementPlacement:''}:p);if(guidance)parts.push({text:guidance});
    if(strictSources&&(p.elementPlacementPoint||p.elementPlacement)){
     const placement=p.elementPlacementPoint?'基图上的点选位置是唯一的放置依据。':'所选目标部位是唯一的放置依据。';
     parts.push({text:placement+'设计描述和元素参考图只说明该位置所加元素的外观、材质和形状，不改变所选位置。'});
    }
    const references=all.elementReferenceImage||[],descriptions=json(p.elementReferences,[]);let imageNumber=parts.filter(part=>'image'in part).length;
    for(const reference of references){const description=descriptions.find((entry:any)=>entry.imageId===reference.id)?.description;parts.push({text:`图${++imageNumber}仅作为待添加元素的外观、形态、材质和工艺参考。${description?`该图的元素说明：${description}。`:''}第一张图片是唯一的服装基图；仅提取参考图中与用户要求相关的元素，按指定部位自然融合，不复制参考图的服装、人物、背景、布局或无关文字，不改变基图其他内容。`},{image:{bytes:Buffer.from(reference.data,'base64'),mime:reference.mimeType}});}
    if(p.elementPlacementPoint){
     const point=JSON.parse(String(p.elementPlacementPoint));
     const location=strictSources
      ?'以标记中心为元素的锚点，形状和大小沿该处衣片的缝线自然适配。若文字提到其他位置，仍在标记处放置。'
      :'仅参考标记中心附近的位置来布置元素，结合目标部位和设计要求自然调整范围；这不是严格框选或像素蒙版。';
     parts.push({text:`图${++imageNumber}是第一张服装基图的临时位置示意副本，粉红十字圆圈对应用户点选位置（横向${Math.round(point.x*100)}%，纵向${Math.round(point.y*100)}%）。${location}以无标记的图1作为最终画面依据，输出必须完全去除粉红十字、圆圈和白色描边，绝不把标记当成服装元素。`},{image:await elementsPointLocator(source!,String(p.elementPlacementPoint))});
    }
   }
   if(t==='tryon'&&cfg.responseModalities?.includes('IMAGE')&&p.swatchMeasurement){
    const crop=json(p.swatchCrop,null),view=crop&&{...crop,width:crop.width??crop.w,height:crop.height??crop.h};
    for(const part of parts)if('text'in part)part.text=measuredPrompt(part.text,json(p.swatchMeasurement,{}),view,Number(p.scale));
   }
   if(t==='tryon'&&cfg.responseModalities?.includes('IMAGE')&&p.garmentRegion){
    if(strictSources)for(const part of parts)if('text'in part){
     part.text=part.text.replace(/【应用范围】[^\n]*/, ()=>'【应用范围】以位置示意图框中的衣片为唯一目标。仅向该衣片转移面料，保持相邻衣片和辅料。'+(p.customScope?'目标衣片的辅助名称：'+p.customScope+'。':''));
    }
    const scopeText=strictSources
     ?'图3是图1的应用位置示意副本。框选确定唯一目标衣片，接缝界定实际边缘。文字部位只在换模特或构图时帮助辨认同一裁片，不扩大范围。仅转移图2的面料，保留框外衣片、辅料和原款结构。输出不得带定位框。'
     :'图3是图1的应用位置示意副本。框内目标衣片以文字部位及其裁片接缝为边界，仅向该衣片转移图2的面料；框外衣片、辅料和原款结构应保留。若换了模特或构图，先定位同一裁片。输出不得带定位框。';
    parts.push({text:scopeText},
     {image:await tryonTargetGuide(get('garment')!,JSON.parse(String(p.garmentRegion)))});
   }
   if(strictSources&&t==='tryon'&&p.notes&&cfg.responseModalities?.includes('IMAGE')){
    for(const part of parts)if('text'in part)part.text=part.text.replace('【补充要求】','【面料效果补充】只在本次目标衣片上完善此前未规定的表现，服装原款结构、范围、色彩策略、标定尺寸和展示方式遵循上面的选择。');
   }
   if(t==='look'&&cfg.responseModalities?.includes('IMAGE')){
    const book=strictSources?parts.find((part):part is {text:string}=>'text'in part&&part.text.startsWith('[LOOKBOOK BATCH ')):undefined;
    if(book){
     const master=book.text.startsWith('[LOOKBOOK BATCH 1/');
     const referenceMap=/REFERENCE MAP:\n([\s\S]+?)\nIDENTITY:/;
     const entries=book.text.match(referenceMap)?.[1].trim().split('\n')??[];
     const sentImages=parts.filter((part):part is {image:WorkflowImage}=>'image'in part);
     const retained=master?entries.map((entry,index)=>({entry,image:sentImages[index].image}))
      .filter(({entry})=>!entry.includes(': GARMENT DETAIL:'))
      :entries.slice(0,2).map((entry,index)=>({entry,image:sentImages[index].image}));
     const references=[
      ...json(p.detailReferences,[]).map((ref:{imageId:string;part:string})=>({
       label:'GARMENT DETAIL ('+ref.part+'): preserve matching visible construction, pattern and texture.',
       image:all.detailReferences?.find(image=>image.id===ref.imageId),
      })),
      {label:'GARMENT DETAIL: preserve visible fabric texture, pattern and construction.',image:get('garmentDetail')},
      {label:'GARMENT BACK: use rear structure and details only where the back is visible.',image:get('garmentBack')},
     ];
     const pose=book.text.match(/^REQUESTED POSE: (.+)$/m)?.[1]??'';
     if(!master&&/from behind|back view|rear view|back facing|背/.test(pose))references.unshift(references.pop()!);
     for(const {label,image} of references){
      if(!image||retained.length>=4)continue;
      retained.push({entry:'Image '+(retained.length+1)+': '+label,image:inlineImage(image.data)});
     }
     book.text=book.text.replace(referenceMap,()=>'REFERENCE MAP:\n'+retained.map(({entry})=>entry).join('\n')+'\nIDENTITY:');
     if(!master){
      book.text=book.text
       .replace(/^IDENTITY: .+$/m,'IDENTITY: Preserve the person established in Image 1.')
       .replace('Original garment and model references reinforce their respective identities; never replace unrelated elements from the master.','The original garment and detail references preserve the clothing only. The master establishes identity, styling, background and lighting.')
       .replace('Use the explicitly numbered ENVIRONMENT reference for the setting; ignore the pose of any person shown in it.','Use the background and lighting already established in Image 1.');
     }
     parts.splice(0,parts.length,book,...retained.map(({image})=>({image})));
    }
    const hasModel=!!get('modelImage'),scene=get('sceneImage');
    for(const part of parts){
     if(!('text'in part))continue;
     const extension=part.text.startsWith('[POSE EXTENSION');
     const sceneDirective='STRICT ENVIRONMENTAL REFERENCE: Clone lighting, color, and background from Image 2. If a person is present, replicate their EXACT pose.';
     if(scene&&part.text.includes(sceneDirective)){
      const sceneNumber=(hasModel?3:2)+(extension?1:0);
      const selectedPose=runtime.original.PRESETS.POSES.find((pose:any)=>pose.label===p.pose);
      const poseInstruction=!extension&&!p.poseLibraryId&&selectedPose?' Model Pose: '+selectedPose.prompt+'.':'';
      part.text=part.text.replace(sceneDirective,`ENVIRONMENT REFERENCE IMAGE ${sceneNumber}: Use this image only for background, lighting and color. Ignore any person's identity, clothing and pose in the environment reference.${poseInstruction}`);
     }
     if(!hasModel&&(part.text.startsWith('[NEW GENERATION FROM REFERENCE]')||part.text.startsWith('[HI-RES RE-PHOTOGRAPHY]'))){
      part.text=part.text.replace('Image 2 face','Image 1 face').replace('Image 3 details','Image 2 details').replace('Image 3 structure','Image 2 structure');
     }
    }
    const back=get('garmentBack');
    if(back&&!book){
     const number=parts.filter(part=>'image'in part).length+1;
     parts.push({text:`Image ${number}: GARMENT BACK. Use only as evidence of rear construction, pattern and fabric wherever the back is visible. Keep the requested camera angle and pose; do not copy this reference's wearer or background.`},{image:inlineImage(back.data)});
    }
   }
   if(t==='photo'&&cfg.responseModalities?.includes('IMAGE')){
    if(parts[1]&&'text'in parts[1]&&parts[1].text.startsWith('细节实拍：')&&parts.filter(part=>'image'in part).length>1){
     parts[1].text+='。图1是本次相机要拍摄的部位。逐项保留图1清楚可见的色带、收边、针法、纹理与辅料。整款远景只供辨认该部位和相邻衣片；两图的局部颜色或工艺不一致时，以图1的近拍为准。';
    }
    if(strictSources&&p.notes)parts.push({text:'补充说明只细化已选视角下的拍摄呈现，保持该视角和已有实拍中可确认的服装结构、颜色、工艺与辅料。'});
    parts.push({text:PHOTO_GARMENT_ONLY});
   }if(['white','look','photo'].includes(t)&&cfg.responseModalities?.includes('IMAGE')){
    const refs=strictSources&&t==='look'&&s.mode==='lookbook'&&parts.some(part=>'text'in part&&part.text.startsWith('[LOOKBOOK BATCH '))
     ?[]:json(p.detailReferences,[]);
    if(refs.length){
     const bootstrap=t==='photo'&&!get('front')&&!get('back')&&!get('detail')?refs[0]:undefined;
     if(supplementalPhotoProof)for(const part of parts)if('text'in part)part.text=part.text.replace(/【证据约束】[^\n]*/, '【证据约束】这个部位有用户实拍参考，优先采用标注为该部位的细节图。其他部位只维持同一服装的整体结构。');
     const named=linkedPhotoDetail&&refs.find((r:any)=>r.imageId===linkedPhotoDetail);
     if(named)parts.push({text:`此次局部视角的实拍依据：${named.part}，仅用于对应部位，其他衣片仍遵循整款参考。`});
     let imageNumber=parts.filter(part=>'image'in part).length;
     if(bootstrap&&!linkedPhotoDetail){const index=parts.findIndex(part=>'image'in part);parts.splice(index,0,{text:`图1：细节参考部位：${bootstrap.part}。仅作为该部位的局部实拍证据。`});}
     parts.push({text:t==='white'?'以下图片仅作为指定部位的细节参考。以第一张服装照片为整体款式、轮廓、颜色和构图依据；仅准确还原各参考图中对应部位的结构和细节，不把细节图当作整件服装，也不要修改其他部位。':'以下图片属于同一件服装，仅作为各自指定部位的细节依据。保持原任务的服装整体款式、轮廓、颜色、人物、姿态、场景和输出视角要求；仅还原对应部位可见的结构、纹理与工艺，不将细节图当作整件服装、人物或场景参考，不把其他部位的细节移植到目标部位。'});
     for(const ref of refs){
      if(ref.imageId===(linkedPhotoDetail??bootstrap?.imageId))continue;
      const original=all.detailReferences?.find(image=>image.id===ref.imageId);if(!original)bad('上传图片不完整');
      const prepared=t==='photo'?await photoReference(original):original;
      const image={bytes:Buffer.from(prepared.data,'base64'),mime:prepared.mimeType};
      parts.push({text:`图${++imageNumber}：细节参考部位：${ref.part}`},{image});
     }
    }
   }if(v2&&t==='sketch'&&cfg.responseModalities?.includes('IMAGE')&&s.operation==='generate'){const first=parts.find((x):x is {image:WorkflowImage}=>'image'in x);if(first){const canvas=await standardSketchCanvas(first.image,requestedRatio);first.image=canvas.image;cfg.imageConfig={...cfg.imageConfig,aspectRatio:canvas.aspectRatio};}}
   if(strictSources&&t==='outfit'&&s.mode==='outfit'&&cfg.responseModalities?.includes('IMAGE')){
    parts.push({text:'图1原款保留原有面料、配色与实际缝制或印制的标识。搭配色和补充要求只控制其他搭配单品及穿搭方式。背景设置只控制环境与画面点缀，原衣和配套衣物的设计应保持独立。'});
   }
   if(t==='tryon' && p.presentation==='模特上身' && cfg.responseModalities?.includes('IMAGE')){
    const model=get('modelImage');
    if(model || p.poseLibraryId){
     const identity=model?'人物面容、年龄及外观以模特头像为准。':'沿用图1已有的人物，无人物时使用一位成年模特。';
     const stance=p.poseLibraryId?'动作与视角按姿势参考。':'自然站姿，清楚展示目标衣片。';
     for(const part of parts)if('text' in part)part.text=part.text.replace(/【展示】[^\n]*/, '【展示】'+identity+stance+'单人穿着图1款式，完整展示服装与图2的面料效果。');
     if(model)parts.push({text:'模特头像，仅用于人物身份，忽略头像中的衣服和背景。'},{image:{bytes:Buffer.from(model.data,'base64'),mime:model.mimeType}});
    }
   }
   if((t==='look'||t==='tryon') && p.poseLibraryId && cfg.responseModalities?.includes('IMAGE')){
    const pose=libraryPose(p.poseLibraryId);
    for(const part of parts)if('text' in part)part.text=part.text.replace('If a person is present, replicate their EXACT pose.','Use the scene only for the background and lighting.');
    parts.push({text:`姿势参考图（${pose.name}，${pose.angle}）：以此图为唯一姿势和拍摄角度依据。匹配手脚位置、身体朝向与重心，服装和人物外观仍按原参考。不要渲染示意图人物或图上标记。`},{image:await poseImage(pose)});
   }
   const images=parts.filter((x):x is {image:WorkflowImage}=>'image'in x).map(x=>x.image);const prompt=parts.filter((x):x is {text:string}=>'text'in x).map(x=>x.text).join('\n');const signals=[options.signal as AbortSignal|undefined,runtimeOptions.signal].filter((s):s is AbortSignal=>!!s);const request={...(!cfg.responseModalities?.includes('IMAGE')&&elementsTarget?{postGenerationAnalysis:elementsTarget}:{}),...(t==='knit'?{analysisProfile:'knit-analysis-v1' as const}:{}),...(v2&&['sketch','region','swatch'].includes(t)&&cfg.responseModalities?.includes('IMAGE')?{outputTransport:'inline-image-v1' as const}:{}),...(regionMask?{regionMask}:{}),...(t==='production'&&!cfg.responseModalities?.includes('IMAGE')?{visionTransport:productionAnalysisTransport(runtime.original),validateResponse:(text:string)=>verifyOriginalProductionAnalysis(runtime.original,text)}:{}),...(t==='look'&&cfg.responseModalities?.includes('IMAGE')?{compatibilityProfile:'look-gemini-image-0.25-v1' as const}:{}),signal:signals.length>1?AbortSignal.any(signals):signals[0],prompt,images,parts,generationConfig:cfg,systemPrompt:body.systemInstruction?.parts?.map((x:any)=>x.text).join('\n'),aspectRatio:cfg.imageConfig?.aspectRatio};
   const isEdit=cfg.responseModalities?.includes('IMAGE');
   if(!isEdit){try{if(v2)checkAbort();let text=await services.vision(currentKey?{...request,itemKey:currentKey}:request);if(['revision','knit'].includes(t)&&s.operation!=='retry'&&!(t==='knit'&&s.mode==='color'&&(request.generationConfig?.responseSchema as any)?.type!=='ARRAY')&&!(s.mode==='silhouette'&&(t==='knit'||['上传参考图','reference'].includes(String(p.silhouetteSource))))){try{const value=JSON.parse(text);const candidates=Array.isArray(value)?value:value?.suggestions;if(Array.isArray(candidates)){const distinct=uniqueVariants(candidates,json(p.history,[]).map((x:any)=>x.label));if(distinct.length<6){visionError=variantShortage(distinct.length);text=JSON.stringify(Array.isArray(value)?[]:{...value,suggestions:[]});}else text=JSON.stringify(Array.isArray(value)?distinct.slice(0,6):{...value,suggestions:distinct.slice(0,6)});}}catch{/* Original parser handles malformed responses. */}}if(t==='elements'&&elementsTarget){try{const parsed=JSON.parse(text);if(Array.isArray(parsed.suggestions)&&parsed.suggestions.length&&parsed.suggestions.every((v:any)=>typeof v==='string'))elementAutoAnalysis={...(typeof parsed.category==='string'?{category:parsed.category}:{}),...(typeof parsed.fabric==='string'?{fabric:parsed.fabric}:{}),suggestions:parsed.suggestions};}catch{}}if(v2)checkAbort();if(t==='production')verifyOriginalProductionAnalysis(runtime.original,text);return{ok:true,status:200,json:async()=>({candidates:[{content:{parts:[{text}]}}]})};}catch(e){visionError=e;return{ok:false,status:400,json:async()=>({error:{message:'分析服务未完成'}})};}}
   const variantIndex=scope?.variantIndex??editIndex;const key=currentKey||(['photo'].includes(t)?photoViews(p)[editIndex]:['revision','knit'].includes(t)?`variant-${editIndex+1}`:t==='look'&&s.mode==='lookbook'&&['generate','append'].includes(s.operation)?`pose-${editIndex+1}`:'result');editIndex++;
   if(!plan.items.some(x=>x.key===key)){
    // The original Lookbook runtime seeds dependent poses through its first
    // response. Supply the already-delivered master without starting an item.
    const master=t==='look'&&s.mode==='lookbook'&&key==='pose-1'?runtimeOptions.lookbookMaster:undefined;
    if(master){
     const reference=await providerReferenceImage(master);
     return{ok:true,status:200,json:async()=>({candidates:[{content:{parts:[{inlineData:{data:Buffer.from(reference.bytes).toString('base64'),mimeType:reference.mime}}]}}]})};
    }
    return{ok:false,status:400,json:async()=>({error:{message:'此项未选择'}})};
   }
   const variantCount=s.mode==='silhouette'&&['上传参考图','reference'].includes(String(p.silhouetteSource))?1:6;const variantLabel=['revision','knit'].includes(t)?runtime.states.results?.variants?.slice(-variantCount)[variantIndex]?.label:undefined;
   if(typeof variantLabel==='string')await callbacks.onItemMetadata?.(key,{label:variantLabel});
   await start(key);
   const compatibility=request.compatibilityProfile?{compatibilityProfile:request.compatibilityProfile,originalTemperature:cfg.temperature,sampling:'model_default',equivalent:false}:undefined;
   const transportDiagnostic={...(compatibility?{imageSamplingCompatibility:compatibility}:{}),...(regionMaskDiagnostic?{regionMask:regionMaskDiagnostic}:{})};if(Object.keys(transportDiagnostic).length)await callbacks.onItemMetadata?.(key,{providerDiagnostic:transportDiagnostic});
   try{if(v2||t==='white')checkAbort();if(t==='white')whiteEditAttempts++;const pureWhite=t==='white'&&p.background==='纯净白底';const candidate=await services.edit({...request,itemKey:key,recoveryMode:hold||pureWhite||['sketch','region','outfit'].includes(t)?'requires_inputs':'passthrough'});if(v2)checkAbort();const image=pureWhite?await finishWhiteBackdrop(candidate):candidate;const transport=t==='look'&&s.mode==='lookbook'&&key==='pose-1'&&plan.items.length>1?await providerReferenceImage(image):image;const output={inlineData:{data:Buffer.from(transport.bytes).toString('base64'),mimeType:transport.mime}};if(t==='elements'&&s.operation!=='hd')elementsTarget={itemKey:key,sha256:createHash('sha256').update(image.bytes).digest('hex')};if(!hold)await success(key,image,{...(elementsTarget?{enrichment:{status:'pending',sha256:elementsTarget.sha256}}:{}),...(Object.keys(transportDiagnostic).length?{providerDiagnostic:transportDiagnostic}:{}),label:variantLabel||app?.results?.variants?.filter((x:any)=>x.isLoading)?.[0]?.label||app?.generatingLabel||key});return{ok:true,status:200,json:async()=>({candidates:[{content:{parts:[output]}}]})};}
   catch(e){
    if(t==='white'&&whiteRetryable(e)&&whiteEditAttempts<5){
     errors.set(key,e);cache.delete(digest);
     await (runtimeOptions.whiteRetryDelay??waitWhiteRetry)(2**(whiteEditAttempts-1)*1000,runtimeOptions.signal);
     return{ok:false,status:(e as any)?.diagnostic?.httpStatus===429?429:503,json:async()=>({error:{message:'生成错误：本项请求未完成'}})};
    }
    await fail(key,e);return{ok:false,status:400,json:async()=>({error:{message:'生成错误：本项请求未完成'}})};
   }
  })().then((response:any)=>{response.text=async()=>JSON.stringify(await response.json());return response;});cache.set(digest,promise);return promise;
 };
 runtime=original(t,{},fetcher);const o=runtime.original;
 const selected=(key:string)=>plan.items.some(i=>i.key===key);
 const one=async(key:string,fn:()=>Promise<any>,metadata:Record<string,unknown>={},evidence:PhotoEvidence={})=>itemContext.run({key,...evidence},async()=>{try{await start(key);const r=await fn();if(r&&!done.has(key)){const im=r.output||r;const outfitSummary=t==='outfit'&&typeof r.summary==='string'&&r.summary.length<=1000&&!/(?:https?:\/\/|data:|base64|apiKey|systemPrompt|"prompt"|[A-Za-z0-9+/]{160,}={0,2})/i.test(r.summary)?r.summary:undefined;await success(key,dataImage(im.url||im.preview),{...metadata,...(regionMaskDiagnostic?{providerDiagnostic:{regionMask:regionMaskDiagnostic}}:{}),...(r.analysis?{analysis:r.analysis}:{}),...(r.geometryReview?{geometryReview:r.geometryReview}:{}),...(outfitSummary?{summary:outfitSummary}:{}),...(t==='outfit'&&typeof r.imageKey==='string'?{imageKey:r.imageKey}:{}),...(t==='outfit'&&['白底成衣','模特上身'].includes(r.presentation)?{presentation:r.presentation}:{}),...(v2&&t==='sketch'&&s.operation==='generate'?{qualityReview:sketchQualityReview(p.confirmedAnalysis?verifyConfirmedSketchAnalysis(s,p.confirmedAnalysis).analysis:undefined,p.notes)}:{})});}}catch(e){await fail(key,visionError||e);}});
 try{
 if(isGarmentSketch(s)){
  const key=plan.items[0].key;
  await start(key);
  try{
   checkAbort();
   const analysis=p.confirmedAnalysis?verifyConfirmedSketchAnalysis(s,p.confirmedAnalysis).analysis
    :p.analyzeStructure?SketchAnalysisSchema.parse(await o.analyze({
      key:'',model:'vision',signal:runtimeOptions.signal,...await prepareSketchInputs(get,p),
      sketchView:map(p.sketchView,{'半幅前片 · 对称补全':'half','完整设计 · 按原稿':'full','自动判断':'auto'}),
      referenceSubject:map(p.referenceSubject,{'只取上装':'top','只取下装':'bottom','只取裙装':'dress','面料特写':'fabric','匹配手绘品类':'auto'}),
    })):undefined;
   const request=await garmentSketchRequest(get,p,analysis,strictSources);
   checkAbort();
   const image=await services.edit({...request,itemKey:key,recoveryMode:'passthrough',signal:runtimeOptions.signal});
   checkAbort();
   await success(key,image,{label:'手绘成衣',...(analysis?{analysis,qualityReview:{...sketchQualityReview(analysis,p.creativePrompt),source:p.confirmedAnalysis?'user_confirmed':'image_analysis'}}:{})});
  }catch(e){await fail(key,e);}
 }else if(t==='revision'&&s.mode==='silhouette'&&['上传参考图','reference'].includes(String(p.silhouetteSource))&&get('materialImage')){
  const key=plan.items[0].key;
  try{
   checkAbort();
   app=runtime.app();
   const analysis=await app.analyzeGarment(source!.b64,runtimeOptions.signal);
   app.setGarmentAnalysis(analysis);
   checkAbort();
   const style=get('styleImage');
   const number=s.operation==='append'?json(p.history,[]).length+1:1;
   const label=`${style?'参考款式':'原款版型'} · 固定面料 ${String(number).padStart(2,'0')}`;
   await callbacks.onItemMetadata?.(key,{label});
   await start(key);
   const request=revisionFabricRequest(source!,style,get('materialImage')!,String(p.revisionConstraints??''));
   const image=await services.edit({...request,itemKey:key,recoveryMode:'passthrough',signal:runtimeOptions.signal});
   checkAbort();
   await success(key,image,{label});
  }catch(e){await fail(key,visionError||e);}
 }else if(t==='elements'&&s.operation==='preview_edit'){
  const key='result';await start(key);try{checkAbort();const input=inputs.get(s.inputs[0].inputId)!;const image=await services.edit({itemKey:key,recoveryMode:'passthrough',outputTransport:'inline-image-v1',prompt:`请根据用户修改要求编辑输入图片：${p.instruction}\n仅修改用户要求涉及的内容，忠实保持其他所有内容不变，包括未要求修改的主体、服装、细节、颜色、构图、背景和光线。自然真实地完成修改。`,images:[input],signal:runtimeOptions.signal});checkAbort();await success(key,image,{label:'文字编辑'});}catch(e){await fail(key,e);}
 }else if(t==='elements'&&s.operation==='preview_hd'){
  const key='result';await start(key);try{checkAbort();const input=inputs.get(s.inputs[0].inputId)!;const image=await services.edit({itemKey:key,recoveryMode:'passthrough',outputTransport:'inline-image-v1',prompt:'基于输入图片进行高质量重绘，增强服装的面料纹理、织物细节、缝线和清晰度。忠实保持原图服装的款式、版型、颜色、图案、配饰，以及人物、姿态、背景、光线、画面构图和视角。不要添加、删除或改变设计元素，不要改变图片内容。自然真实地恢复细节，避免过度锐化和凭空创造细节。',images:[input],signal:runtimeOptions.signal});checkAbort();await success(key,image,{label:'高清重绘'});}catch(e){await fail(key,e);}
 }else if(plan.items[0]?.kind==='analysis'){
  const key=plan.items[0].key;await start(key);let result:any;
  if(t==='production')result=await o.analyzeGarment(source!.url);
  else if(t==='sketch')result=await o.analyze({...(v2?{signal:runtimeOptions.signal}:{}),key:'',model:'vision',...(v2?await prepareSketchInputs(get,p):{sketch:get('sketch'),reference:get('reference')}),sketchView:map(p.sketchView,{'半幅前片 · 对称补全':'half','完整设计 · 按原稿':'full','自动判断':'auto'}),referenceSubject:map(p.referenceSubject,{'只取上装':'top','只取下装':'bottom','只取裙装':'dress','面料特写':'fabric','匹配手绘品类':'auto'})});
  else{
   runtime=original(t,{originalImage:source!.url,versions:[{version:0,b64:source!.data}],messages:[{id:'analysis',text:''}]},fetcher);app=runtime.app();await app.analyzeGarmentAndGenerateSuggestions(source!.data,'analysis',Number(p.baseVersion||0)>0,json(p.usedSuggestions,[]));if(visionError)throw visionError;result={...app.versions[0]?.analysis,suggestions:app.messages.find((x:any)=>x.id==='analysis')?.suggestions};
  }
  if(visionError)throw visionError;await success(key,{bytes:new TextEncoder().encode(JSON.stringify(result)),mime:'application/json'},{analysis:result,...(t==='production'?{providerDiagnostic:{visionTransportProfile:'production-analysis-v1'}}:{})});
 }else if(t==='photo'){
  const detailRefs=json(p.detailReferences,[]),bootstrap=!get('front')&&!get('back')&&!get('detail')?detailRefs[0]:undefined;
  const detailType=bootstrap?map(bootstrap.part,{'领口':'neck','袖口':'cuff','下摆':'hem','面料':'fabric'}):map(p.detailType,{'领口':'neck','袖口':'cuff','下摆':'hem','面料':'fabric'});
  const originalRefs={front:get('front'),back:get('back'),detail:get('detail')||(bootstrap?all.detailReferences?.find(image=>image.id===bootstrap.imageId):undefined)};const refs={front:originalRefs.front&&await photoReference(originalRefs.front),back:originalRefs.back&&await photoReference(originalRefs.back),detail:originalRefs.detail&&await photoReference(originalRefs.detail)},rawRegions=json(p.viewRegions,{}),regions:Record<string,any>={};for(const [view,value]of Object.entries(rawRegions)){const r=value as any,viewId=map(view,{'正面':'front','背面':'back','侧面':'side','领口':'neck','袖口':'cuff','下摆':'hem','面料':'fabric'}),sourceId=r.sourceId||r.role,ref=originalRefs[sourceId as keyof typeof originalRefs];const box=r.box||{x:r.x,y:r.y,width:r.width??r.w,height:r.height??r.h};if(ref&&(!r.imageId||r.imageId===ref.id))regions[viewId]={...await photoCrop(ref,box,o.regionPixels),sourceId,box};}
  await runImageBatch(plan.items,async item=>{
   const bodyPart=({neck:'领口',cuff:'袖口',hem:'下摆',fabric:'面料'} as Record<string,string>)[item.key];
   const match=bodyPart&&detailRefs.find((r:any)=>String(r.part).includes(bodyPart));
   // A named close-up supplies only its documented part, even when a front
   // photograph or a different legacy detail is also present.
   const named=match&&all.detailReferences?.find(im=>im.id===match.imageId);
   const primary=bootstrap?undefined:named;
   const part=primary||named?.id===bootstrap?.imageId&&named?item.key:detailType;
   const detail=primary?await photoReference(primary):refs.detail;
   const evidence=bodyPart&&detail&&part===item.key&&(refs.front||refs.back)
    ?{detail,front:refs.front,back:refs.back}
    :primary?{...refs,detail}:refs;
   const supplementalPhotoProof=named&&!primary&&named.id!==bootstrap?.imageId?named.id:undefined;
   const linkedPhotoDetail=primary?.id;
   await one(item.key,()=>o.generateView({view:item.key,refs:evidence,detailType:part,background:map(p.background,{'纯白':'white','浅灰':'gray','沿用参考':'reference'}),notes:p.notes||'',ratio:requestedRatio??'3:4',regions}),{view:item.key,observed:Boolean(named)||o.provenance(item.key,evidence,part,regions)},{linkedPhotoDetail,supplementalPhotoProof});
  },runtimeOptions.signal);
 }else if(t==='tryon'){
  const r=json(p.swatchCrop,null);
  const window=r&&{x:r.x,y:r.y,width:r.width??r.w,height:r.height??r.h};
  let swatch:any=await tryonInput(get('swatch')!,p.uncroppedSwatchId?undefined:window??undefined);
  if(window)swatch={...swatch,sampleCoverage:{width:window.width,height:window.height}};
  const garment=await tryonInput(get('garment')!);
  const options={...o.DEFAULT_OPTIONS,...p,swatchSize:parseInt(String(p.swatchSize)),customScope:p.customScope||'',scale:Number(p.scale)};o.validateOptions(options);await one('result',()=>o.generateFabric({garment,swatch,options,key:'',model:'image'}));
 }else if(t==='region'&&v2){
  checkAbort();const padded=await fullRegionCanvas(source!,s.regions),annotations=padded.annotations;
  const refs=s.regions.map(r=>r.referenceImageId?all[`region:${r.id}`]?.[0]||Object.values(all).flat().find(i=>i.id===r.referenceImageId):null);
  if(refs.some(Boolean))runtime.context.fetch=async(url:string,opts:any)=>{
   const body=JSON.parse(opts.body),parts=body.contents[0].parts,newParts=parts.slice(0,3);
   for(let i=0;i<annotations.length;i++){
    newParts.push(...parts.slice(3+i*2,5+i*2));
    const ref=refs[i];if(ref)newParts.push({text:`批注 ${i+1} 的用户指定参考图：只用于该批注区域，不能改变其他区域。`},{inlineData:{mimeType:ref.mimeType,data:ref.data}});
   }
   body.contents[0].parts=newParts;return fetcher(url,{...opts,body:JSON.stringify(body)});
  };
  runtime.context.__regionComposite=async(_image:any,generated:any)=>{checkAbort();const result=await compositeFullRegion(source!,generated,padded,s.regions);checkAbort();return result;};
  new vm.Script('compositeRegions=__regionComposite').runInContext(runtime.context);
  await one('result',async()=>{const result=await o.generateRevision({image:padded.canvas,annotations,key:'',model:'image',signal:runtimeOptions.signal});checkAbort();return result;},{regions:s.regions.map(r=>r.id),outsidePixelsPreserved:true,geometryReview:{status:'requires_review',mapping:'isotropic-contain-to-padded-canvas'}});
 }else if(t==='region'){
  const annotations=s.regions.map(r=>({id:r.id,region:{x:r.x,y:r.y,width:r.width,height:r.height},text:r.note}));
  const normalizedMaskAnnotations=o.validateAnnotations(annotations),maskROI=normalizedMaskAnnotations[0]?.region,fullMaskRegion=normalizedMaskAnnotations.length===1&&Math.ceil(maskROI.x*source!.width)===0&&Math.ceil(maskROI.y*source!.height)===0&&Math.floor((maskROI.x+maskROI.width)*source!.width)===source!.width&&Math.floor((maskROI.y+maskROI.height)*source!.height)===source!.height;
  const maskCaps=runtimeOptions.providerCapabilities||[];regionMaskDiagnostic={profile:'region-mask-v1',applied:false,phase:'not_selected',reason:!maskCaps.includes(REGION_MASK_CAPABILITY)?'capability_disabled':annotations.length!==1?'multiple_regions':source!.mimeType!=='image/png'?'non_png_source':fullMaskRegion?'full_image_region':'selected'};
  if(regionMaskDiagnostic.reason==='selected'){const first={bytes:Buffer.from(source!.data,'base64'),mime:source!.mimeType};regionMask=await createRegionMask(first,maskROI);regionMaskDiagnostic=await validateRegionMask(regionMask,first,maskCaps);}
  if(s.regions.some(r=>r.referenceImageId)){
   runtime.context.__regionRefs=s.regions.map(r=>r.referenceImageId?all[`region:${r.id}`]?.[0]||Object.values(all).flat().find(i=>i.id===r.referenceImageId):null);
   // Per-box optional references are an explicit production extension; preserve crop numbering and append each reference beside its matching crop.
   const originalFetch=fetcher;runtime.context.fetch=async(url:string,opts:any)=>{const b=JSON.parse(opts.body),parts=b.contents[0].parts,newParts=parts.slice(0,3);for(let i=0;i<annotations.length;i++){newParts.push(...parts.slice(3+i*2,5+i*2));const ref=runtime.context.__regionRefs[i];if(ref)newParts.push({text:`批注 ${i+1} 的用户指定参考图：只用于该批注区域，不能改变其他区域。`},{inlineData:{mimeType:ref.mimeType,data:ref.data}});}b.contents[0].parts=newParts;return originalFetch(url,{...opts,body:JSON.stringify(b)});};
  }
  await one('result',()=>o.generateRevision({image:source,annotations,key:'',model:'image'}),{regions:s.regions.map(r=>r.id),outsidePixelsPreserved:true,regionBlend:{profile:'roi-inward-smoothstep-v1',maximumFeatherPixels:8,semanticQuality:'requires_review'}});
 }else if(t==='sketch'&&['replace','redraw'].includes(s.operation)){
  if(!base||s.regions.length!==1)bad('请提供结果基图和一个修改选区');const r=s.regions[0];await one('result',()=>o.editRegion({key:'',model:'image',image:base,region:r,instruction:p.editInstruction||r.note,prepare:prepareLocator,composite:async(original:OriginalImage,edited:any,region:any)=>composite(original,edited,[{region}])}));
 }else if(t==='sketch'){
  const dimensions=Object.fromEntries(['material','pattern','color'].map(d=>[d,{source:map(p[d+'Source'],{'参考图':'reference','手绘稿':'sketch','自定义':'custom','无花纹':'none'}),strength:map(p[d+'Strength']||'自然融合',{'轻度借鉴':'subtle','自然融合':'balanced','尽量还原':'faithful'}),detail:p[d+'Detail']||'',...(d==='pattern'?{scale:map(p.patternScale||'原始尺度',{'原始尺度':'original','缩小花纹':'small','放大花纹':'large'})}:{})}]));
  let sketch:OriginalImage,reference:OriginalImage;if(v2){({sketch,reference}=await prepareSketchInputs(get,p));}else{sketch=get('sketch')!;reference=get('reference')!;for(const role of ['sketch','reference']){const r=json(p[role+'Crop'],null);if(r){const input=role==='sketch'?sketch:reference;if(r.imageId&&r.imageId!==input.id)bad('裁剪依据与当前输入不一致');const box={x:r.x,y:r.y,width:r.width??r.w,height:r.height??r.h};if(box.width<1||box.height<1){const actual=await crop(input,box);if(role==='sketch')sketch=actual;else reference=actual;}}}}const measurements=Object.fromEntries(['length','chest','shoulder','waist','sleeve','hem'].map(k=>[k,p['garment'+k[0].toUpperCase()+k.slice(1)]||'']));
  await one('result',()=>o.generateFusion({...(v2?{signal:runtimeOptions.signal,...(p.confirmedAnalysis?{analysis:verifyConfirmedSketchAnalysis(s,p.confirmedAnalysis).analysis}:{})}:{}),key:'',imageModel:'image',languageModel:'vision',sketch,reference,dimensions,presentation:String(p.presentation).replace(' · 正面',''),notes:p.notes||'',sketchView:map(p.sketchView,{'半幅前片 · 对称补全':'half','完整设计 · 按原稿':'full','自动判断':'auto'}),referenceSubject:map(p.referenceSubject,{'只取上装':'top','只取下装':'bottom','只取裙装':'dress','面料特写':'fabric','匹配手绘品类':'auto'}),measurements,cropper:v2?cropSketchAnalysisBox:async(image:OriginalImage,box:any)=>{const r=o.cropGeometry(box,image.width,image.height);return crop(image,{x:r.x/image.width,y:r.y/image.height,width:r.width/image.width,height:r.height/image.height});}}));
 }else if(t==='outfit'){
  const settings={...o.INITIAL,...p,mode:s.mode,targets:split(p.targets),locks:split(p.locks),backgroundTheme:map(p.backgroundTheme,{'默认白底':'default','自定义':'custom'})};const theme=o.BACKGROUND_PRESETS.find((x:any)=>x.label===p.backgroundTheme);if(theme)settings.backgroundTheme=theme.id;settings.backgroundMode=map(p.backgroundMode,{'场景背景':'scene','白底点缀':'accent'});settings.backgroundDensity=map(p.backgroundDensity,{'轻点缀':'subtle','适中':'balanced','丰富':'rich'});const history=json(p.history,[]).map((r:any)=>{const image=(all.history||[]).find(i=>i.id===(r.imageId||r.id));return{...r,...(image?{url:image.url}:{}),presentation:r.presentation||settings.presentation}});
  const accepted=json(p.acceptedHistory,history.filter((r:any)=>r.imageId)).map((r:any)=>{const image=(all.history||[]).find(i=>i.id===(r.imageId||r.id));return{...r,...(image?{url:image.url}:{}),presentation:r.presentation||settings.presentation}});
  const pinned=s.operation==='retry'?json(p.retryPlans,{}):{};
  const originalHistory=s.operation==='retry'&&p.retryOriginalHistory!==undefined?json(p.retryOriginalHistory,[]):undefined;
  const buildOutfitPlans=(records:unknown[])=>o.buildPlan(settings,records).map((task:any)=>applyOutfitPalette(task,p.paletteDirection,s.mode,settings.locks,o.OUTFIT_AXES.palette.map(([,text]:[string,string])=>text)));
  const tasks=s.operation==='retry'?undefined:buildOutfitPlans(history);
  const originalTasks=originalHistory!==undefined?buildOutfitPlans(originalHistory):undefined;
  const selectedTasks=plan.items.map(item=>{const index=Number(item.key.split('-')[1])-1,task=s.operation==='retry'?(pinned[item.key]||originalTasks?.[index]):tasks?.[index];if(!task)bad('原搭配方案无法可靠恢复，请从原任务重试');return{key:item.key,task};});
  for(const {key,task} of selectedTasks)await callbacks.onItemMetadata?.(key,{...task});
  await runImageBatch(selectedTasks,async ({key,task})=>{
   await one(key,()=>o.generateImage({source,settings,task,history:[...accepted],prepareHistory:async({history}:any)=>contactSheet(history)}),{...task});
  },runtimeOptions.signal);
 }else if(t==='swatch'){
  const specs=json(p.yarnSpecs,{}),yarns=(all.yarns||[]).map((y,i)=>({...y,id:y.id!,label:`Y${i+1}`,spec:(typeof specs[y.id!]==='string'?specs[y.id!]:specs[y.id!]?.spec)||specs[i]?.spec||''}));const stitches=split(p.stitches).map(x=>Object.entries(o.STITCHES).find(([,v])=>v===x)?.[0]||x);const settings={...o.DEFAULT_SETTINGS,...p,gauge:map(p.gauge,{'自动探索':'auto','粗针':'coarse','细针':'fine'}),stitches,mix:map(p.mix,{'自动探索 · 单纱 / 并织 / 条纹':'auto','仅单纱':'single','仅多纱 · 并织 / 条纹':'combined'}),sampleSize:parseInt(String(p.sampleSize))};
  if(!yarns.length||yarns.length>6||!stitches.length||stitches.some(x=>!o.STITCHES[x]))bad('请提供有效纱线和针法');
  const known=['retry','fill'].includes(s.operation)?swatchPlanMap(p.plans):{};
  const basePool=v2?expandedSwatchPool(o,yarns,settings):o.poolFor(yarns,settings);
  const valid=new Set(basePool.map((x:any)=>o.canonical(x)));
  const knownCanonical=Object.values(known).map((x:any)=>o.canonical(x));
  if(knownCanonical.some(x=>!valid.has(x))||new Set(knownCanonical).size!==knownCanonical.length)bad('原批次方案与当前纱线设置不一致');
  const allKeys=Array.from({length:6},(_,i)=>`swatch-${i+1}`);
  const history=json(p.history,[]),needsPlans=plan.items.some(item=>!known[item.key]);
  let newBatch:any;
  if(needsPlans||!Array.isArray(json(p.materials,null))||!json(p.materials,null)?.length){
   if(v2)installSwatchPool(runtime,swatchPlanningPool(o,yarns,settings,history,known));
   newBatch=await o.planSix(yarns,settings,history,v2?runtimeOptions.signal:undefined);
  }
  if(visionError)throw visionError;
  const occupied=new Set(Object.values(known).map((pl:any)=>o.canonical(pl)));
  const fresh=(newBatch?.plans||[]).filter((pl:any)=>!occupied.has(o.canonical(pl)));let next=0;
  const batchPlans=Object.fromEntries(allKeys.filter(key=>known[key]||newBatch).map(key=>[key,known[key]||fresh[next++]]));
  const canonical=Object.values(batchPlans).map((x:any)=>o.canonical(x));
  if(canonical.some(x=>!valid.has(x))||new Set(canonical).size!==canonical.length||plan.items.some(item=>!batchPlans[item.key]))bad('原批次方案不完整或出现重复');
  const materials=Array.isArray(json(p.materials,null))&&json(p.materials,null)?.length?json(p.materials,null):newBatch?.materials;
  if(!Array.isArray(materials)||materials.length!==yarns.length||yarns.some(y=>materials.filter((m:any)=>m.id===y.id&&typeof m.appearance==='string').length!==1))bad('原批次材料识别不完整');
  const batchMetadata=Object.keys(batchPlans).length===6?{batchPlans}:{};
  for(const key of Object.keys(batchPlans))await callbacks.onItemMetadata?.(key,{plan:batchPlans[key],materials,...batchMetadata});
  let batchStopped=false;
  await runImageBatch(allKeys.filter(selected),async key=>{
   if(batchStopped){await fail(key,{code:'PROVIDER_BATCH_STOPPED',message:'接口未能完成请求，修复后可补齐本批。'});return;}
   const target=batchPlans[key];
   const renderMaterials=v2?materials.filter((m:any)=>target.recipe.some((r:any)=>r.id===m.id)):materials;
   await one(key,()=>o.renderOne(target,yarns,renderMaterials,v2?runtimeOptions.signal:undefined),{plan:target,materials,...batchMetadata});
   // Original runItems stops the batch on configuration/auth/rate-limit errors,
   // but an isolated network failure does not discard independent later plans.
   const error=errors.get(key),httpStatus=error?.diagnostic?.httpStatus;
   if(error?.code==='PROVIDER_HTTP_ERROR'&&[400,401,403,404,429].includes(httpStatus)){
    batchStopped=true;
   }
  },runtimeOptions.signal);
 }else{
  const overrides:any={};
  if(t==='white')Object.assign(overrides,{base64Image:source!.data,previewUrl:source!.url,selectedBg:map(p.background,{'纯净白底':'studio-white','经典冷灰':'studio-grey','高级杏色':'studio-sand'}),optimizePage:p.optimizePage,removeWatermark:p.removeWatermark,enhanceDetails:p.enhanceDetails});
  if(['revision','knit'].includes(t))Object.assign(overrides,{refImage:source,evolutionMode:s.mode,silhouetteSource:['上传参考图','reference'].includes(String(p.silhouetteSource))?'reference':'preset',styleImage:get('styleImage'),materialImage:get('materialImage'),creativePrompt:p.creativePrompt||'',results:{variants:json(p.history,[])},historyItems:json(p.history,[]),...(t==='knit'&&s.mode!=='creative'&&source&&runtimeOptions.knitAnalysis?{aiAnalysis:runtimeOptions.knitAnalysis}:{})});
  if(t==='recolor'){
   const family=o.COLOR_FAMILIES.find((x:any)=>x.id===(p.selectedFamilyId||p.recolorFamilyId))||o.COLOR_FAMILIES[0],color=family.colors.find((x:any)=>x.id===(p.selectedFamilyColorId||p.recolorColorId)||x.hex===(p.selectedFamilyColorId||p.recolorColorId)||x.name===(p.selectedFamilyColorId||p.recolorColorId))||family.colors[2];
   Object.assign(overrides,{originalImage:source!.url,activeMode:s.mode,targetScope:map(p.targetScope,{'上装 / 主体':'auto_main','整套衣物':'all','仅下装':'bottom_only'}),colorStrategy:map(p.colorStrategy,{'保留花纹':'dominant_base','协调双色':'two_tone','整体纯色':'monochrome'}),customPrompt:p.customPrompt||'',selectedFamilyId:family.id,selectedFamilyColor:color,selectedSmartTheme:o.SMART_THEMES.find((x:any)=>x.id===p.smartThemeId)||o.SMART_THEMES[0],replacements:json(p.replacements||p.manualRules,[]),twoToneOverride:p.useToneOverride?{sourceHex:color.hex,dark:p.deepTone,light:p.lightTone}:null});
  }
  if(t==='elements')Object.assign(overrides,{originalImage:source!.url,inputText:p.inputText||'',versions:[{version:Number(p.baseVersion||0),b64:source!.data,url:source!.url}],activeVersionIndex:0,anchorMode:'current',usedSuggestions:new Set(json(p.usedSuggestions,[]))});
  if(t==='look'){
   const preset=(table:any[],value:any,fallback:string)=>table.find(x=>x.id===value||x.label===value)?.id||fallback;
   const params={modelType:preset(o.PRESETS.MODELS,p.modelType,'high_fashion'),modelMode:['参考人物','reference','upload'].includes(String(p.modelMode))?'upload':'preset',pairings:split(p.accessories),customPairingsText:'',time:map(p.time||'中午',{'早上':'morning','中午':'noon','傍晚':'evening','晚上':'night'}),scene:preset(o.PRESETS.SCENES,p.scene,'white_studio'),lighting:preset(o.PRESETS.LIGHTING,p.lighting,'global'),pose:p.poseLibraryId?'姿势参考图':p.pose||'站立',expression:p.expression||'自然微笑',composition:map(p.composition,{'全身':'full','半身':'half'}),dof:map(p.dof,{'无背景虚化':'none','自然虚化':'natural','背景虚化':'bokeh'}),aspectRatio:requestedRatio??'3:4'};
   const prior=base||source;Object.assign(overrides,{params,generationMode:s.mode,uploads:{front:get('garmentFront')?.url,back:get('garmentBack')?.url,detail:get('garmentDetail')?.url},modelImage:get('modelImage')?.url,sceneRefImage:get('sceneImage')?.url,sceneMode:['参考场景','reference'].includes(String(p.sceneMode))?'reference':'preset',poseSource:['保持参考人物原姿势','reference'].includes(String(p.poseSource))?'reference':'preset',selectedLookbookPreset:o.LOOKBOOK_PRESETS.find((x:any)=>x.id===p.lookbookPreset||x.label===p.lookbookPreset||x.name===p.lookbookPreset||x.title===p.lookbookPreset)?.id||'commercial_4',selectedPoseForExtension:p.extendPose||p.pose||'站立',generatedImages:base?[{id:'base',url:prior!.url,label:'基图'}]:[],benchmarkId:base?'base':null,floatingPrompt:p.resultInstruction||p.notes||''});
  }
  runtime=original(t,overrides,fetcher);app=runtime.app();
  if(['revision','knit','look'].includes(t)){
   runtime.context.runImageBatch=(indices:number[],render:(index:number)=>Promise<void>)=>runImageBatch(indices,async index=>{
    const key=(t==='look'?'pose-':'variant-')+(index+1);
    if(selected(key))await itemContext.run({key,variantIndex:index,deliverInline:true},()=>render(index));
   },runtimeOptions.signal);
  }
  if(t==='knit'&&s.operation!=='retry'&&s.mode==='silhouette'&&!['上传参考图','reference'].includes(String(p.silhouetteSource))){const remaining=remainingKnit(json(p.history,[]).map((x:any)=>x.label)).slice(0,6);const offset=s.operation==='append'?json(p.history,[]).length%6:0;const pool=app.silhouettePool;pool.splice(0,pool.length,...remaining.slice(6-offset),...remaining.slice(0,6-offset));}
  if(t==='white')await app.handleGenerate();
  else if(['revision','knit'].includes(t)){await app.generateVariants(s.operation==='append');const variants=(runtime.states.results?.variants||[]).slice(-(['上传参考图','reference'].includes(String(p.silhouetteSource))?1:6));for(const item of plan.items){const index=Number(item.key.split('-')[1])-1;const variant=variants[index];if(variant&&typeof variant.label==='string')await callbacks.onItemMetadata?.(item.key,{label:variant.label});}}
  else if(t==='recolor'){if(s.mode==='family')await app.handleFamilyColorGenerate(app.selectedFamilyColor);else if(s.mode==='smart')await app.handleDirectPresetClick(app.selectedSmartTheme);else await app.handleManualRecolor();}
  else if(t==='elements'){if(s.operation==='hd')await app.handleDownloadHD(app.versions[0]);else{await app.handleSendMessage(String(p.inputText));await runtime.drainAsync();if(elementsTarget){const messages=runtime.states.messages||[];const suggestions=messages.findLast((m:any)=>Array.isArray(m.suggestions)&&m.suggestions.length)?.suggestions||[];const recognized=!!elementAutoAnalysis&&!visionError;const analysis=recognized?{...elementAutoAnalysis,source:'recognized'}:{suggestions,source:'fallback'};await callbacks.onPostGenerationAnalysis?.(elementsTarget,{analysis,enrichment:{status:recognized?'completed':'fallback',sha256:elementsTarget.sha256}});}}}
  else if(t==='look'){if(['pose','extend'].includes(s.operation))await app.handleGenerateSpecificPose();else if(s.operation==='redraw')await app.handleAreaRefine();else if(['replace','hd','retry'].includes(s.operation)&&base)await app.handleRegenerate();else if(s.mode==='lookbook')await app.handleGenerateLookbookBatch();else await app.runGeneration();}
 }
 await Promise.allSettled([...cache.values()]);
 }catch(e){for(const item of plan.items)if(!done.has(item.key))await fail(item.key,visionError||e);}
 for(const item of plan.items)if(!done.has(item.key))await fail(item.key,visionError||errors.get(item.key)||new Error('原始工作流未返回有效结果'));
}
