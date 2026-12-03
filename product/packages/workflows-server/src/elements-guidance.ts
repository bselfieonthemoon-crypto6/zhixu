import sharp from 'sharp';
import {z} from 'zod';
import {ApiError,type TaskSpec} from '@zhixu/contracts';
import type {OriginalImage} from './original-runtime';

const pointSchema=z.object({imageId:z.string().min(1).max(100),x:z.number().finite().min(0).max(1),y:z.number().finite().min(0).max(1)}).strict();
const elementReferencesSchema=z.array(z.object({imageId:z.string().min(1).max(100),description:z.string().max(300).refine(value=>!/(?:data\s*:|https?:\/\/|[A-Za-z0-9+/]{160,}={0,2})/i.test(value)).transform(value=>value.trim())}).strict()).max(6);
export function validateElementsGuidance(spec:TaskSpec):void {
 if(spec.toolId!=='elements')return;
 for(const [key,max]of [['elementCategory',80],['elementDetail',200],['elementPlacement',300]] as const){
  const value=spec.parameters[key];if(value===undefined)continue;
  if(typeof value!=='string'||value.length>max||/(?:data\s*:|https?:\/\/|[A-Za-z0-9+/]{160,}={0,2})/i.test(value))throw new ApiError('INVALID_PARAMETERS','元素类别或位置描述无效',400);
  spec.parameters[key]=value.trim();
 }
 const references=spec.inputs.filter(i=>i.role==='elementReferenceImage');
 if(references.length>6)throw new ApiError('INVALID_PARAMETERS','元素参考图最多六张',400);
 if(new Set(references.map(i=>i.inputId)).size!==references.length||references.some(i=>spec.inputs.some(other=>other!==i&&other.inputId===i.inputId)))throw new ApiError('INVALID_PARAMETERS','元素参考图编号必须唯一',400);
 const metadata=spec.parameters.elementReferences;
 // Missing metadata remains valid for old single-reference tasks and their retries.
 if(metadata===undefined){if(references.length>1)throw new ApiError('INVALID_PARAMETERS','请逐张说明元素参考图',400);}
 else{
  let parsed:unknown;try{parsed=JSON.parse(String(metadata));}catch{throw new ApiError('INVALID_PARAMETERS','元素参考图说明无效',400);}
  const result=elementReferencesSchema.safeParse(parsed);
  if(!result.success||result.data.length!==references.length||new Set(result.data.map(r=>r.imageId)).size!==result.data.length||result.data.some(r=>!references.some(i=>i.inputId===r.imageId)))throw new ApiError('INVALID_PARAMETERS','元素参考图与说明必须一一对应，最多六张',400);
  // Empty descriptions represent legacy images restored from history. New uploads
  // require a description in the client, while these retain the original prompt.
  spec.parameters.elementReferences=JSON.stringify(references.slice().sort((a,b)=>a.ordinal-b.ordinal).map(image=>result.data.find(r=>r.imageId===image.inputId)!));
 }
 const value=spec.parameters.elementPlacementPoint;if(value===undefined||value==='')return;
 let point:unknown;try{point=JSON.parse(String(value));}catch{throw new ApiError('INVALID_PARAMETERS','元素位置标记无效',400);}
 const parsed=pointSchema.safeParse(point);if(!parsed.success||!spec.inputs.some(i=>i.role==='originalImage'&&i.inputId===parsed.data.imageId))throw new ApiError('INVALID_PARAMETERS','元素位置标记必须对应当前基图',400);
 spec.parameters.elementPlacementPoint=JSON.stringify(parsed.data);
}
export function elementsGuidance(parameters:TaskSpec['parameters']):string {
 const lines=[['元素类别',parameters.elementCategory],['具体元素',parameters.elementDetail],['目标部位',parameters.elementPlacement]].filter(([,value])=>value).map(([label,value])=>`${label}：${value}`);
 return lines.length?`补充元素设计要求：\n${lines.join('\n')}\n结合用户设计想法添加元素，严格保持当前基图未要求修改的版型、颜色和已有细节。`:'';
}
/** A disposable visual pointer, never a replacement for the clean garment base. */
export async function elementsPointLocator(source:OriginalImage,value:string):Promise<{bytes:Uint8Array;mime:string}> {
 const point=pointSchema.parse(JSON.parse(value));const {width,height}=source,r=Math.max(5,Math.min(width,height)*.022),stroke=Math.max(2,r*.22),x=Math.max(r+stroke,Math.min(width-r-stroke,point.x*width)),y=Math.max(r+stroke,Math.min(height-r-stroke,point.y*height));
 const svg=Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}"><circle cx="${x}" cy="${y}" r="${r}" fill="none" stroke="white" stroke-width="${stroke*2}"/><circle cx="${x}" cy="${y}" r="${r}" fill="none" stroke="#ff2558" stroke-width="${stroke}"/><path d="M${x-r*1.5},${y}H${x+r*1.5}M${x},${y-r*1.5}V${y+r*1.5}" stroke="#ff2558" stroke-width="${stroke}"/></svg>`);
 return {bytes:await sharp(Buffer.from(source.data,'base64')).composite([{input:svg}]).png().toBuffer(),mime:'image/png'};
}
