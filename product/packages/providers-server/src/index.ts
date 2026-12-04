import {imageTransport} from './image-transport.js';
export {imageTransport} from './image-transport.js';
import {usesNativeImageResponse,outputSizeForModel,checkNativeImageInputs} from './openai-image-options.js';
export {outputSizeForModel,supportsQuotedSize} from './openai-image-options.js';
import {observeRequest,visionTraceParts,type ProviderObserver} from './request-audit.js';
export type {ProviderTrace} from './request-audit.js';
import {ChatCompletionStream} from './chat-stream.js';
import {visionImage} from './vision-image.js';
import {visionResponseFormat,visionText,visionResponseDiagnostic,visionEnvelopeSchema,visionRuntimeControls,visionStreamEnabled,normalizeVisionJson} from './vision-transport.js';
import {validateRegionMask,type RegionMaskTransport} from './region-mask.js';
export {createRegionMask,validateRegionMask,REGION_MASK_CAPABILITY,REGION_MASK_PROFILE,type RegionMaskTransport} from './region-mask.js';
import {openAISchema,validateResponseSchema,imageSize,visionMessages,ProviderSchemaError} from './protocol.js';
export {openAISchema,validateResponseSchema,imageSize} from './protocol.js';
import {createCipheriv,createDecipheriv,randomBytes,createHash} from 'node:crypto';
import {setTimeout as delay} from 'node:timers/promises';
import https from 'node:https';import dns from 'node:dns/promises';import ipaddr from 'ipaddr.js';import sharp from 'sharp';
export const MAX_IMAGE=12*1024*1024;
// An uncompressed 4096-square RGBA PNG can exceed 64 MiB. Keep the result and
// its base64 envelope bounded independently from uploads.
export const MAX_OUTPUT_IMAGE=68*1024*1024;
const MAX_INLINE_IMAGE_RESPONSE=Math.ceil(MAX_OUTPUT_IMAGE/3)*4+65536;
export const MAX_TOAPI_REFERENCE=10*1024*1024;
const NETWORK_CODES=new Set(['ECONNRESET','ETIMEDOUT','ENOTFOUND','EAI_AGAIN','ECONNREFUSED','ERR_TLS_CERT_ALTNAME_INVALID','CERT_HAS_EXPIRED','UNABLE_TO_VERIFY_LEAF_SIGNATURE','DEPTH_ZERO_SELF_SIGNED_CERT','REQUEST_ABORTED','REQUEST_DEADLINE','RESPONSE_TOO_LARGE']);
export class ProviderTransportError extends Error{
 readonly code:string;readonly networkCode:string;diagnostic?:{dispatch?:'not_sent';stage?:'vision_request'|'image_request'|'output_download';hostname?:string;operationDispatch?:'sent'};
 constructor(error:unknown,dispatch?:'not_sent'){const raw=error as {code?:string;message?:string};const timeout=raw?.message==='PROVIDER_TIMEOUT'||raw?.code==='REQUEST_DEADLINE';const networkCode=raw?.code==='REQUEST_DEADLINE'?'REQUEST_DEADLINE':raw?.message==='PROVIDER_TIMEOUT'?'SOCKET_TIMEOUT':NETWORK_CODES.has(raw?.code??'')?raw.code!:'OTHER_NETWORK_ERROR';super(timeout?`服务商连接超时，执行状态需要核对（${networkCode}）`:`服务商连接未完成，执行状态需要核对（${networkCode}）`);this.name='ProviderTransportError';this.code=timeout?'PROVIDER_TIMEOUT':'PROVIDER_UNCERTAIN';this.networkCode=networkCode;this.diagnostic=dispatch?{dispatch}:undefined;}
}

