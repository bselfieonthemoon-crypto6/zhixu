import type {TaskSpec} from '@zhixu/contracts';
import {fail} from './security.js';
const structuredFields=new Set(['fabricRecipe','history','plans','materials','yarnSpecs','replacements','manualRules','usedSuggestions','sketchCrop','referenceCrop','swatchCrop','viewRegions','confirmedAnalysis']);
function forbidden():never {fail('IMAGE_PERSISTENCE_FORBIDDEN',400,'参数仅能包含文字和结构化元数据，图片请通过本地文件上传');}
export function metadataOnly(value:unknown){
 let nodes=0,numericArrayLeaves=0;
 function visit(v:any,depth:number,byteTree?:{count:number},field=''){
  if(++nodes>5000||depth>12)forbidden();
  if(typeof v==='number'&&byteTree&&Number.isInteger(v)&&v>=0&&v<=255&&++byteTree.count>=32)forbidden();
  if(typeof v==='string'){
   if(/^\s*[\[{]/.test(v)){
    let parsed:any,valid=false;try{parsed=JSON.parse(v);valid=true;}catch{}
    if(valid){visit(parsed,depth+1,byteTree??(structuredFields.has(field)?undefined:{count:0}));return;}
   }
   let text=v;for(let n=0;n<3;n++){text=text.replace(/\\u([a-f0-9]{4})/gi,(_m,h)=>String.fromCharCode(parseInt(h,16)));try{text=decodeURIComponent(text);}catch{}}
   if(/(?:data\s*:|https?:\/\/|iVBORw0KGgo|\/9j\/|UklGR[A-Za-z0-9+/]|[A-Za-z0-9+/]{160,}={0,2})/i.test(text))forbidden();
   if(text!==v&&/^\s*[\[{]/.test(text)){let parsed:any;try{parsed=JSON.parse(text);}catch{forbidden();}visit(parsed,depth+1,byteTree??{count:0});}
   return;
  }
  if(Array.isArray(v)){
   if(v.length&&v.every(x=>Number.isInteger(x)&&x>=0&&x<=255)){numericArrayLeaves+=v.length;if(numericArrayLeaves>=32)forbidden();}
   for(const x of v)visit(x,depth+1,byteTree,field);return;
  }
  if(v&&typeof v==='object')for(const [key,child]of Object.entries(v)){
   if(/^(?:url|src|data|base64|bytes|blob|file|path|inlineData|image|pixels|pixelData|chunks|buffer|binary)$/i.test(key))forbidden();
   visit(child,depth+1,byteTree,key);
  }
 }
 visit(value,0);
}
export function inputPolicy(spec:TaskSpec){
 if(JSON.stringify(spec.parameters).length>96000)forbidden();
 metadataOnly(spec.parameters);metadataOnly(spec.regions??[]);
 for(const input of spec.inputs){metadataOnly(input.inputId);metadataOnly(input.role);}
 if(new Set(spec.inputs.map(i=>i.ordinal)).size!==spec.inputs.length)fail('INPUT_DESCRIPTOR_INVALID');
 const descriptors=new Map<string,string>(),roles=new Set<string>();
 for(const input of spec.inputs){const identity=JSON.stringify([input.sha256,input.bytes,input.mime]),previous=descriptors.get(input.inputId),role=input.inputId+':'+input.role;if(previous&&previous!==identity||roles.has(role))fail('INPUT_DESCRIPTOR_INVALID');descriptors.set(input.inputId,identity);roles.add(role);}
 if([...descriptors.keys()].reduce((n,key)=>n+spec.inputs.find(i=>i.inputId===key)!.bytes,0)>96*1024*1024)fail('INPUT_DESCRIPTOR_INVALID');
}
