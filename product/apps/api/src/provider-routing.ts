import {z} from 'zod';
import {pool} from '@zhixu/db';
import {isAsyncImageProvider} from '@zhixu/providers-server';
import {id,fail,audit} from './security.js';
export type ProviderRole='vision'|'image';
export type ProviderRouting={revision:string;vision:string[];image:string[];asyncImageOnly?:boolean};
export const routingSchema=z.object({revision:z.string().min(1).max(100),asyncImageOnly:z.boolean().optional(),vision:z.array(z.guid()).max(10),image:z.array(z.guid()).max(10)}).strict().superRefine((v,c)=>{for(const role of ['vision','image'] as const)if(new Set(v[role]).size!==v[role].length)c.addIssue({code:'custom',message:'Duplicate provider version',path:[role]});});
export function providerKind(config:any):'vision'|'image'|'combined'{return config.kind??(config.visionModel&&config.imageModel?'combined':config.visionModel?'vision':'image');}
export function supportsRole(p:any,role:ProviderRole){return !!p&&p.status==='published'&&(providerKind(p.config)==='combined'||providerKind(p.config)===role)&&!!p.config[role==='vision'?'visionModel':'imageModel']&&p.config.capabilities?.includes(role==='vision'?'vision':'image-edit');}
export async function routing(c:any=pool):Promise<ProviderRouting>{const stored=(await c.query("SELECT config FROM runtime_settings WHERE key='provider-routing'")).rows[0];if(stored)return routingSchema.parse(stored.config);const p=(await c.query("SELECT p.* FROM active_provider a JOIN providers p ON p.id=a.provider_version_id WHERE p.status='published'")).rows[0];return {revision:'legacy:'+ (p?.id??'empty'),vision:supportsRole(p,'vision')?[p.id]:[],image:supportsRole(p,'image')?[p.id]:[]};}
export async function lockRouting(c:any){await c.query("SELECT pg_advisory_xact_lock(hashtextextended(current_schema()||':provider-routing',0))");}
export async function saveRouting(c:any,next:ProviderRouting,actor:string,reason:string){
 await lockRouting(c);
 const current=await routing(c);
 if(current.revision!==next.revision)fail('ROUTING_REVISION_CONFLICT',409,'配置已更新，请刷新后重试');
 const strict=next.asyncImageOnly??current.asyncImageOnly;
 const ids=[...new Set([...next.vision,...next.image])];
 const providers=ids.length?(await c.query('SELECT * FROM providers WHERE id=ANY($1::uuid[]) FOR SHARE',[ids])).rows:[];
 for(const role of ['vision','image'] as const)for(const pid of next[role]){
  const provider=providers.find((p:any)=>p.id===pid);
  if(!supportsRole(provider,role))fail('INVALID_PROVIDER_ROUTING',409,'模型未发布或不支持此用途');
  if(role==='image'&&strict&&!isAsyncImageProvider(provider.config))fail('ASYNC_IMAGE_CHANNEL_REQUIRED',409,'仅异步模式要求所有生图渠道支持任务查询，请先移出同步渠道');
 }
 const saved={...next,...(strict===undefined?{}:{asyncImageOnly:strict}),revision:id()};
 await c.query("INSERT INTO runtime_settings(key,config) VALUES('provider-routing',$1) ON CONFLICT(key) DO UPDATE SET config=excluded.config,updated_at=now()",[saved]);
 await audit(c,actor,'providers.manage','provider-routing','routing-update',reason);
 return saved;
}
export async function registerProvider(c:any,p:any,actor:string,reason:string,activate=false){
 await lockRouting(c);
 const current=await routing(c),next={...current,vision:[...current.vision],image:[...current.image]};
 for(const role of ['vision','image'] as const){
  if(!supportsRole(p,role))continue;
  if(role==='image'){
   const asyncProvider=isAsyncImageProvider(p.config);
   if(!next.image.length&&next.asyncImageOnly===undefined&&asyncProvider)next.asyncImageOnly=true;
   if(next.asyncImageOnly&&!asyncProvider){
    if(activate)fail('ASYNC_IMAGE_CHANNEL_REQUIRED',409,'仅异步模式中只能启用支持查单的生图渠道');
    continue;
   }
  }
  next[role]=activate?[p.id,...next[role].filter(x=>x!==p.id)]:next[role].includes(p.id)?next[role]:[...next[role],p.id];
  if(next[role].length>10)fail('PROVIDER_ROUTING_FULL',409,'每组最多配置十个模型');
 }
 return saveRouting(c,next,actor,reason);
}
export function definitiveImageRejection(error:any){
 const status=Number(error?.diagnostic?.httpStatus);
 return error?.code==='PROVIDER_HTTP_ERROR'&&status>=400&&status<500&&status!==408&&status!==409;
}
/** Allow a new paid POST only after an unsent request or a definitive failure. */
export function mayFallback(role:ProviderRole,error:any,signal?:AbortSignal){
 if(signal?.aborted||error?.networkCode==='REQUEST_ABORTED')return false;
 const code=String(error?.code??error?.message??'');
 if(error?.diagnostic?.stage==='output_download'||code==='PROVIDER_OUTPUT_EGRESS_DENIED'||code==='EGRESS_DENIED')return false;
 const unsent=error?.diagnostic?.dispatch==='not_sent'&&error?.diagnostic?.operationDispatch!=='sent';
 if(['ERR_TLS_CERT_ALTNAME_INVALID','CERT_HAS_EXPIRED','UNABLE_TO_VERIFY_LEAF_SIGNATURE','DEPTH_ZERO_SELF_SIGNED_CERT'].includes(error?.networkCode))return unsent;
 if(role==='image'&&(error?.diagnostic?.brInputRejected||['PROVIDER_INPUT_REJECTED','PROVIDER_ASYNC_CANCELLED'].includes(code)))return false;
 if(code==='PROVIDER_EGRESS_DENIED'||role==='image'&&code==='IMAGE_MODEL_SETTING_UNSUPPORTED')return unsent;
 if(role==='image'&&code==='PROVIDER_ASYNC_FAILED')return true;
 const retryable=['PROVIDER_TIMEOUT','PROVIDER_UNCERTAIN','PROVIDER_HTTP_ERROR','PROVIDER_INVALID_JSON','PROVIDER_INVALID_RESPONSE','PROVIDER_SCHEMA_MISMATCH','PROVIDER_INVALID_IMAGE','PROVIDER_ASPECT_MISMATCH'];
 if(!retryable.includes(code))return false;
 if(role==='vision'||unsent)return true;
 return definitiveImageRejection(error)||code==='PROVIDER_INVALID_IMAGE'||code==='PROVIDER_ASPECT_MISMATCH';
}
/** A malformed response after image dispatch cannot prove whether generation completed. */
export function normalizeProviderFailure(role:ProviderRole,error:any){const code=String(error?.code??'');if(role!=='image'||!['PROVIDER_INVALID_JSON','PROVIDER_INVALID_RESPONSE','PROVIDER_SCHEMA_MISMATCH'].includes(code)||error.diagnostic?.stage==='output_download'||error.diagnostic?.dispatch==='not_sent'&&error.diagnostic?.operationDispatch!=='sent')return error;return Object.assign(new Error('PROVIDER_UNCERTAIN'),{code:'PROVIDER_UNCERTAIN',diagnostic:{...error.diagnostic,stage:'image_request',operationDispatch:'sent',responseFailureCode:code,...(['envelope','content','image_response'].includes(error.diagnostic?.stage)?{responseFailureStage:error.diagnostic.stage}:{})}});}
type Candidate={id:string;model:string;services:any;capabilities?:string[]};
type RoutingEvent={role:ProviderRole;providerId:string;model:string;event:'attempt'|'fallback'|'completed'|'skipped'};
export type ProviderAdmission={signal?:AbortSignal;waitForProbe?:boolean};
type Dispatch=<T>(id:string,role:ProviderRole,call:()=>Promise<T>,admission?:ProviderAdmission)=>Promise<T>;
export function fallbackServices(
 candidates:Record<ProviderRole,Candidate[]>,signal:AbortSignal,
 onEvent:(event:RoutingEvent)=>Promise<void>=async()=>{},
 dispatch:Dispatch=(_id,_role,call)=>call()
):any{
 const call=(role:ProviderRole,method:'vision'|'edit')=>async(request:any)=>{
  const list=candidates[role].filter(p=>!request.regionMask||p.capabilities?.includes('image-edit-mask-region-v1'));
  const admissionSignal=request.signal?AbortSignal.any([signal,request.signal]):signal;
  let last:any,skipped:string|undefined;
  let probing:Candidate|undefined;
  const event=(p:Candidate,type:RoutingEvent['event'])=>onEvent({role,providerId:p.id,model:p.model,event:type});
  const invoke=(p:Candidate,waitForProbe=false)=>dispatch(p.id,role,async()=>{
   if(admissionSignal.aborted)throw new Error('CANCELLED');
   await event(p,'attempt');
   return p.services[method](request);
  },{signal:admissionSignal,waitForProbe});
  for(const p of list){
   if(admissionSignal.aborted)throw new Error('CANCELLED');
   let result;
   try{
    result=await invoke(p);
   }catch(caught){
    const error=normalizeProviderFailure(role,caught);
    if(error?.code==='PROVIDER_CHANNEL_COOLDOWN'||error?.code==='PROVIDER_CHANNEL_PAUSED'){
     if(error.probeInProgress)probing??=p;
     skipped=error.code;
     await event(p,'skipped');
     continue;
    }
    last=error;
    if(!mayFallback(role,error,admissionSignal)||p===list.at(-1)&&!probing)throw error;
    await event(p,'fallback');
    continue;
   }
   await event(p,'completed');
   return result;
  }
  if(probing){
   let result;
   try{result=await invoke(probing,true);}
   catch(error:any){
    if(last&&['PROVIDER_CHANNEL_COOLDOWN','PROVIDER_CHANNEL_PAUSED'].includes(error?.code))throw last;
    throw normalizeProviderFailure(role,error);
   }
   await event(probing,'completed');
   return result;
  }
  if(last)throw last;
  const code=skipped??'PROVIDER_UNAVAILABLE';
  throw Object.assign(new Error(code),{code});
 };
 return {vision:call('vision','vision'),edit:call('image','edit')};
}

/** Preserve immutable provider secrets for already-pinned quotes; only future routing changes. */
export async function archiveProvider(c:any,pid:string,actor:string,reason:string){
 await lockRouting(c);
 const p=(await c.query('SELECT * FROM providers WHERE id=$1 FOR UPDATE',[pid])).rows[0];
 if(!p)fail('NOT_FOUND',404);
 if(p.status==='archived')return {deleted:true};
 const current=await routing(c);
 await saveRouting(c,{...current,vision:current.vision.filter(id=>id!==pid),image:current.image.filter(id=>id!==pid)},actor,reason);
 // Resolve legacy singleton before archiving so it cannot revive through fallback routing.
 await c.query('DELETE FROM active_provider WHERE provider_version_id=$1',[pid]);
 await c.query("UPDATE providers SET status='archived' WHERE id=$1",[pid]);
 await audit(c,actor,'providers.manage',pid,'delete',reason);
 return {deleted:true};
}