export class ProviderOperationError extends Error{
 constructor(readonly code:'PROVIDER_HTTP_ERROR'|'PROVIDER_INVALID_JSON'|'PROVIDER_INVALID_RESPONSE'|'PROVIDER_ASPECT_MISMATCH'|'PROVIDER_INVALID_IMAGE'|'PROVIDER_EGRESS_DENIED'|'PROVIDER_OUTPUT_EGRESS_DENIED'|'PROVIDER_TASK_FAILED',readonly diagnostic:Record<string,unknown>={}){super(code);this.name='ProviderOperationError';}
}
function providerJson(value:string|Buffer,stage:'envelope'|'content'){
 try{return JSON.parse(value.toString());}catch{throw new ProviderOperationError('PROVIDER_INVALID_JSON',{stage,responseBytes:Buffer.byteLength(value)});}
}
function imageResponseDiagnostic(envelope:unknown,status:number){
 const kind=(value:unknown)=>value===null?'null':Array.isArray(value)?'array':typeof value;
 const object=envelope&&typeof envelope==='object'&&!Array.isArray(envelope)?envelope as Record<string,unknown>:undefined;
 const data=object?.data;const first=Array.isArray(data)?data[0]:undefined;
 const item=first&&typeof first==='object'&&!Array.isArray(first)?first as Record<string,unknown>:undefined;
 return {stage:'image_response',operationDispatch:'sent',httpStatus:status,envelopeType:kind(envelope),knownKeys:['data','error','choices','output','result'].filter(key=>object&&Object.hasOwn(object,key)),dataType:kind(data),...(Array.isArray(data)?{dataCount:Math.min(data.length,100)}:{}),firstItemType:kind(first),imageFieldType:kind(item?.b64_json),urlFieldType:kind(item?.url)};
}
function master(){const k=Buffer.from(process.env.SECRET_MASTER_KEY??'','base64');if(k.length!==32)throw new Error('Secret master key unavailable');return k;}
export function encrypt(value:string,aad:string){const n=randomBytes(12),c=createCipheriv('aes-256-gcm',master(),n);c.setAAD(Buffer.from(aad));return Buffer.concat([n,c.update(value),c.final(),c.getAuthTag()]).toString('base64');}
export function decrypt(value:string,aad:string){const b=Buffer.from(value,'base64'),d=createDecipheriv('aes-256-gcm',master(),b.subarray(0,12));d.setAAD(Buffer.from(aad));d.setAuthTag(b.subarray(-16));return Buffer.concat([d.update(b.subarray(12,-16)),d.final()]).toString();}
export function publicIP(address:string){try{let a=ipaddr.parse(address);if(a.kind()==='ipv6'&&(a as ipaddr.IPv6).isIPv4MappedAddress())a=(a as ipaddr.IPv6).toIPv4Address();return a.range()==='unicast';}catch{return false;}}
export function providerDeadline(kind:'vision'|'image'|'download'){
 const table={vision:{key:'PROVIDER_VISION_DEADLINE_MS',defaultMs:300000,maxMs:600000},image:{key:'PROVIDER_IMAGE_DEADLINE_MS',defaultMs:480000,maxMs:900000},download:{key:'PROVIDER_DOWNLOAD_DEADLINE_MS',defaultMs:60000,maxMs:120000}},rule=table[kind],value=process.env[rule.key];
 if(value===undefined)return rule.defaultMs;const ms=Number(value);if(!Number.isInteger(ms)||ms<1000||ms>rule.maxMs)throw new Error('INVALID_PROVIDER_TIMEOUT_CONFIG');return ms;
}
export function providerWatchdogMs(){const backup=Math.max(providerDeadline('vision'),providerDeadline('image')+3*providerDeadline('download')+750)+30000;if(backup>=900000)throw new Error('INVALID_PROVIDER_TIMEOUT_CONFIG');return backup;}
export async function safeRequest(url:string,options:{method?:string;headers?:Record<string,string>;body?:Buffer;output?:boolean;provider?:boolean;chatStream?:boolean;limit?:number;brSubmit?:boolean;downloadRedirect?:boolean;payment?:'wechat'|'alipay';signal?:AbortSignal;deadlineMs?:number;stage?:'vision_request'|'image_request'|'output_download'}={}){
 let u:URL;try{u=new URL(url);}catch{throw new TypeError('Invalid URL');}const allowedHostname=(hostname:string)=>{const allowed=(process.env.PROVIDER_ALLOWED_HOSTS??'').split(',').map(x=>x.trim().toLowerCase());return allowed.includes(hostname.toLowerCase())?hostname:undefined;};const diagnosticHost=allowedHostname(u.hostname);
 const allowed=options.payment?options.payment==='wechat'?['api.mch.weixin.qq.com']:['openapi.alipay.com']:process.env.PROVIDER_ALLOWED_HOSTS?.split(',').map(x=>x.trim())??[];
 if(u.protocol!=='https:'||u.username||u.password||u.hash||(u.port&&u.port!=='443')||((options.payment||(!options.output&&!options.provider))&&!allowed.includes(u.hostname))||(options.provider&&!!u.search))throw new Error('EGRESS_DENIED');
 const deadlineMs=options.deadlineMs??120000;if(!Number.isFinite(deadlineMs)||deadlineMs<=0||deadlineMs>900000)throw new Error('INVALID_PROVIDER_TIMEOUT_CONFIG');
 return await new Promise<{bytes:Buffer;status:number;mime:string;headers:Record<string,string|undefined>}>((resolve,reject)=>{
  let settled=false,dispatched=false,handshaking=false,request:ReturnType<typeof https.request>|undefined,timer:ReturnType<typeof setTimeout>|undefined,connectTimer:ReturnType<typeof setTimeout>|undefined;
  const clearConnect=()=>{if(connectTimer)clearTimeout(connectTimer);connectTimer=undefined;};
  const cleanup=()=>{if(timer)clearTimeout(timer);clearConnect();options.signal?.removeEventListener('abort',aborted);};
  const failed=(error:unknown)=>{if(settled)return;if(error instanceof ProviderTransportError&&options.stage)error.diagnostic={...error.diagnostic,stage:options.stage,...(diagnosticHost?{hostname:diagnosticHost}:{})};settled=true;cleanup();reject(error);};
  const stop=(error:Error)=>{failed(error);try{request?.destroy(error);}catch{/* A destroyed transport cannot change the settled outcome. */}};
  // A queued HTTPS body cannot reach a new peer before its TLS handshake.
  // Once a socket is usable, loss of the response is deliberately ambiguous.
  const disposition=()=>!dispatched||handshaking?'not_sent' as const:undefined;
  const aborted=()=>stop(new ProviderTransportError({code:'REQUEST_ABORTED'},disposition()));
  if(options.signal?.aborted){aborted();return;}
  options.signal?.addEventListener('abort',aborted,{once:true});
  timer=setTimeout(()=>stop(new ProviderTransportError({code:'REQUEST_DEADLINE'},disposition())),deadlineMs);
  const boundedConnect=options.provider&&!!options.stage&&options.stage!=='output_download';
  if(boundedConnect&&deadlineMs>8000)connectTimer=setTimeout(()=>stop(new ProviderTransportError({code:'REQUEST_DEADLINE'},disposition())),8000);
  void(async()=>{
   try{
    const addresses=await dns.lookup(u.hostname,{all:true});if(settled)return;
    if(!addresses.length||addresses.some(a=>!publicIP(a.address))){
     failed(options.provider&&!options.output&&!options.payment
      ?new ProviderOperationError('PROVIDER_EGRESS_DENIED',{dispatch:'not_sent',stage:options.stage,...(diagnosticHost?{hostname:diagnosticHost}:{})})
      :new Error('EGRESS_DENIED'));
     return;
    }
    const selected=addresses[0];
    const familyOptions:Pick<import('node:net').TcpNetConnectOpts,'autoSelectFamily'|'autoSelectFamilyAttemptTimeout'>={autoSelectFamily:true,autoSelectFamilyAttemptTimeout:250};
    request=https.request(u,{method:options.method??'GET',headers:options.headers,...familyOptions,lookup:(_h,_o,cb)=>{if(typeof _o==='object'&&(_o as any).all)(cb as any)(null,addresses);else cb(null,selected.address,selected.family);},timeout:deadlineMs},res=>{
     clearConnect();handshaking=false;
     if(settled){res.resume();return;}
     if(options.downloadRedirect && options.output && [301,302,303,307,308].includes(res.statusCode??0) && res.headers.location){
      res.resume(); settled=true;cleanup();resolve({bytes:Buffer.alloc(0),status:res.statusCode!,mime:'',headers:{location:res.headers.location}});return;
     }
     if(options.brSubmit && [400,403,422].includes(res.statusCode??0)){
      let size=0;const chunks:Buffer[]=[];const diagnostic={httpStatus:res.statusCode,brInputRejected:res.statusCode!==403};
      res.on('data',(chunk:Buffer)=>{size+=chunk.length;if(size<=16384)chunks.push(chunk);else stop(new ProviderOperationError('PROVIDER_HTTP_ERROR',diagnostic));});
      res.on('end',()=>{let unsupported=false;try{const e=JSON.parse(Buffer.concat(chunks).toString()).error;unsupported=res.statusCode===400&&e?.code==='async_not_supported';
        if(['content_policy_violation','content_filter','invalid_prompt'].includes(e?.code)||e?.type==='invalid_request_error')diagnostic.brInputRejected=true;}catch{}
       stop(new ProviderOperationError('PROVIDER_HTTP_ERROR',unsupported?{httpStatus:400,asyncUnsupported:true}:diagnostic));});
      res.on('error',err=>failed(new ProviderTransportError(err)));return;
     }
     if((res.statusCode??500)>=300){res.resume();stop(new ProviderOperationError('PROVIDER_HTTP_ERROR',{httpStatus:res.statusCode??0,...(res.headers['retry-after']?{retryAfter:String(res.headers['retry-after'])}:{})}));return;}
     const responseLimit=options.limit??32*1024*1024;
     if(Number(res.headers['content-length'])>responseLimit){stop(new ProviderTransportError({code:'RESPONSE_TOO_LARGE'}));return;}
     let size=0;const chunks:Buffer[]=[];const chat=options.chatStream&&String(res.headers['content-type']??'').split(';')[0]==='text/event-stream'?new ChatCompletionStream():undefined;const finish=(bytes:Buffer)=>{if(settled)return;settled=true;cleanup();resolve({bytes,status:res.statusCode??500,mime:chat?'application/json':String(res.headers['content-type']??''),headers:Object.fromEntries(Object.entries(res.headers).map(([k,v])=>[k,Array.isArray(v)?v.join(','):v]))});};
     res.on('data',(b:Buffer)=>{if(settled)return;size+=b.length;if(size>responseLimit){stop(new ProviderTransportError({code:'RESPONSE_TOO_LARGE'}));return;}if(chat){try{if(chat.push(b)){finish(Buffer.from(JSON.stringify(chat.result())));res.destroy();}}catch(error){stop(error as Error);}}else chunks.push(b);});
     res.on('end',()=>{if(settled)return;try{finish(chat?Buffer.from(JSON.stringify(chat.result())):Buffer.concat(chunks));}catch(error){stop(error as Error);}});
     res.on('error',error=>failed(new ProviderTransportError(error)));
    });
    if(boundedConnect)request.once('socket',socket=>{
     if(request?.reusedSocket||!socket.connecting){clearConnect();return;}
     handshaking=true;
     socket.once('secureConnect',()=>{handshaking=false;clearConnect();});
    });
    request.on('timeout',()=>stop(new ProviderTransportError(new Error('PROVIDER_TIMEOUT'),disposition())));
    request.on('error',error=>failed(error instanceof ProviderTransportError||error instanceof ProviderOperationError?error:new ProviderTransportError(error,disposition())));
    if(settled){request.destroy();return;}dispatched=true;request.end(options.body);
   }catch(error){failed(error instanceof ProviderTransportError||error instanceof ProviderOperationError?error:new ProviderTransportError(error,disposition()));}
  })();
 });
}
export function isTransientTransferError(error:unknown){
 return error instanceof ProviderTransportError&&['REQUEST_DEADLINE','SOCKET_TIMEOUT','ECONNRESET','ETIMEDOUT','ENOTFOUND','EAI_AGAIN','ECONNREFUSED'].includes(error.networkCode)
  ||error instanceof ProviderOperationError&&error.code==='PROVIDER_HTTP_ERROR'&&[408,429,500,502,503,504].includes(Number(error.diagnostic.httpStatus));
}
// Retrying this GET does not repeat the paid image generation request. Keep the
// URL in memory only, and preserve the final error for delivery reconciliation.
async function downloadOutput(url:string,signal?:AbortSignal,redirects=false){
 for(let attempt=0;;attempt++){
  try{
   let target=url;const deadline=Date.now()+providerDeadline('download');
   for(let hop=0;;hop++){
    const remaining=deadline-Date.now();if(remaining<=0)throw new ProviderTransportError({code:'REQUEST_DEADLINE'});
    const result=await safeRequest(target,{output:true,downloadRedirect:redirects,limit:MAX_OUTPUT_IMAGE,signal,deadlineMs:remaining,stage:'output_download'});
    if(result.status<300)return result;
    if(hop>=4||!result.headers.location)throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE',{stage:'output_download'});
    target=new URL(result.headers.location,target).href;
   }
  }
  catch(error){
   if(attempt>=2||signal?.aborted||!isTransientTransferError(error))throw error;
   try{await delay(250*(attempt+1),undefined,{signal});}catch{throw new ProviderTransportError({code:'REQUEST_ABORTED'});}
  }
 }
}
function imageMime(b:Buffer){return b.length<12?null:b.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]))?'image/png':b[0]===255&&b[1]===216?'image/jpeg':b.toString('ascii',0,4)==='RIFF'&&b.toString('ascii',8,12)==='WEBP'?'image/webp':null;}
async function validateImageWithin(bytes:Uint8Array,mime:string,limit:number){if(bytes.length>limit||bytes.length<12)throw new Error('INVALID_IMAGE');const b=Buffer.from(bytes.buffer,bytes.byteOffset,bytes.byteLength);const actual=imageMime(b);if(!actual||actual!==mime)throw new Error('INVALID_IMAGE');const m=await sharp(b,{limitInputPixels:40_000_000}).metadata();if(!m.width||!m.height||m.pages&&m.pages>1||m.width*m.height>40_000_000||Math.max(m.width,m.height)>16384)throw new Error('INVALID_IMAGE');return {width:m.width,height:m.height};}
export const validateImage=(bytes:Uint8Array,mime:string)=>validateImageWithin(bytes,mime,MAX_IMAGE);
export const validateOutputImage=(bytes:Uint8Array,mime:string)=>validateImageWithin(bytes,mime,MAX_OUTPUT_IMAGE);

