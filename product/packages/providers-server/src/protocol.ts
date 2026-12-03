import {createHash} from 'node:crypto';
export function openAISchema(schema:any):any{if(!schema||typeof schema!=='object')throw new Error('INVALID_RESPONSE_SCHEMA');const out:any={};for(const [key,value] of Object.entries(schema)){if(key==='type')out.type=typeof value==='string'?value.toLowerCase():value;else if(key==='properties')out.properties=Object.fromEntries(Object.entries(value as object).map(([k,v])=>[k,openAISchema(v)]));else if(key==='items')out.items=openAISchema(value);else if(['required','enum','description','minimum','maximum','minItems','maxItems','minLength','maxLength','additionalProperties'].includes(key))out[key]=value;else throw new Error('UNSUPPORTED_RESPONSE_SCHEMA');}if(out.type==='object'&&out.additionalProperties===undefined)out.additionalProperties=false;return out;}
// Compatible relays may accept response_format while ignoring its schema.
// Repeat the same schema as transport instructions; business text is untouched.
export function visionMessages(content:unknown[],systemPrompt?:string,schema?:unknown,profile?:'production-analysis-v1'){
 const transport=schema?{type:'text',text:(profile==='production-analysis-v1'?'RESPONSE TRANSPORT CONTRACT: Return one JSON object with every required canonical field and the specified types and enum values. Do not translate canonical keys or omit required fields. JSON Schema: ':'RESPONSE TRANSPORT CONTRACT: Return only one valid JSON value matching this exact JSON Schema. Use every required field and the exact property names and types. Do not translate keys, add keys, omit fields, or wrap JSON in Markdown. JSON Schema: ')+JSON.stringify(schema)}:undefined;
 return [...(systemPrompt?[{role:'system',content:systemPrompt}]:[]),{role:'user',content:transport?[...content,transport]:content}];
}
const DIAGNOSTIC_KEYS=new Set(['sketch','reference','category','view','neckline','sleeves','frontOpening','hem','length','garment','material','pattern','patternDirection','patternSpacing','primaryColor','secondaryColor','box_2d','图1','图2','服装品类','视图','领型','袖型袖长','前中门襟','下摆','长度','可见材质','花纹类型','图案方向','条纹粗细和间距','服装主色','服装辅色','name','fit','sleeve','color','craft','uncertainties']);
export function schemaShape(value:unknown):unknown{
 let nodes=0,budget=7800,truncated=false;
 const walk=(v:unknown,depth:number):any=>{
  if(++nodes>128||depth>5||budget<120){truncated=true;return{type:'truncated'};}budget-=120;
  if(v===null)return{type:'null'};
  if(Array.isArray(v))return{type:'array',length:v.length,itemTypes:v.slice(0,8).map(x=>x===null?'null':Array.isArray(x)?'array':typeof x==='number'?(Number.isInteger(x)?'integer':'number'):typeof x)};
  if(typeof v==='object'){
   const entries=Object.entries(v),known=entries.filter(([key])=>DIAGNOSTIC_KEYS.has(key)),properties:Record<string,unknown>={};let kept=0;
   for(const [key,x]of known){if(kept>=40||budget<240){truncated=true;break;}budget-=Buffer.byteLength(key)+30;properties[key]=walk(x,depth+1);kept++;}
   return{type:'object',keyCount:entries.length,unknownKeyCount:entries.length-known.length,properties};
  }
  return{type:typeof v==='number'?(Number.isInteger(v)?'integer':'number'):typeof v};
 };
 const result={...walk(value,0),truncated};if(Buffer.byteLength(JSON.stringify(result))>8192)return{type:'truncated',truncated:true};return result;
}
export class ProviderSchemaError extends Error{
 readonly code='PROVIDER_SCHEMA_MISMATCH';diagnostic?:Record<string,unknown>;
 constructor(readonly path:string,readonly reason:string){super(`PROVIDER_SCHEMA_MISMATCH at ${path}: ${reason}`);this.name='ProviderSchemaError';}
}
export function validateResponseSchema(value:any,schema:any){
 const s=openAISchema(schema),bad=(path:string,reason:string):never=>{throw new ProviderSchemaError(path,reason);};
 function check(v:any,r:any,path:string):void{
  if(r.enum&&!r.enum.includes(v))bad(path,'enum_mismatch');
  if(r.type==='object'){
   if(!v||Array.isArray(v)||typeof v!=='object')bad(path,'expected_object');
   for(const key of r.required??[])if(!Object.hasOwn(v,key))bad(path+'.'+key,'missing_required_property');
   for(const [key,item]of Object.entries(v)){if(r.additionalProperties===false&&!Object.hasOwn(r.properties??{},key))bad(path+'.<unexpected>','unexpected_property');if(r.properties?.[key])check(item,r.properties[key],path+'.'+key);}
  }else if(r.type==='array'){
   if(!Array.isArray(v))bad(path,'expected_array');
   if(r.minItems!==undefined&&v.length<r.minItems||r.maxItems!==undefined&&v.length>r.maxItems)bad(path,'array_length');
   v.forEach((item:any,index:number)=>check(item,r.items,path+'['+index+']'));
  }else if(r.type==='string'){
   if(typeof v!=='string')bad(path,'expected_string');
   if(r.minLength!==undefined&&v.length<r.minLength||r.maxLength!==undefined&&v.length>r.maxLength)bad(path,'string_length');
  }else if(r.type==='integer'||r.type==='number'){
   if(typeof v!=='number'||!Number.isFinite(v)||r.type==='integer'&&!Number.isInteger(v))bad(path,'expected_'+r.type);
   if(r.minimum!==undefined&&v<r.minimum||r.maximum!==undefined&&v>r.maximum)bad(path,'number_range');
  }else if(r.type==='boolean'){if(typeof v!=='boolean')bad(path,'expected_boolean');}
  else if(r.type==='null'){if(v!==null)bad(path,'expected_null');}
  else bad(path,'unsupported_type');
 }
 try{check(value,s,'$');}catch(error){if(error instanceof ProviderSchemaError)error.diagnostic={schemaSha256:createHash('sha256').update(JSON.stringify(s)).digest('hex'),errorPath:error.path,reason:error.reason,shape:schemaShape(value)};throw error;}
}
export function imageSize(ratio='1:1',resolution='1K'){const sizes:Record<string,string>={'1:1':'1024x1024','3:4':'768x1024','4:3':'1024x768','2:3':'1024x1536','3:2':'1536x1024','16:9':'1536x864','9:16':'864x1536'};if(!sizes[ratio]){if(!/^\d{1,5}:\d{1,5}$/.test(ratio))throw new Error('UNSUPPORTED_ASPECT_RATIO');const [w,h]=ratio.split(':').map(Number);if(!w||!h||w/h<0.25||w/h>4)throw new Error('UNSUPPORTED_ASPECT_RATIO');const factor=1024/Math.max(w,h);sizes[ratio]=`${Math.round(w*factor/8)*8}x${Math.round(h*factor/8)*8}`;}const scale=({'1K':1,'2K':2,'4K':4} as Record<string,number>)[resolution];if(!scale)throw new Error('UNSUPPORTED_IMAGE_SIZE');return sizes[ratio].split('x').map(n=>Number(n)*scale).join('x');}