async function deliveredImage(bytes:Buffer,mime:string){
 try{await validateOutputImage(bytes,mime);}catch{
  throw new ProviderOperationError('PROVIDER_INVALID_IMAGE',{bytes:bytes.length,mime:['image/png','image/jpeg','image/webp'].includes(mime)?mime:'other'});
 }
 if(mime==='image/png'&&bytes.length>24*1024*1024){
  try{
   const compact=await sharp(bytes,{limitInputPixels:40_000_000}).keepMetadata().webp({lossless:true,effort:2}).toBuffer();
   if(compact.length<bytes.length)return {bytes:compact,mime:'image/webp'};
  }catch{/* PNG is still within the verified delivery cap. */}
 }
 return {bytes,mime};
}

export async function providerReferenceImage(image:{bytes:Uint8Array;mime:string},maxBytes=MAX_IMAGE){
 await validateOutputImage(image.bytes,image.mime);
 if(image.bytes.length<=maxBytes)return image;
 const source=sharp(image.bytes,{limitInputPixels:40_000_000}).keepMetadata();
 for(const quality of [90,75]){
  const bytes=await source.clone().webp({quality,alphaQuality:100}).toBuffer();
  if(bytes.length<=maxBytes)return {bytes,mime:'image/webp'};
 }
 throw Object.assign(new Error('参考图超过此渠道的上传容量'),{
  code:'IMAGE_MODEL_SETTING_UNSUPPORTED',diagnostic:{stage:'image_request',dispatch:'not_sent'},
 });
}
export type ProviderConfig={kind?:'vision'|'image'|'combined';imageTransport?:'auto'|'openai-images'|'toapis-async'|'br-async';baseUrl:string;visionModel:string;imageModel:string;name:string;capabilities:string[]};
// Versioned migration exception for the trusted LOOK bridge only. OpenAI image edits
// has no temperature parameter: retain provenance, use model-default sampling,
// and never transmit a made-up equivalent. Other configurations fail closed.
export function imageSamplingCompatibility(generation:Record<string,unknown>,profile?:string){
 const known=profile==='look-gemini-image-0.25-v1';
 if(profile!==undefined&&!known)throw new Error('UNSUPPORTED_IMAGE_COMPATIBILITY_PROFILE');
 if(Object.keys(generation).some(k=>!['responseModalities','imageConfig',...(known?['temperature']:[])].includes(k)))throw new Error('UNSUPPORTED_GENERATION_CONFIG');
 if(known&&(generation.temperature!==0.25||JSON.stringify(generation.responseModalities)!==JSON.stringify(['TEXT','IMAGE'])))throw new Error('UNSUPPORTED_GENERATION_CONFIG');
 return known?{compatibilityProfile:profile,originalTemperature:0.25,sampling:'model_default',equivalent:false}:undefined;
}
export function services(config:ProviderConfig,key:string,observer?:ProviderObserver){providerWatchdogMs();const origin=config.baseUrl.replace(/\/$/,'');return {async vision(r:{analysisProfile?:'knit-analysis-v1';visionTransport?:{profile:'production-analysis-v1';schema:unknown};prompt:string;images:{bytes:Uint8Array;mime:string}[];systemPrompt?:string;signal?:AbortSignal;parts?:({text:string}|{image:{bytes:Uint8Array;mime:string}})[];generationConfig?:Record<string,unknown>}){const parts=r.parts??[{text:r.prompt},...r.images.map(image=>({image}))];const content:any[]=await Promise.all(parts.map(async p=>{if('text'in p)return {type:'text',text:p.text};const image=r.analysisProfile==='knit-analysis-v1'?await visionImage(config.visionModel,p.image):p.image;return {type:'image_url',image_url:{url:`data:${image.mime};base64,${Buffer.from(image.bytes).toString('base64')}`}};}));const generation=r.generationConfig??{};if(Object.keys(generation).some(k=>!['responseSchema','responseMimeType','temperature','maxOutputTokens'].includes(k)))throw new Error('UNSUPPORTED_GENERATION_CONFIG');if(r.visionTransport&&(r.visionTransport.profile!=='production-analysis-v1'||generation.responseSchema!==undefined))throw new Error('UNSUPPORTED_VISION_TRANSPORT_PROFILE');const schema=generation.responseSchema?openAISchema(generation.responseSchema):r.visionTransport?openAISchema(r.visionTransport.schema):undefined;const envelopeSchema=visionEnvelopeSchema(config.visionModel,schema);const transportSchema=envelopeSchema??schema;const transportMessages=visionMessages(content,r.systemPrompt,transportSchema,r.visionTransport?.profile);if(envelopeSchema)(transportMessages.at(-1)!.content as any[]).push({type:'text',text:'TRANSPORT ENVELOPE ONLY: To satisfy JSON-object mode, put the originally requested JSON array unchanged inside the result field of one object. The server will remove this envelope before the business workflow receives the array. Return exactly the specified object envelope, without additional keys.'});const body=Buffer.from(JSON.stringify({model:config.visionModel,...(visionStreamEnabled(config.visionModel)?{stream:true}:{}),...(r.analysisProfile==='knit-analysis-v1'?visionRuntimeControls(config.visionModel,generation.maxOutputTokens):{}),...(()=>{const format=visionResponseFormat(config.visionModel,transportSchema,generation.responseMimeType==='application/json');return format?{response_format:format}:{};})(),...(generation.temperature!==undefined?{temperature:generation.temperature}:{}),...(generation.maxOutputTokens!==undefined?{max_tokens:generation.maxOutputTokens}:{}),messages:transportMessages}));if(observer)try{const actual=visionTraceParts(transportMessages);observeRequest(observer,'vision',config.visionModel,r.prompt,parts.filter(p=>'text'in p).map(p=>(p as {text:string}).text),actual.texts,actual.images,body.length);}catch{}const out=await safeRequest(origin+'/chat/completions',{provider:true,method:'POST',headers:{Authorization:`Bearer ${key}`,'Content-Type':'application/json'},body,signal:r.signal,deadlineMs:providerDeadline('vision'),stage:'vision_request',chatStream:visionStreamEnabled(config.visionModel)});const parsed=providerJson(out.bytes,'envelope');let text=visionText(parsed);if(text===undefined)throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE',visionResponseDiagnostic(parsed));if(!r.visionTransport&&(transportSchema||generation.responseMimeType==='application/json'))text=normalizeVisionJson(text);if(envelopeSchema){const wrapped=providerJson(text,'content');validateResponseSchema(wrapped,envelopeSchema);text=JSON.stringify(wrapped.result);}if(schema&&!r.visionTransport){try{validateResponseSchema(providerJson(text,'content'),schema);}catch(error){if(error instanceof ProviderSchemaError)error.diagnostic={...error.diagnostic,requestJoinedTextSha256:createHash('sha256').update(r.prompt).digest('hex'),orderedTextSha256:(r.parts?.filter(p=>'text'in p).slice(0,16).map(p=>createHash('sha256').update((p as {text:string}).text).digest('hex'))??[createHash('sha256').update(r.prompt).digest('hex')]),contentBytes:Buffer.byteLength(text),finishReason:['stop','length','content_filter','tool_calls','function_call'].includes(parsed.choices?.[0]?.finish_reason)?parsed.choices[0].finish_reason:'other',orderedImageSha256:r.images.slice(0,10).map(i=>createHash('sha256').update(i.bytes).digest('hex'))};throw error;}}else if(generation.responseMimeType==='application/json'&&!r.visionTransport)providerJson(text,'content');return text;},async edit(r:{brReferenceUrls?:string[];outputAspectRatio?:string;outputTransport?:'inline-image-v1';regionMask?:RegionMaskTransport;compatibilityProfile?:'look-gemini-image-0.25-v1';prompt:string;images:{bytes:Uint8Array;mime:string}[];systemPrompt?:string;signal?:AbortSignal;aspectRatio?:string;parts?:({text:string}|{image:{bytes:Uint8Array;mime:string}})[];generationConfig?:Record<string,unknown>}){const boundary='zhixu'+randomBytes(16).toString('hex');const chunks:Buffer[]=[];const field=(n:string,v:string)=>chunks.push(Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="${n}"\r\n\r\n${v}\r\n`));field('model',config.imageModel);if(r.outputTransport!==undefined){if(r.outputTransport!=='inline-image-v1')throw new Error('UNSUPPORTED_IMAGE_OUTPUT_TRANSPORT');if(!usesNativeImageResponse(config))field('response_format','b64_json');}const finalPrompt=[r.systemPrompt,r.parts?r.parts.map(p=>'text' in p?p.text:`[Reference image ${r.parts!.filter(x=>'image' in x).indexOf(p)+1}]`).join('\n'):r.prompt].filter(Boolean).join('\n');field('prompt',finalPrompt);const generation=r.generationConfig??{};imageSamplingCompatibility(generation,r.compatibilityProfile);const imageConfig=generation.imageConfig as any;const ratio=r.outputAspectRatio??'3:4';if(imageConfig&&Object.keys(imageConfig).some(k=>!['aspectRatio','imageSize'].includes(k)))throw new Error('UNSUPPORTED_GENERATION_CONFIG');if(imageConfig?.imageSize&&!['1K','2K','4K'].includes(imageConfig.imageSize))throw new Error('UNSUPPORTED_IMAGE_SIZE');const size=outputSizeForModel(config,ratio,imageConfig?.imageSize??'1K');field('size',size);const orderedImages=r.parts?r.parts.filter(p=>'image' in p).map(p=>(p as {image:{bytes:Uint8Array;mime:string}}).image):r.images;checkNativeImageInputs(config,finalPrompt,orderedImages.length);if(r.regionMask!==undefined){await validateRegionMask(r.regionMask,orderedImages[0],config.capabilities);}for(let x=0;x<orderedImages.length;x++){const i=orderedImages[x];chunks.push(Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="image[]"; filename="reference-${x}.${i.mime==='image/jpeg'?'jpg':i.mime==='image/webp'?'webp':'png'}"\r\nContent-Type: ${i.mime}\r\n\r\n`),Buffer.from(i.bytes),Buffer.from('\r\n'));}if(r.regionMask!==undefined)chunks.push(Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="mask"; filename="region-mask.png"\r\nContent-Type: image/png\r\n\r\n`),Buffer.from(r.regionMask.bytes),Buffer.from('\r\n'));chunks.push(Buffer.from(`--${boundary}--\r\n`));const textOnly=orderedImages.length===0;const urls=r.brReferenceUrls;
if(urls&&(imageTransport(config)!=='br-async'||r.regionMask||urls.length!==orderedImages.length))throw new Error('INVALID_REFERENCE_URLS');
const jsonRequest=textOnly||!!urls;
const body=jsonRequest?Buffer.from(JSON.stringify({model:config.imageModel,prompt:finalPrompt,size,n:1,...(urls?{images:urls.map(url=>({image_url:asyncUrl(url)}))}:{}),...(r.outputTransport&&!usesNativeImageResponse(config)?{response_format:'b64_json'}:{})})):Buffer.concat(chunks);observeRequest(observer,'image',config.imageModel,r.prompt,r.parts?r.parts.filter(p=>'text'in p).map(p=>(p as {text:string}).text):[r.prompt],[finalPrompt],orderedImages,body.length);const out=await safeRequest(origin+(textOnly?'/images/generations':'/images/edits'),{provider:true,brSubmit:imageTransport(config)==='br-async',method:'POST',headers:{Authorization:`Bearer ${key}`,'Content-Type':jsonRequest?'application/json':`multipart/form-data; boundary=${boundary}`},body,signal:r.signal,limit:MAX_INLINE_IMAGE_RESPONSE,deadlineMs:providerDeadline('image'),stage:'image_request'});const envelope=providerJson(out.bytes,'envelope');const data=envelope?.data?.[0];let bytes:Buffer,mime='image/png';if(typeof data?.b64_json==='string'){if(data.b64_json.length>Math.ceil(MAX_OUTPUT_IMAGE/3)*4)throw new ProviderOperationError('PROVIDER_INVALID_IMAGE',{stage:'output_download',operationDispatch:'sent'});bytes=Buffer.from(data.b64_json,'base64');mime=imageMime(bytes)??'unknown';}else if(typeof data?.url==='string'){let fetched;try{fetched=await downloadOutput(data.url,r.signal,imageTransport(config)==='br-async');}catch(error){if((error as Error).message==='EGRESS_DENIED')throw new ProviderOperationError('PROVIDER_OUTPUT_EGRESS_DENIED',{stage:'output_download',operationDispatch:'sent',outputHostname:new URL(data.url).hostname});if(error instanceof ProviderTransportError){error.diagnostic={...error.diagnostic,stage:'output_download',operationDispatch:'sent'};throw error;}if(error instanceof ProviderOperationError)throw new ProviderOperationError(error.code,{...error.diagnostic,stage:'output_download',operationDispatch:'sent'});throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE',{stage:'output_download',operationDispatch:'sent'});}bytes=fetched.bytes;mime=fetched.mime.split(';')[0];}else throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE',imageResponseDiagnostic(envelope,out.status));return deliveredImage(bytes,mime);}};}

export type AsyncImageStatus='queued'|'in_progress'|'completed'|'failed';
export type AsyncImageInput={outputAspectRatio?:string;compatibilityProfile?:'look-gemini-image-0.25-v1';prompt:string;systemPrompt?:string;images?:{bytes:Uint8Array;mime:string}[];parts?:({text:string}|{image:{bytes:Uint8Array;mime:string}})[];generationConfig?:Record<string,unknown>;regionMask?:RegionMaskTransport;signal?:AbortSignal};
export type AsyncImageTask={id:string;status:AsyncImageStatus;clientBusinessId?:string;progress?:number;url?:string;retryAfterMs?:number;channelUnavailable?:boolean;failureCode?:string};
const taskIdPattern=/^[A-Za-z0-9_-]{1,200}$/;
function asyncUrl(value:unknown):string {if(typeof value!=='string')throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE');let u:URL;try{u=new URL(value);}catch{throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE');}if(u.protocol!=='https:'||u.username||u.password||u.hash||(u.port&&u.port!=='443'))throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE');return value;}
function retryAfter(value:string|undefined):number|undefined {if(!value)return;const seconds=Number(value);const ms=Number.isFinite(seconds)?seconds*1000:Date.parse(value)-Date.now();return Number.isFinite(ms)?Math.max(0,Math.min(ms,3600000)):undefined;}
function asyncTask(envelope:any,header?:string):AsyncImageTask {
 const status=envelope?.status==='pending'?'queued':envelope?.status;
 if(typeof envelope?.id!=='string'||!taskIdPattern.test(envelope.id)||!['queued','in_progress','completed','failed'].includes(status))throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE');
 const progress=envelope.progress,business=envelope.client_business_id;
 if(progress!==undefined&&(typeof progress!=='number'||!Number.isFinite(progress)||progress<0||progress>100))throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE');
 if(business!=null&&(typeof business!=='string'||!taskIdPattern.test(business)))throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE');
 const rejected=status==='failed'&&(['invalid_request_error','content_policy_violation','content_filter','invalid_prompt'].includes(envelope.error?.code)||envelope.error?.type==='invalid_request_error');
 const url=status==='completed'?asyncUrl(envelope.result?.data?.[0]?.url??envelope.url):undefined;
 const unavailable=status==='failed'&&['server_error','service_unavailable','upstream_timeout','rate_limit_exceeded','upstream_unavailable'].includes(envelope.error?.code);
 const wait=retryAfter(header);
 return {id:envelope.id,status,...(business?{clientBusinessId:business}:{}),...(progress===undefined?{}:{progress}),...(url?{url}:{}),...(unavailable?{channelUnavailable:true}:{}),...(rejected?{failureCode:'PROVIDER_INPUT_REJECTED'}:{}),...(wait===undefined?{}:{retryAfterMs:wait})};
}
function brTask(data:any,header?:string):AsyncImageTask {
 if(typeof data?.id!=='string'||!/^imgtask_[a-zA-Z0-9_-]{1,190}$/.test(data.id))throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE');
 const states:Record<string,AsyncImageStatus>={processing:'in_progress',queued:'queued',pending:'queued',completed:'completed',failed:'failed',canceled:'failed',cancelled:'failed'};
 const status=Object.hasOwn(states,data.status)?states[data.status]:undefined;
 if(!status)throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE');
 const p=typeof data.progress==='string'&&/^\d+(?:\.\d+)?%?$/.test(data.progress)?parseFloat(data.progress):data.progress;
 const upstream=data.status==='failed'&&data.error?.type==='upstream_error';
 return {id:data.id,status,...(Number.isFinite(p)&&p>=0&&p<=100?{progress:p}:{}),
  ...(status==='completed'?{url:asyncUrl(data.data?.[0]?.url)}:{}),
  ...(status==='failed'?{channelUnavailable:upstream,failureCode:upstream?'PROVIDER_ASYNC_FAILED':data.status==='failed'?'PROVIDER_INPUT_REJECTED':'PROVIDER_ASYNC_CANCELLED'}:{}),
  retryAfterMs:retryAfter(header)};
}
export function isAsyncImageProvider(config:ProviderConfig){return config.kind!=='vision' && !!config.imageModel?.trim() && ['toapis-async','br-async'].includes(imageTransport(config));}
export function asyncImageServices(config:ProviderConfig,key:string){
 const br=imageTransport(config)==='br-async';
 const origin=config.baseUrl.replace(/\/$/,'');const auth={Authorization:`Bearer ${key}`};
 function validate(r:AsyncImageInput){
  if(r.regionMask!==undefined)throw new Error('UNSUPPORTED_IMAGE_MASK');
  const generation=r.generationConfig??{};imageSamplingCompatibility(generation,r.compatibilityProfile);const imageConfig=generation.imageConfig as Record<string,unknown>|undefined;
  if(imageConfig&&Object.keys(imageConfig).some(k=>!['aspectRatio','imageSize'].includes(k)))throw new Error('UNSUPPORTED_GENERATION_CONFIG');
  if(imageConfig?.imageSize!==undefined&&!['1K','2K','4K'].includes(String(imageConfig.imageSize)))throw new Error('UNSUPPORTED_IMAGE_SIZE');
  return {size:r.outputAspectRatio??'3:4',resolution:String(imageConfig?.imageSize??'1K').toLowerCase()};
 }
 async function post(body:string,business:string,signal?:AbortSignal){
  const headers:Record<string,string>={...auth,'Content-Type':'application/json'};
  if(br)headers['Idempotency-Key']=business;
  const out=await safeRequest(origin+'/images/generations',{provider:true,brSubmit:br,method:'POST',headers,body:Buffer.from(body),signal,deadlineMs:30000,stage:'image_request'});
  if(br&&out.status!==202)throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE');
  return (br?brTask:asyncTask)(providerJson(out.bytes,'envelope'),out.headers['retry-after']);
 }
 function prepare(r:AsyncImageInput & {uploadedUrls:string[];clientBusinessId:string}){
   const {size,resolution}=validate(r);if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(r.clientBusinessId))throw new Error('INVALID_CLIENT_BUSINESS_ID');
   const images=r.parts?r.parts.filter(p=>'image'in p).map(p=>(p as {image:unknown}).image):r.images??[];if(!Array.isArray(r.uploadedUrls)||r.uploadedUrls.length!==images.length)throw new Error('INVALID_REFERENCE_URLS');const urls=r.uploadedUrls.map(asyncUrl);
   let imageIndex=0;const prompt=[r.systemPrompt,r.parts?r.parts.map(p=>'text'in p?p.text:`[Reference image ${++imageIndex}]`).join('\n'):r.prompt].filter(Boolean).join('\n');
   return JSON.stringify(br?{model:config.imageModel,prompt,n:1,size:outputSizeForModel(config,size,resolution.toUpperCase()),async:true,...(urls.length?{image:urls}:{})}
    :{model:config.imageModel,prompt,n:1,size,resolution,...(urls.length?{image_urls:urls}:{}),client_business_id:r.clientBusinessId});
 }
 return {validate,protocol:br?'br-async':'toapis-async',prepare,replay:post,
  async upload(original:{bytes:Uint8Array;mime:string},signal?:AbortSignal){
   if(br)throw new Error('BR_REFERENCE_URL_REQUIRED');
   const image=await providerReferenceImage(original,MAX_TOAPI_REFERENCE);
   const boundary='zhixu'+randomBytes(16).toString('hex');const ext=image.mime==='image/jpeg'?'jpg':image.mime==='image/webp'?'webp':'png';
   const body=Buffer.concat([Buffer.from(`--${boundary}\r\nContent-Disposition: form-data; name="file"; filename="reference.${ext}"\r\nContent-Type: ${image.mime}\r\n\r\n`),Buffer.from(image.bytes),Buffer.from(`\r\n--${boundary}--\r\n`)]);
   const out=await safeRequest(origin+'/uploads/images',{provider:true,method:'POST',headers:{...auth,'Content-Type':`multipart/form-data; boundary=${boundary}`},body,signal,deadlineMs:providerDeadline('download'),stage:'image_request'});const data=providerJson(out.bytes,'envelope');if(data?.success!==true)throw new ProviderOperationError('PROVIDER_INVALID_RESPONSE');return asyncUrl(data?.data?.url);
  },
  async submit(r:AsyncImageInput & {uploadedUrls:string[];clientBusinessId:string}){
   return post(prepare(r),r.clientBusinessId,r.signal);
  },
  async query(id:string,signal?:AbortSignal){if(typeof id!=='string'||!taskIdPattern.test(id)||br&&!/^imgtask_[A-Za-z0-9_-]+$/.test(id))throw new Error('INVALID_TASK_ID');const out=await safeRequest(origin+'/images/generations/'+encodeURIComponent(id),{provider:true,headers:auth,signal,deadlineMs:25000,stage:'image_request'});return (br?brTask:asyncTask)(providerJson(out.bytes,'envelope'),out.headers['retry-after']);},
  async download(url:string,signal?:AbortSignal){const fetched=await downloadOutput(asyncUrl(url),signal,br);return deliveredImage(fetched.bytes,fetched.mime.split(';')[0]);}
 };
}
