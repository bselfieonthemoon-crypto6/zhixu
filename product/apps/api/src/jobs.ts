import {referenceOrigin,temporaryReference,releaseReferences} from './provider-references.js';
import {imageTransport,outputSizeForModel,validateOutputImage} from '@zhixu/providers-server';
import {jobActions,jobItemActions,loadLookbookMaster,retryClaimSql} from './job-actions.js';
import {currentToolNames,getToolVisibility} from './tool-catalog.js';
import {publishOutput} from './gallery.js';
import {clearQueuedInputs,loadQueuedInputs} from './durable-queue.js';
import {withProviderHealth} from './provider-health.js';
import {asyncDeadlineSeconds,asyncItemJoin,generationView,createAsyncIntent,executeAsyncImage} from './async-images.js';
import {fallbackServices,type ProviderRole} from './provider-routing.js';
import {qaProviderTrace} from './qa-provider-trace.js';
import type {PostGenerationAnalysis,WorkflowServices} from '@zhixu/workflows-server';
import {workerCanMutate,terminalJobStates,terminalItemStates,refreshJobStatusLocked,safeFailureCode,resolutionEligibility} from './worker-state.js';
import {LIBRARY_POLICY_VERSION,reviewEvidence,heldUnits,deliveryView,deadlineDisposition,DELIVERY_POLICY_VERSION,hasDeliveryEvidence} from './delivery.js';
import {guardSupplierBudget,attemptEstimate} from './budget.js';
import {metadataOnly} from './input-policy.js';
import {pool,tx,type DB} from '@zhixu/db';import {executeWorkflow,validateAndPlan} from '@zhixu/workflows-server';import {decrypt,services,providerWatchdogMs,isAsyncImageProvider} from '@zhixu/providers-server';import {hash,id,fail,ledger,audit} from './security.js';
export const policy={memoryWindowSeconds:600,uncertainHoldSeconds:86400,chargeBasis:'delivered_item' as const,billingPolicyVersion:DELIVERY_POLICY_VERSION,completedTransferAtDeadline:'settle' as const,ambiguousTransferAtDeadline:'manual_review' as const,neverSentAtDeadline:'release' as const};
export type Image={bytes:Uint8Array;mime:string};
let recognitionSink:((job:string,recognition:Recognition)=>void)|undefined;
export function setRecognitionSink(sink:typeof recognitionSink){recognitionSink=sink;}
export type Recognition={sha256:string;analysis:string};
type Arena={inputs:Map<string,Image>;outputs:Map<string,Image&{nonce:string}>;recognition?:Recognition;expires:number;bytes:number};
const executionControllers=new Map<string,{owner:string;controller:AbortController;enrichments:Map<string,PostGenerationAnalysis>}>();
export function beginExecution(job:string,owner:string){if(executionControllers.has(job))throw new Error("EXECUTION_ALREADY_ACTIVE");const controller=new AbortController();executionControllers.set(job,{owner,controller,enrichments:new Map()});return controller;}
export function finishExecution(job:string,owner:string,controller:AbortController){const current=executionControllers.get(job);if(current?.owner===owner&&current.controller===controller)executionControllers.delete(job);}
export function abortExecution(job:string,owner:string|null){const current=executionControllers.get(job);if(owner&&current?.owner===owner)current.controller.abort();}
function memoryMiB(name:string,fallback:number,max:number){const n=Number(process.env[name]??fallback);if(!Number.isInteger(n)||n<12||n>max)throw new Error('Invalid '+name);return n*1024*1024;}
const totalMemoryLimit=memoryMiB('TRANSIENT_TOTAL_MIB',256,65536),jobMemoryLimit=memoryMiB('TRANSIENT_JOB_MIB',96,2048);if(jobMemoryLimit>totalMemoryLimit)throw new Error('Transient job limit exceeds node limit');
export const arena=new Map<string,Arena>();let totalBytes=0;export function put(job:string,key:string,image:Image,output=false,nonce=''){let a=arena.get(job);if(!a){a={inputs:new Map(),outputs:new Map(),expires:Date.now()+600000,bytes:0};arena.set(job,a);}const map=output?a.outputs:a.inputs;if(map.has(key))return;if(totalBytes+image.bytes.length>totalMemoryLimit||a.bytes+image.bytes.length>jobMemoryLimit)fail('MEMORY_CAPACITY',503);if(output)a.outputs.set(key,{...image,nonce});else a.inputs.set(key,image);a.bytes+=image.bytes.length;totalBytes+=image.bytes.length;a.expires=Date.now()+600000;}
export function transientUsage(){let inputBytes=0;for(const a of arena.values())for(const image of a.inputs.values())inputBytes+=image.bytes.length;return {totalBytes,inputBytes,outputBytes:totalBytes-inputBytes,totalLimit:totalMemoryLimit,jobLimit:jobMemoryLimit};}
export const MAX_RECOGNITION_CHARS=2048;
export function putRecognition(job:string,recognition:Recognition){const a=arena.get(job);if(!a)fail('INPUTS_UNAVAILABLE',409);if(!/^[a-f0-9]{64}$/.test(recognition.sha256)||!recognition.analysis.trim()||recognition.analysis.length>MAX_RECOGNITION_CHARS||/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/.test(recognition.analysis))fail('INVALID_RECOGNITION',400);a.recognition={...recognition};a.expires=Date.now()+600000;}
export function removeInput(job:string,key:string){const a=arena.get(job),image=a?.inputs.get(key);if(a&&image){a.inputs.delete(key);a.bytes-=image.bytes.length;totalBytes-=image.bytes.length;}}
export function clearInputs(job:string){const a=arena.get(job);if(a){for(const image of a.inputs.values()){a.bytes-=image.bytes.length;totalBytes-=image.bytes.length;}a.inputs.clear();}}
export function drop(job:string){const a=arena.get(job);if(a){totalBytes-=a.bytes;arena.delete(job);}}
async function actionCatalog(){
 const [visible,price]=await Promise.all([getToolVisibility(),pool.query("SELECT rules FROM prices WHERE status='published' ORDER BY published_at DESC LIMIT 1")]);
 return {visible,rules:price.rows[0]?.rules??[]};
}
const jobItemSelect=(user?:string)=>`SELECT i.*,a.started_at,ao.*,q.price_id,q.maximum_units,q.delivery_policy_version,q.plan#>>'{spec,mode}' AS source_mode,
 ${retryClaimSql},(SELECT reason FROM ledger l WHERE l.user_id=parent.user_id AND l.job_id=parent.id AND l.business_key IN ('settle:'||i.id,'release:'||i.id) ORDER BY l.created_at DESC,l.id DESC LIMIT 1) AS billing_reason,${user?'':reviewEvidence+','}CASE
 WHEN i.gallery_purged_at IS NOT NULL THEN 'purged'
 WHEN i.kind='image' AND g.trashed THEN 'trashed'
 WHEN i.kind='image' AND g.item_id IS NOT NULL THEN 'active' END AS gallery_state
 FROM job_items i JOIN jobs parent ON parent.id=i.job_id LEFT JOIN quotes q ON q.id=parent.quote_id LEFT JOIN generated_outputs g ON g.item_id=i.id `;
const quotedItemOrder="(SELECT ord FROM jsonb_array_elements(q.plan->'items') WITH ORDINALITY AS entry(value,ord) WHERE entry.value->>'key'=i.item_key LIMIT 1),i.id";
export async function jobView(job:string,user?:string){const j=(await pool.query('SELECT * FROM jobs WHERE id=$1'+(user?' AND user_id=$2':''),user?[job,user]:[job])).rows[0];if(!j)fail('NOT_FOUND',404);const rows=(await pool.query(jobItemSelect(user)+asyncItemJoin+" LEFT JOIN (SELECT item_id,min(dispatch_at) AS started_at FROM attempts WHERE job_id=$1 AND status='intent' GROUP BY item_id) a ON a.item_id=i.id WHERE i.job_id=$1 ORDER BY "+quotedItemOrder,[job])).rows;return {...formatJob(j,rows,await currentToolNames(),await actionCatalog(),user),...(j.status==='queued'?{queue:(await (await import('./queue-capacity.js')).queueViews([j])).get(j.id)}:{})};}
export async function jobViews(jobs:any[],user?:string){if(!jobs.length)return [];const items=(await pool.query(jobItemSelect(user)+asyncItemJoin+" LEFT JOIN (SELECT item_id,min(dispatch_at) AS started_at FROM attempts WHERE job_id=ANY($1::uuid[]) AND status='intent' GROUP BY item_id) a ON a.item_id=i.id WHERE i.job_id=ANY($1::uuid[]) ORDER BY i.job_id,"+quotedItemOrder,[jobs.map(j=>j.id)])).rows;const byJob=new Map<string,any[]>();for(const item of items){const rows=byJob.get(item.job_id)??[];rows.push(item);byJob.set(item.job_id,rows);}const queues=await (await import('./queue-capacity.js')).queueViews(jobs);const [names,catalog]=await Promise.all([currentToolNames(),actionCatalog()]);return jobs.map(j=>({...formatJob(j,byJob.get(j.id)??[],names,catalog,user),...(queues.has(j.id)?{queue:queues.get(j.id)}:{})}));}
function formatJob(j:any,rows:any[],toolNames:Record<string,string>,catalog:Awaited<ReturnType<typeof actionCatalog>>,user?:string){const pricing={visible:catalog.visible.has(j.tool_id),rules:catalog.rules,mode:rows[0]?.source_mode};return {...jobActions(j,rows,pricing),...(rows[0]?.price_id?{billing:{priceVersionId:rows[0].price_id,deliveryPolicyVersion:rows[0].delivery_policy_version,maximumUnits:rows[0].maximum_units}}:{}),id:j.id,workInstanceId:j.work_instance_id,toolId:j.tool_id,toolName:toolNames[j.tool_id],operation:j.operation,status:j.status,cancelRequested:!!j.cancel_requested,createdAt:j.created_at.toISOString(),revision:j.revision,...(j.safe_error_code?{safeError:{code:j.safe_error_code,message:j.safe_error_code==='INPUT_REUPLOAD_REQUIRED'?'临时上传或排队已过期，预占积分已释放，请重新提交本地图片':j.safe_error_stage==='workflow_validation'?'工作流验证未完成，预留积分已释放':j.status==='reconciliation_required'?'执行状态需要核对，请勿重复提交':'任务未完成，请查看各项状态'}}:{}),items:rows.map(i=>({...jobItemActions(j,i,pricing),...(i.billing_reason?{billingReason:i.billing_reason}:{}),id:i.id,key:i.item_key,label:i.label,kind:i.kind,status:i.state,...(i.gallery_state?{galleryState:i.gallery_state}:{}),...(i.started_at?{startedAt:i.started_at.toISOString()}:{}),...(generationView(i)?{generation:generationView(i)}:{}),quotedUnits:i.quoted_units,settledUnits:i.settled_units,releasedUnits:i.released_units,heldUnits:heldUnits(i),delivery:deliveryView(i),...(!user?{resolutionEligibility:resolutionEligibility(j,i)}:{}),...(i.output_digest&&!i.gallery_purged_at?{output:{sha256:i.output_digest,bytes:i.output_bytes,mime:i.output_mime,...(i.output_expires?{expiresAt:i.output_expires.toISOString()}:{storage:'account'})}}:{}),...(i.safe_error?{safeError:i.safe_error}:{}),...(i.metadata?{metadata:i.metadata}:{})}))};}
export async function release(c:any,j:any,i:any,reason:string,allowDelivered=false){if(i.state==='settled'||BigInt(i.settled_units)>0n)return;if(!allowDelivered&&(i.delivery_started_at||i.transfer_complete||i.delivery_completed_at||i.state==='delivery_review'))fail('DELIVERY_REVIEW_REQUIRED',409,'已开始交付的结果须核对后处理');const n=BigInt(i.quoted_units)-BigInt(i.settled_units)-BigInt(i.released_units);if(n>0n){await ledger(c,j.user_id,n,-n,'release','release:'+i.id,reason,undefined,j.id);}if(i.state!=='settled')await c.query("UPDATE job_items SET released_units=quoted_units-settled_units,state='released' WHERE id=$1",[i.id]);}
export async function refreshStatus(job:string,connection?:DB){return tx(async c=>{const current=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[job])).rows[0];if(current)return refreshJobStatusLocked(c,current);},connection);}
export function workflowCallbacks(job:string,owner:string){
 const lock=async(c:any,key:string)=>{const j=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[job])).rows[0];const item=(await c.query('SELECT * FROM job_items WHERE job_id=$1 AND item_key=$2 FOR UPDATE',[job,key])).rows[0];return{j,item};};
 return{
 onPostGenerationAnalysis:async(target:PostGenerationAnalysis,metadata:Record<string,unknown>)=>{
  const active=enrichmentExecution(job,owner,target);if(!active)return;
  await tx(async c=>{const{j,item}=await lock(c,target.itemKey);if(!enrichmentRow(j,item,owner,target))return;
   const clean:any=safeMetadata(metadata);if(!clean?.analysis||!['recognized','fallback'].includes(clean.analysis.source)||!['completed','fallback'].includes(clean.enrichment?.status)||clean.enrichment.sha256!==target.sha256)return;
   await c.query('UPDATE job_items SET metadata=$2 WHERE id=$1',[item.id,{...item.metadata,...clean}]);await c.query('UPDATE jobs SET revision=revision+1 WHERE id=$1',[job]);
  });if(executionControllers.get(job)===active)active.enrichments.delete(target.itemKey);
 },
 onItemMetadata:async(key:string,metadata:Record<string,unknown>)=>tx(async c=>{const{j,item}=await lock(c,key);if(!j||!item||!workerCanMutate(j,owner)||!['pending','running'].includes(item.state)||BigInt(item.released_units)>0n||BigInt(item.settled_units)>0n)return;const clean=safeMetadata(metadata);if(clean)await c.query("UPDATE job_items SET metadata=coalesce(metadata,'{}'::jsonb)||$2::jsonb WHERE id=$1",[item.id,clean]);}),
 onItemStart:async(key:string)=>tx(async c=>{const{j,item}=await lock(c,key);if(!j||!item||!workerCanMutate(j,owner)||item.state!=='pending'||BigInt(item.released_units)>0n||BigInt(item.settled_units)>0n)throw new Error('ITEM_NOT_ACTIVE');await c.query("UPDATE job_items SET state='running',hold_deadline=now()+interval '24 hours' WHERE id=$1",[item.id]);await c.query("INSERT INTO attempts(id,job_id,item_id,status,dispatch_at) VALUES($1,$2,$3,'intent',now())",[id(),job,item.id]);}),
 onItemComplete:async(key:string,result:any)=>{
  const kind=(await pool.query('SELECT kind FROM job_items WHERE job_id=$1 AND item_key=$2',[job,key])).rows[0]?.kind;if(kind==='image')await validateOutputImage(result.bytes,result.mime);
  await tx(async c=>{
   const {j,item}=await lock(c,key);
   if(!j||!item||terminalJobStates.has(j.status)||item.state!=='running'||BigInt(item.released_units)>0n||BigInt(item.settled_units)>0n)return;
   const deadline=(await c.query("SELECT deadline_at FROM async_image_operations WHERE item_id=$1 AND status NOT IN ('failed','consumed','cancelled','expired') ORDER BY submitted_at DESC LIMIT 1",[item.id])).rows[0];
   if(deadline&&new Date(deadline.deadline_at)<=new Date()){
    await release(c,j,item,'异步结果超过交付期限，释放预留');
    await c.query("UPDATE job_items SET safe_error='PROVIDER_ASYNC_DEADLINE' WHERE id=$1",[item.id]);
    await refreshJobStatusLocked(c,j);
    return;
   }
   if(!workerCanMutate(j,owner)){
    if(j.cancel_requested&&j.lease_owner===owner){
     const {rows:[publication]}=await c.query(`SELECT delivery_policy_version,
       EXISTS(SELECT 1 FROM generated_outputs WHERE item_id=$2) AS has_stored_output
       FROM quotes WHERE id=$1`,[j.quote_id,item.id]);
     if(publication?.delivery_policy_version===LIBRARY_POLICY_VERSION&&!hasDeliveryEvidence({...item,...publication})){
      await release(c,j,item,'用户取消后到达的结果未保存，释放预留');
      await c.query("UPDATE job_items SET safe_error='RESULT_DISCARDED_AFTER_CANCEL' WHERE id=$1",[item.id]);
     }else{
      await c.query("UPDATE job_items SET state='delivery_uncertain',safe_error='RESULT_DISCARDED_AFTER_CANCEL' WHERE id=$1",[item.id]);
     }
     await refreshJobStatusLocked(c,j);
    }
    return;
   }
   await publishOutput(c,j,item,result,safeMetadata(result.metadata));
   await refreshJobStatusLocked(c,j);
   if(j.tool_id==='elements'&&j.operation==='generate'&&result.metadata?.enrichment?.status==='pending'&&result.metadata.enrichment.sha256===hash(result.bytes)){
    const active=executionControllers.get(job);
    if(active?.owner===owner)active.enrichments.set(key,{itemKey:key,sha256:hash(result.bytes)});
   }
  });
 },
 onItemFailed:async(key:string,error:any)=>tx(async c=>{const{j,item}=await lock(c,key);if(!j||!item||terminalJobStates.has(j.status)||terminalItemStates.has(item.state)||BigInt(item.released_units)>0n||BigInt(item.settled_units)>0n)return;
  // Unstarted plans may be released after a batch stop; a live swatch can
  // continue independent slots. Stale callbacks never alter an admin resolution.
  const sameLease=j.lease_owner===owner&&!!j.lease_until&&new Date(j.lease_until)>new Date();
  if(!sameLease||!['pending','running'].includes(item.state))return;
  const asyncOp=(await c.query("SELECT * FROM async_image_operations WHERE item_id=$1 ORDER BY submitted_at DESC LIMIT 1",[item.id])).rows[0];
  if(!j.cancel_requested&&asyncOp?.status==='completed'&&asyncOp.recovery_mode==='requires_inputs'
    &&['PATTERN_REPEAT_DISCONTINUITY','TEXTILE_OUTPUT_TOO_LARGE'].includes(error.code)){
   await release(c,j,item,'生成图片未通过交付校验，释放预留');
   await c.query('UPDATE job_items SET safe_error=$2 WHERE id=$1',[item.id,error.code]);
   await c.query("UPDATE async_image_operations SET status='consumed',output_url_cipher=NULL WHERE id=$1",[asyncOp.id]);
   await refreshJobStatusLocked(c,j);
   return;
  }
  if(asyncOp){if(j.cancel_requested)error={...error,code:'PROVIDER_ASYNC_CANCELLED'};if(['PROVIDER_ASYNC_FAILED','PROVIDER_INPUT_REJECTED','PROVIDER_OUTPUT_EXPIRED','PROVIDER_ASYNC_DEADLINE','PROVIDER_ASYNC_CANCELLED'].includes(error.code)){await release(c,j,item,'异步生成失败、取消或交付超时，释放预留');await c.query('UPDATE job_items SET safe_error=$2 WHERE id=$1',[item.id,error.code]);await c.query("UPDATE async_image_operations SET status=$2,output_url_cipher=NULL WHERE id=$1",[asyncOp.id,error.code==='PROVIDER_ASYNC_CANCELLED'?'cancelled':error.code==='PROVIDER_ASYNC_DEADLINE'?'expired':'failed']);await refreshJobStatusLocked(c,j);return;}if(!['failed','expired','cancelled','consumed'].includes(asyncOp.status))return;}
  const outputFailure=error.diagnostic?.stage==='output_download'&&error.diagnostic?.operationDispatch==='sent';const uncertainHttp=error.code==='PROVIDER_HTTP_ERROR'&&([408,409].includes(error.diagnostic?.httpStatus)||error.diagnostic?.httpStatus>=500);
  if(outputFailure&&item.delivery_evidence_version==='transport-v2'&&!item.output_digest&&!item.output_bytes&&!item.output_mime&&!item.output_expires&&!item.nonce_hash&&!item.delivery_started_at&&!item.transfer_complete&&!item.delivery_completed_at&&!item.acknowledged_at){await release(c,j,item,'供应商图片取回失败，释放预留');const diagnostic=transportDiagnostic(error);await c.query('UPDATE job_items SET safe_error=$2,metadata=$3 WHERE id=$1',[item.id,'PROVIDER_OUTPUT_DOWNLOAD_FAILED',safeMetadata({...item.metadata,providerDiagnostic:{...item.metadata?.providerDiagnostic,...diagnostic,stage:'output_download',operationDispatch:'sent',...(error.diagnostic?.httpStatus?{httpStatus:error.diagnostic.httpStatus}:{})}})]);}
  else if((['PROVIDER_TIMEOUT','PROVIDER_UNCERTAIN'].includes(error.code)||uncertainHttp||outputFailure)&&(outputFailure||error.diagnostic?.dispatch!=='not_sent')&&item.state==='running'){await c.query("UPDATE job_items SET state='delivery_uncertain',safe_error=$2 WHERE id=$1",[item.id,safeFailureCode(error)]);const diagnostic=transportDiagnostic(error);if(uncertainHttp||diagnostic)await c.query('UPDATE job_items SET metadata=$2 WHERE id=$1',[item.id,safeMetadata({...item.metadata,providerDiagnostic:{...item.metadata?.providerDiagnostic,...(uncertainHttp?{httpStatus:error.diagnostic.httpStatus}:{}),...diagnostic}})]);}
  else{
   await release(c,j,item,'生成失败，释放预留');
   const diagnosticCodes=['PROVIDER_SCHEMA_MISMATCH','PROVIDER_HTTP_ERROR','PROVIDER_INVALID_JSON','PROVIDER_INVALID_RESPONSE','PROVIDER_ASPECT_MISMATCH','PROVIDER_INVALID_IMAGE','PROVIDER_OUTPUT_EGRESS_DENIED','PROVIDER_MASK_INVALID'];
   const diagnostic=error.diagnostic?.phase==='reference_upload'&&error.diagnostic?.operationDispatch==='not_sent'
    ? {phase:'reference_upload',stage:'image_request',operationDispatch:'not_sent',dispatch:'not_sent',...(Number.isInteger(error.diagnostic.httpStatus)?{httpStatus:error.diagnostic.httpStatus}:{})}
    : diagnosticCodes.includes(error.code)?error.diagnostic:undefined;
   const metadata=diagnostic?{...item.metadata,providerDiagnostic:{
    ...(item.metadata?.providerDiagnostic?.imageSamplingCompatibility?{imageSamplingCompatibility:item.metadata.providerDiagnostic.imageSamplingCompatibility}:{}),
    ...(item.metadata?.providerDiagnostic?.regionMask?{regionMask:item.metadata.providerDiagnostic.regionMask}:{}),
    ...diagnostic,
   }}:item.metadata;
   await c.query('UPDATE job_items SET safe_error=$2,metadata=$3 WHERE id=$1',[item.id,safeFailureCode(error),safeMetadata(metadata)]);
  }
  await refreshJobStatusLocked(c,j);
 })};
}
/** Optional enrichment has its own fence; it never changes image delivery or ledger state. */
function enrichmentExecution(job:string,owner:string,target:PostGenerationAnalysis){
 const active=executionControllers.get(job);return active?.owner===owner&&active.enrichments.get(target.itemKey)?.sha256===target.sha256?active:undefined;
}
function enrichmentRow(j:any,item:any,owner:string,target:PostGenerationAnalysis){return j?.tool_id==='elements'&&j.operation==='generate'&&j.lease_owner===owner&&new Date(j.lease_until).getTime()>Date.now()&&['running','delivering','succeeded'].includes(j.status)&&item?.kind==='image'&&['available','settled'].includes(item.state)&&BigInt(item.released_units)===0n&&item.output_digest===target.sha256&&item.item_key===target.itemKey;}
export async function renewExecutionLease(job:string,owner:string){
 const active=executionControllers.get(job);if(active?.owner!==owner||active.controller.signal.aborted)return false;
 return tx(async c=>{const j=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[job])).rows[0];let allowed=workerCanMutate(j,owner);
  if(!allowed&&active.enrichments.size&&!j?.cancel_requested){
   const items=(await c.query('SELECT * FROM job_items WHERE job_id=$1 AND item_key=ANY($2::text[])',[job,[...active.enrichments.keys()]])).rows;
   allowed=items.some(item=>{const target=active.enrichments.get(item.item_key);return target&&enrichmentRow(j,item,owner,target);});
  }
  if(!allowed)return false;await c.query("UPDATE jobs SET lease_until=now()+interval '90 seconds' WHERE id=$1 AND lease_owner=$2",[job,owner]);return true;
 });
}
export async function cancelElementsEnrichment(c:any,j:any){
 if(j.tool_id!=='elements'||j.operation!=='generate'||!j.lease_owner||new Date(j.lease_until).getTime()<=Date.now())return false;
 const item=(await c.query("SELECT * FROM job_items WHERE job_id=$1 AND kind='image' AND state IN ('available','settled') FOR UPDATE",[j.id])).rows.find((i:any)=>i.output_digest&&i.metadata?.enrichment?.status==='pending'&&i.metadata.enrichment.sha256===i.output_digest);
 if(!item||!['delivering','succeeded'].includes(j.status))return false;
 await c.query('UPDATE jobs SET cancel_requested=true,revision=revision+1 WHERE id=$1',[j.id]);return true;
}
export async function finishAbandonedElementsEnrichment(job:string,connection?:DB){return tx(async c=>{
 const j=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[job])).rows[0];if(!j||j.tool_id!=='elements'||j.operation!=='generate'||j.lease_owner&&new Date(j.lease_until).getTime()>Date.now())return;
 const items=(await c.query("SELECT * FROM job_items WHERE job_id=$1 AND state IN ('available','settled') FOR UPDATE",[job])).rows;let changed=false;
 for(const item of items){if(item.metadata?.enrichment?.status!=='pending'||item.metadata.enrichment.sha256!==item.output_digest)continue;await c.query('UPDATE job_items SET metadata=$2 WHERE id=$1',[item.id,{...item.metadata,analysis:{suggestions:[],source:'fallback'},enrichment:{status:'fallback',sha256:item.output_digest}}]);changed=true;}
 if(changed)await c.query('UPDATE jobs SET revision=revision+1 WHERE id=$1',[job]);
},connection);}
const unsupportedAsyncUntil=new Map<string,number>();
function brSyncOnly(providerId:string,hasRefs:boolean){
 const key=providerId+(hasRefs?':edit':':generate'),until=unsupportedAsyncUntil.get(key);
 if(until && until>Date.now())return true;
 unsupportedAsyncUntil.delete(key);
 return false;
}
export function guardedWorkflowServices(job:string,owner:string,controller:AbortController,rawServices:WorkflowServices,provider?:any,allowSync=false,forceSync=false):WorkflowServices{
 return Object.fromEntries(Object.entries(rawServices).map(([kind,fn])=>[kind,async(request:any)=>{
  if(controller.signal.aborted)throw new Error('CANCELLED');const target=request.postGenerationAnalysis as PostGenerationAnalysis|undefined;const attempt=id();const br=kind==='edit'&&provider&&imageTransport(provider.config)==='br-async';
  const hasRefs=request.parts?request.parts.some((p:any)=>p.image):request.images?.length>0;
  const useLocalSync=br&&allowSync&&(forceSync||request.regionMask||hasRefs&&!referenceOrigin()||brSyncOnly(provider.id,hasRefs));
  if(br&&!allowSync&&(hasRefs&&!referenceOrigin()||brSyncOnly(provider.id,hasRefs)))throw Object.assign(new Error('IMAGE_MODEL_SETTING_UNSUPPORTED'),{code:'IMAGE_MODEL_SETTING_UNSUPPORTED',diagnostic:{stage:'image_request',dispatch:'not_sent'}});
  const asynchronous=!useLocalSync&&kind==='edit'&&provider&&isAsyncImageProvider(provider.config);
  const providerCanvas=br&&provider.config.imageModel.startsWith('gpt-image-')?
   outputSizeForModel(provider.config,request.outputAspectRatio??'3:4',request.generationConfig?.imageConfig?.imageSize??'1K'):undefined;
  const deadlineAt=await tx(async c=>{
   const current=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[job])).rows[0];
   let item:any;
   if(target){const active=enrichmentExecution(job,owner,target);item=(await c.query('SELECT * FROM job_items WHERE job_id=$1 AND item_key=$2 FOR UPDATE',[job,target.itemKey])).rows[0];
    if(kind!=='vision'||!active||active.controller!==controller||controller.signal.aborted||current?.cancel_requested||!enrichmentRow(current,item,owner,target)||request.images?.length!==1||hash(request.images[0].bytes)!==target.sha256)throw new Error('ENRICHMENT_NOT_ACTIVE');
   }else{if(!workerCanMutate(current,owner))throw new Error('CANCELLED');item=request.itemKey?(await c.query("SELECT * FROM job_items WHERE job_id=$1 AND item_key=$2 AND (state='running' OR ($3='vision' AND state='pending'))",[job,request.itemKey,kind])).rows[0]:(await c.query("SELECT * FROM job_items WHERE job_id=$1 AND state IN ('running','pending') ORDER BY CASE WHEN state='running' THEN 0 ELSE 1 END,id LIMIT 1",[job])).rows[0];if(!item)throw new Error('NO_ACTIVE_ITEM');}
   const previousDeadline=kind==='edit'?(await c.query('SELECT min(deadline_at) AS at FROM async_image_operations WHERE item_id=$1',[item.id])).rows[0].at:null;
   if(previousDeadline&&new Date(previousDeadline).getTime()<=Date.now())throw Object.assign(new Error('PROVIDER_ASYNC_DEADLINE'),{code:'PROVIDER_ASYNC_DEADLINE'});
   const estimate=attemptEstimate();await guardSupplierBudget(c,1,estimate);const {executionLimits}=await import('./execution-settings.js');const limits=await executionLimits(c);
   const perJob=(await c.query('SELECT count(*) FROM attempts WHERE job_id=$1 AND estimated_cost_fen>0',[job])).rows[0];if(Number(perJob.count)>=limits.maxAttemptsPerJob)fail('SUPPLIER_BUDGET_EXCEEDED',503,'本任务服务商尝试次数已达配置上限');
   await c.query("UPDATE async_image_operations SET status='consumed',output_url_cipher=NULL WHERE item_id=$1 AND status='failed'",[item.id]);
   await c.query('INSERT INTO attempts(id,job_id,item_id,status,dispatch_at,estimated_cost_fen) VALUES($1,$2,$3,$4,now(),$5)',[attempt,job,item.id,kind+'_dispatched',estimate.toString()]);
   if(kind==='edit'){
    const geometry={...(request.resolvedMotherAspect?{resolvedMotherAspect:request.resolvedMotherAspect}:{}),
     ...(providerCanvas&&request.deliveryCanvas!=='local'?{expectedProviderCanvas:providerCanvas}:{})};
    await c.query("UPDATE job_items SET metadata=nullif((coalesce(metadata,'{}'::jsonb)-'expectedProviderCanvas'-'resolvedMotherAspect')||$2::jsonb,'{}'::jsonb) WHERE id=$1",[item.id,geometry]);
   }
   if(asynchronous)await createAsyncIntent(c,{attempt,job,item,provider,request});
   return previousDeadline;
  });
  // Internal authorization descriptor is never sent to the provider adapter.
  const {postGenerationAnalysis,validateResponse,itemKey,recoveryMode,resolvedMotherAspect,deliveryCanvas,...providerRequest}=request;
  try{const signals=[controller.signal];if(providerRequest.signal)signals.push(providerRequest.signal);
   if(deadlineAt)signals.push(AbortSignal.timeout(Math.max(1,new Date(deadlineAt).getTime()-Date.now())));
   const combinedSignal=AbortSignal.any(signals);
   const syncArgs={...providerRequest,signal:combinedSignal};
   if(useLocalSync&&hasRefs&&!request.regionMask&&referenceOrigin()){
    const images=request.parts?request.parts.filter((p:any)=>p.image).map((p:any)=>p.image):request.images;
    const expiry=new Date(deadlineAt??Date.now()+asyncDeadlineSeconds()*1000);
    syncArgs.brReferenceUrls=[];
    for(const image of images)syncArgs.brReferenceUrls.push(await temporaryReference(image,expiry,attempt));
   }
   const result=asynchronous?await executeAsyncImage(provider,attempt,providerRequest,combinedSignal,undefined,owner):await fn(syncArgs);if(validateResponse)await validateResponse(result);await pool.query("UPDATE attempts SET status='completed' WHERE id=$1",[attempt]);return providerCanvas?{...result,providerCanvas}:result;}
  catch(error:any){
   if(asynchronous&&br&&error.diagnostic?.asyncUnsupported){
    const key=provider.id+(hasRefs?':edit':':generate');
    const until=Date.now()+300000;unsupportedAsyncUntil.set(key,until);
    setTimeout(()=>{if(unsupportedAsyncUntil.get(key)===until)unsupportedAsyncUntil.delete(key);},300000).unref();
    error.diagnostic={...error.diagnostic,dispatch:'not_sent'};
   }
   if(asynchronous && error.diagnostic?.asyncUnsupported && br && allowSync && !controller.signal.aborted && !request.signal?.aborted){
   await pool.query("UPDATE attempts SET status='not_dispatched',estimated_cost_fen=0 WHERE id=$1",[attempt]);
   return guardedWorkflowServices(job,owner,controller,rawServices,provider,true,true).edit(request);
  }
  if(error.diagnostic?.dispatch==='not_sent'&&error.diagnostic?.operationDispatch!=='sent')await pool.query("UPDATE attempts SET status='not_dispatched',estimated_cost_fen=0 WHERE id=$1",[attempt]);else await pool.query("UPDATE attempts SET status='uncertain' WHERE id=$1",[attempt]);throw error;}
  finally{if(useLocalSync)releaseReferences(attempt);}
 }])) as WorkflowServices;
}
export function removeOutput(job:string,item:string){const a=arena.get(job),image=a?.outputs.get(item);if(a&&image){a.outputs.delete(item);a.bytes-=image.bytes.length;totalBytes-=image.bytes.length;}}
export async function failWorkflowRun(job:string,owner:string,code:string){await tx(async c=>{
 const current=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[job])).rows[0];if(!current||terminalJobStates.has(current.status)||current.lease_owner!==owner)return;
 const active=(await c.query("SELECT * FROM job_items WHERE job_id=$1 AND state IN ('pending','running') ORDER BY id FOR UPDATE",[job])).rows;let dispatched=false;
 for(const item of active){if((await c.query("SELECT 1 FROM async_image_operations WHERE item_id=$1 AND status NOT IN ('failed','expired','cancelled','consumed')",[item.id])).rowCount)continue;const sent=Number((await c.query("SELECT count(*) FROM attempts WHERE item_id=$1 AND (estimated_cost_fen>0 OR status IN ('vision_dispatched','edit_dispatched','completed','uncertain'))",[item.id])).rows[0].count)>0;dispatched ||= sent;if(sent)await c.query("UPDATE job_items SET state='delivery_uncertain',safe_error=$2 WHERE id=$1",[item.id,code]);else await release(c,current,item,'执行未完成，本项未请求服务商，释放预留');}
 await c.query('UPDATE jobs SET safe_error_code=$2,safe_error_stage=$3 WHERE id=$1',[job,code,dispatched?'provider_execution':'workflow_validation']);await refreshJobStatusLocked(c,current);
});}
// All reads and cleanup are fenced by the owner acquired after the queue transaction.
export async function run(job:string){
 let owner:string|undefined,controller:AbortController|undefined;
 let a=arena.get(job);let heartbeat:ReturnType<typeof setInterval>|undefined;
 try{
  const j=(await pool.query('SELECT j.*,q.plan,q.provider_id FROM jobs j JOIN quotes q ON q.id=j.quote_id WHERE j.id=$1',[job])).rows[0];
  if(!j?.lease_owner||!workerCanMutate(j,j.lease_owner))return;
  if(executionControllers.has(job))return;owner=j.lease_owner;
  if(j.durable_queue){
   const stored=await loadQueuedInputs(job);
   if(j.plan.spec.inputs.some((input:any)=>!stored.has(input.inputId)))throw new Error('INPUTS_UNAVAILABLE');
   for(const [key,image] of stored)put(job,key,image);
   if(j.queue_recognition&&stored.size)putRecognition(job,j.queue_recognition);
   a=arena.get(job);
  }
  if(!a&&j.plan.spec.inputs.length===0){a={inputs:new Map(),outputs:new Map(),expires:Date.now()+600000,bytes:0};arena.set(job,a);}
  if(!a)throw new Error('INPUTS_UNAVAILABLE');
  controller=beginExecution(job,owner!);
  const renew=async()=>{const renewed=await renewExecutionLease(job,owner!);if(!renewed)controller?.abort();else{a!.expires=Date.now()+600000;await pool.query("UPDATE job_items SET output_expires=now()+interval '10 minutes' WHERE job_id=$1 AND state='available'",[job]);}};
  let renewing=false;heartbeat=setInterval(()=>{if(renewing)return;renewing=true;void renew().catch(()=>controller?.abort()).finally(()=>{renewing=false;});},10000);heartbeat.unref();
  const snapshot=j.plan.providerRouting??{vision:[j.provider_id],image:[j.provider_id]};
  const providers=(await pool.query('SELECT * FROM providers WHERE id=ANY($1::uuid[])',[[...new Set([...snapshot.vision,...snapshot.image])]])).rows;
  for(const provider of providers){
   const pinned=snapshot.imageTransports?.[provider.id];
   if(pinned)provider.config={...provider.config,imageTransport:pinned};
   else if((!provider.config.imageTransport||provider.config.imageTransport==='auto')&&imageTransport(provider.config)==='br-async')
    provider.config={...provider.config,imageTransport:'openai-images'};
  }
  const candidates=Object.fromEntries((['vision','image'] as const).map(role=>[role,snapshot[role].map((pid:string)=>{const p=providers.find(p=>p.id===pid);if(!p)throw new Error('PROVIDER_UNAVAILABLE');return {id:p.id,model:p.config[role==='vision'?'visionModel':'imageModel'],capabilities:isAsyncImageProvider(p.config)&&(snapshot.asyncImageOnly||imageTransport(p.config)!=='br-async')?p.config.capabilities?.filter((cap:string)=>cap!=='image-edit-mask-region-v1'):p.config.capabilities,services:guardedWorkflowServices(job,owner!,controller!,services(p.config,decrypt(p.secret_cipher,p.id),qaProviderTrace(j.user_id,process.env,j.id)),p,!snapshot.asyncImageOnly)};})])) as Record<ProviderRole,any[]>;
  const guarded=fallbackServices(candidates,controller.signal,event=>audit(pool,j.user_id,'providers.execute',job,'provider-'+event.event,JSON.stringify(event)),withProviderHealth);
  const providerCapabilities=[...new Set(candidates.image.flatMap(p=>p.capabilities??[]))];
  const knitRef=j.plan.spec.toolId==='knit'?j.plan.spec.inputs.find((i:any)=>i.role==='refImage'):undefined;
  const cachedRecognition=a.recognition;
  const lookbookMaster=j.plan.lookbookMaster?await loadLookbookMaster(j.user_id,j.plan.lookbookMaster):undefined;
  await executeWorkflow(j.plan,a!.inputs,guarded as any,{...workflowCallbacks(job,owner!),onKnitPerception:(analysis:string)=>{if(knitRef&&typeof analysis==='string'&&analysis.trim()&&analysis.length<=MAX_RECOGNITION_CHARS&&!/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/.test(analysis)&&a?.inputs.has(knitRef.inputId)){const recognition={sha256:knitRef.sha256,analysis};putRecognition(job,recognition);recognitionSink?.(job,recognition);}}},{transportWatchdogMs:Math.max(providerWatchdogMs(),candidates.image.some(p=>providers.find(row=>row.id===p.id)&&isAsyncImageProvider(providers.find(row=>row.id===p.id).config))?(asyncDeadlineSeconds()+120)*1000:0)*Math.max(1,snapshot.vision.length,snapshot.image.length),signal:controller.signal,providerCapabilities,lookbookMaster,knitAnalysis:knitRef&&cachedRecognition&&cachedRecognition.sha256===knitRef.sha256?cachedRecognition.analysis:undefined});
  await refreshStatus(job);
 }catch(error:any){
  const code=/^(?:PROVIDER_[A-Z_]+|INPUTS_UNAVAILABLE|INVALID_WORKFLOW|INVALID_PARAMETERS|LOOKBOOK_MASTER_UNAVAILABLE|UNSUPPORTED_[A-Z_]+)$/.test(String(error?.code??error?.message))?String(error.code??error.message):'WORKFLOW_EXECUTION_FAILED';
  if(owner)await failWorkflowRun(job,owner,code);
  else throw error;
 }finally{
  if(heartbeat)clearInterval(heartbeat);
  if(owner&&controller)finishExecution(job,owner,controller);
  if(a&&controller){for(const image of a.inputs.values()){a.bytes-=image.bytes.length;totalBytes-=image.bytes.length;}a.inputs.clear();a.expires=Date.now()+600000;}
  if(owner){await pool.query('UPDATE jobs SET lease_owner=NULL,lease_until=now() WHERE id=$1 AND lease_owner=$2',[job,owner]);await pool.query("UPDATE job_items SET output_expires=now()+interval '10 minutes' WHERE job_id=$1 AND state='available'",[job]);}
 }
}
export async function sweep(_startup=false,_node?:string){
 const connection=await pool.connect();
 let discard=false;
 try{
  const lock="hashtextextended(current_schema()||':job-maintenance',0)";
  const {rows:[{held}]}=await connection.query('SELECT pg_try_advisory_lock('+lock+') AS held');
  if(!held)return;
  await sweepInner(connection);
  await connection.query('SELECT pg_advisory_unlock('+lock+')');
 }catch(error){
  // Closing the session also releases its advisory lock if any maintenance query failed.
  discard=true;
  throw error;
 }finally{connection.release(discard);}
}
async function sweepInner(connection:DB){
 const transact=<T>(fn:(c:DB)=>Promise<T>)=>tx(fn,connection);
 const staleEnrichments=(await connection.query("SELECT DISTINCT j.id FROM jobs j JOIN job_items i ON i.job_id=j.id WHERE j.tool_id='elements' AND j.operation='generate' AND (j.lease_owner IS NULL OR j.lease_until<now()) AND i.metadata->'enrichment'->>'status'='pending'")).rows;for(const j of staleEnrichments)await finishAbandonedElementsEnrichment(j.id,connection);
 await connection.query("UPDATE orders SET status='expired' WHERE status='pending' AND expires_at<now()");
 // Jobs with server-stored inputs can wait across executor restarts.
 const abandoned=(await connection.query(`SELECT j.id FROM jobs j LEFT JOIN executor_nodes n ON n.id=j.execution_node
  WHERE j.status IN ('queued','awaiting_upload','ready') AND
   ((j.durable_queue AND j.queue_expires_at<=now()) OR (NOT j.durable_queue AND
    ((j.status='queued' AND (n.id IS NULL OR n.expires_at<now() OR j.queued_at<now()-interval '10 minutes'))
    OR (j.status IN ('awaiting_upload','ready') AND j.created_at<now()-interval '10 minutes'))))
  ORDER BY j.created_at,j.id LIMIT 200`)).rows;
 for(const row of abandoned)await transact(async c=>{
  const j=(await c.query("SELECT * FROM jobs WHERE id=$1 FOR UPDATE",[row.id])).rows[0];if(!j||!['queued','awaiting_upload','ready'].includes(j.status))return;
  if(j.durable_queue){
   if(new Date(j.queue_expires_at)>new Date())return;
  }else{
   const node=(await c.query('SELECT expires_at FROM executor_nodes WHERE id=$1',[j.execution_node])).rows[0];
   if(j.status==='queued'?node&&new Date(node.expires_at)>new Date()&&new Date(j.queued_at).getTime()>Date.now()-600000:new Date(j.created_at).getTime()>Date.now()-600000)return;
  }
  const items=(await c.query('SELECT * FROM job_items WHERE job_id=$1 ORDER BY id FOR UPDATE',[j.id])).rows;
  const reason=j.durable_queue?'排队或上传超时，任务未执行，释放预留':'临时输入连接中断或排队超时，未请求供应商，释放预留';
  for(const item of items)if(item.state==='pending')await release(c,j,item,reason);
  await c.query("UPDATE jobs SET safe_error_code=$2,safe_error_stage='workflow_validation' WHERE id=$1",[j.id,j.durable_queue?'JOB_QUEUE_EXPIRED':'INPUT_REUPLOAD_REQUIRED']);
  await refreshJobStatusLocked(c,j);drop(j.id);
 });
 const retainedSubmissions=(await connection.query(`SELECT id FROM jobs WHERE durable_queue AND queue_input_bytes>0
  AND status IN ('succeeded','failed','partial','cancelled','reconciliation_required')
  AND (lease_owner IS NULL OR lease_until<now()) ORDER BY created_at,id LIMIT 200`)).rows;
 for(const {id} of retainedSubmissions)await transact(async c=>{
  const {rows:[job]}=await c.query('SELECT status,lease_owner,lease_until FROM jobs WHERE id=$1 FOR UPDATE',[id]);
  if(job&&(terminalJobStates.has(job.status)||job.status==='reconciliation_required')&&(!job.lease_owner||new Date(job.lease_until)<=new Date())){
   await clearQueuedInputs(c,id);
  }
 });
 // Starting another API never invalidates a live lease. Lock the parent before its items.
 const expired=(await connection.query("SELECT id FROM jobs WHERE status IN ('running','delivering') AND ((lease_owner IS NOT NULL AND lease_until<now()) OR (status='running' AND lease_owner IS NULL))")).rows;
 for(const row of expired)await transact(async c=>{
  const j=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[row.id])).rows[0];
  if(!j||j.lease_owner&&new Date(j.lease_until)>new Date()||!['running','delivering'].includes(j.status))return;
  const items=(await c.query('SELECT * FROM job_items WHERE job_id=$1 ORDER BY id FOR UPDATE',[j.id])).rows;
  for(const item of items)if(['running','pending'].includes(item.state)){
   if((await c.query("SELECT 1 FROM async_image_operations WHERE item_id=$1 AND status NOT IN ('failed','expired','cancelled','consumed')",[item.id])).rowCount)continue;
   const sent=(await c.query("SELECT 1 FROM attempts WHERE item_id=$1 AND (estimated_cost_fen>0 OR status IN ('vision_dispatched','edit_dispatched','completed','uncertain')) LIMIT 1",[item.id])).rowCount;
   if(sent)await c.query("UPDATE job_items SET state='delivery_uncertain',safe_error='EXECUTION_INTERRUPTED' WHERE id=$1",[item.id]);
   else await release(c,j,item,'执行进程中断，本项未请求供应商，释放预留');
  }
  await c.query('UPDATE jobs SET lease_owner=NULL,lease_until=now() WHERE id=$1',[j.id]);await refreshJobStatusLocked(c,j);
 });
 // Acknowledged local saves no longer need their transient server bytes, including cross-node receipts.
 const retained=[...arena.values()].flatMap(a=>[...a.outputs.keys()]);
 if(retained.length){const done=(await connection.query("SELECT id,job_id FROM job_items WHERE id=ANY($1::uuid[]) AND state IN ('settled','released')",[retained])).rows;for(const item of done)removeOutput(item.job_id,item.id);}
 const localInputs=[...arena].filter(([,a])=>a.inputs.size).map(([job])=>job);if(localInputs.length){const ended=(await connection.query("SELECT id FROM jobs WHERE id=ANY($1::uuid[]) AND status NOT IN ('awaiting_upload','ready','queued','running') AND (lease_owner IS NULL OR lease_until<now())",[localInputs])).rows;for(const j of ended)clearInputs(j.id);}
 // A running job pins all its output retention windows; an early image cannot poison later ones.
 for(const [key,a]of arena)if(a.expires<Date.now()){
  const j=(await connection.query('SELECT lease_owner,lease_until FROM jobs WHERE id=$1',[key])).rows[0];
  if(j?.lease_owner&&new Date(j.lease_until)>new Date()){a.expires=Date.now()+600000;continue;}drop(key);
 }
 const stale=(await connection.query("SELECT DISTINCT job_id FROM job_items WHERE state='available' AND output_expires<now()")).rows;
 for(const row of stale)await transact(async c=>{
  const j=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[row.job_id])).rows[0];if(!j)return;
  if(j.lease_owner&&new Date(j.lease_until)>new Date()){await c.query("UPDATE job_items SET output_expires=now()+interval '10 minutes' WHERE job_id=$1 AND state='available'",[j.id]);return;}
  const items=(await c.query("SELECT * FROM job_items WHERE job_id=$1 AND state='available' AND output_expires<now() ORDER BY id FOR UPDATE",[j.id])).rows;
  for(const item of items){if((await c.query("SELECT 1 FROM async_image_operations WHERE item_id=$1 AND deadline_at>now() AND status NOT IN ('failed','expired','cancelled','consumed')",[item.id])).rowCount)continue;if(!item.delivery_started_at&&!item.transfer_complete&&!item.delivery_completed_at&&item.delivery_evidence_version==='transport-v2'){await release(c,j,item,'临时结果过期且从未开始交付，释放预留');removeOutput(j.id,item.id);}else await c.query("UPDATE job_items SET state='delivery_uncertain',safe_error='OUTPUT_EXPIRED' WHERE id=$1",[item.id]);}
  await refreshJobStatusLocked(c,j);
 });
 // Older failed downloads have no recoverable URL. Release only when the same
 // strict evidence checks used by manual recovery prove nothing was delivered.
 const downloadFailures=(await connection.query("SELECT DISTINCT j.id FROM jobs j JOIN job_items i ON i.job_id=j.id WHERE j.status='reconciliation_required' AND j.lease_owner IS NULL AND i.state='delivery_uncertain' AND i.metadata->'providerDiagnostic'->>'stage'='output_download' AND i.metadata->'providerDiagnostic'->>'operationDispatch'='sent' LIMIT 500")).rows;
 for(const row of downloadFailures)await transact(async c=>{const j=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[row.id])).rows[0];if(!j||j.status!=='reconciliation_required'||j.lease_owner)return;const items=(await c.query(`SELECT i.*,${reviewEvidence} FROM job_items i LEFT JOIN quotes q ON q.id=$2 WHERE i.job_id=$1 AND i.state='delivery_uncertain' ORDER BY i.id FOR UPDATE OF i`,[j.id,j.quote_id])).rows;for(const i of items){const d=i.metadata?.providerDiagnostic;if(d?.stage==='output_download'&&d?.operationDispatch==='sent'&&resolutionEligibility(j,i).canRelease){await release(c,j,i,'历史图片取回失败且无交付证据，释放预留');await c.query("UPDATE job_items SET safe_error='PROVIDER_OUTPUT_DOWNLOAD_FAILED' WHERE id=$1",[i.id]);}}await refreshJobStatusLocked(c,j);});
 const staleParents=(await connection.query("SELECT j.id FROM jobs j WHERE status IN ('running','delivering','reconciliation_required') AND lease_owner IS NULL AND (NOT EXISTS(SELECT 1 FROM job_items i WHERE i.job_id=j.id AND i.state NOT IN ('settled','released')) OR (j.status!='reconciliation_required' AND EXISTS(SELECT 1 FROM job_items i WHERE i.job_id=j.id AND i.state IN ('delivery_uncertain','delivery_review')))) ORDER BY created_at LIMIT 500")).rows;
 for(const row of staleParents)await refreshStatus(row.id,connection);
 const rows=(await connection.query("SELECT i.id,j.id AS job FROM job_items i JOIN jobs j ON j.id=i.job_id WHERE i.hold_deadline<now() AND i.state NOT IN ('settled','released')")).rows;
 for(const row of rows)await transact(async c=>{const j=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[row.job])).rows[0];const i=(await c.query(`SELECT i.*,${reviewEvidence} FROM job_items i LEFT JOIN quotes q ON q.id=$2 WHERE i.id=$1 FOR UPDATE OF i`,[row.id,j.quote_id])).rows[0];if(await deadlineDisposition(c,j,i)==='release')await release(c,j,i,'交付期限届满且未交付，释放预占',i.state==='delivery_review'&&i.delivery_policy_version===LIBRARY_POLICY_VERSION);await refreshJobStatusLocked(c,j);});
 // Consumed quotes pin pricing, provider choices and workflow history. Only
 // expired unconsumed quotes can be reclaimed, in bounded batches.
 await connection.query(`WITH expired AS (
   SELECT q.id FROM quotes q WHERE q.consumed_job_id IS NULL
     AND q.expires_at<now()-interval '1 day'
     AND NOT EXISTS(SELECT 1 FROM jobs j WHERE j.quote_id=q.id)
   ORDER BY q.expires_at,q.id LIMIT 250 FOR UPDATE OF q SKIP LOCKED
  ) DELETE FROM quotes q USING expired WHERE q.id=expired.id`);
 // Only unclaimed, expired temporary bytes from the prior delivery policy
 // qualify. Leave the task, accounting rows and any collection links intact.
 await connection.query(`WITH expired AS (
   SELECT g.item_id FROM job_items i JOIN jobs j ON j.id=i.job_id
   JOIN quotes q ON q.id=j.quote_id JOIN generated_outputs g ON g.item_id=i.id AND g.user_id=j.user_id
   WHERE q.delivery_policy_version=$1 AND i.state='released' AND i.output_expires<now()-interval '1 day'
     AND i.delivery_evidence_version='transport-v2' AND i.settled_units=0 AND i.released_units=i.quoted_units
     AND i.delivery_started_at IS NULL AND i.delivery_completed_at IS NULL AND i.acknowledged_at IS NULL
     AND NOT i.transfer_complete AND NOT g.trashed AND NOT g.favorite AND g.style_name IS NULL
     AND NOT EXISTS(SELECT 1 FROM asset_members m WHERE m.item_id=g.item_id)
   ORDER BY i.output_expires,i.id LIMIT 50 FOR UPDATE OF g SKIP LOCKED
  ) DELETE FROM generated_outputs g USING expired WHERE g.item_id=expired.item_id`,[DELIVERY_POLICY_VERSION]);
}
export {validateAndPlan};

// A palette legitimately contains more than 32 small numbers. Validate the
// bounded colour tuples separately from the generic binary-payload detector.
function paletteMetadata(input:any){
 const palette=input?.analysis;
 if(!palette || !Array.isArray(palette.colors) || !Array.isArray(palette.suggestions) ||
    !palette.colors.length || palette.colors.length>12 || palette.suggestions.length>2)return;
 const tuple=(v:unknown,n:number,max:number)=>Array.isArray(v)&&v.length===n&&v.every(k=>Number.isInteger(k)&&k>=0&&k<=max);
 const colors=[...palette.colors,...palette.suggestions];
 if(!colors.every(c=>c && typeof c.label==='string' && /^[\p{L}\p{N} ]{1,20}$/u.test(c.label) &&
    /^#[0-9a-f]{6}$/i.test(c.hex) && tuple(c.rgb,3,255) && tuple(c.cmyk,4,100)))return;
 const clean=colors.map(({label,hex,rgb,cmyk})=>({label,hex,rgb,cmyk}));
 return {analysis:{colors:clean.slice(0,palette.colors.length),suggestions:clean.slice(palette.colors.length)}};
}
export function safeMetadata(input:any){if(!input||typeof input!=='object')return null;const palette=paletteMetadata(input);if(palette)return palette;const keys=new Set(['regionRenderUndersized','qualityReview','geometryReview','regionBlend','providerDiagnostic','label','view','observed','referenceEvidence','regions','outsidePixelsPreserved','analysis','enrichment','plan','materials','batchPlans','id','title','kind','category','schemeKey','brief','outfitBrief','sequence','summary','imageKey','presentation']);const result=Object.fromEntries(Object.entries(input).filter(([k])=>keys.has(k)));const raw=JSON.stringify(result);try{metadataOnly(result);}catch{return null;}if(raw.length>64000||/(?:https?:\/\/|data:|base64|apiKey|systemPrompt|\"prompt\")/i.test(raw))return null;return result;}

export function transportDiagnostic(error:any){const d=error?.diagnostic;if(!['PROVIDER_TIMEOUT','PROVIDER_UNCERTAIN'].includes(error?.code)||!['vision_request','image_request','output_download'].includes(d?.stage))return undefined;const host=typeof d.hostname==='string'&&(process.env.PROVIDER_ALLOWED_HOSTS??'').split(',').map(x=>x.trim().toLowerCase()).includes(d.hostname.toLowerCase())?d.hostname:undefined;return {stage:d.stage,...(['PROVIDER_INVALID_JSON','PROVIDER_INVALID_RESPONSE','PROVIDER_SCHEMA_MISMATCH'].includes(d.responseFailureCode)?{responseFailureCode:d.responseFailureCode}:{}),...(['envelope','content','image_response'].includes(d.responseFailureStage)?{responseFailureStage:d.responseFailureStage}:{}),...(d.stage==='output_download'&&d.operationDispatch==='sent'?{operationDispatch:'sent'}:{}),...(host?{hostname:host}:{}),...(['ECONNRESET','ETIMEDOUT','ENOTFOUND','EAI_AGAIN','ECONNREFUSED','ERR_TLS_CERT_ALTNAME_INVALID','CERT_HAS_EXPIRED','UNABLE_TO_VERIFY_LEAF_SIGNATURE','DEPTH_ZERO_SELF_SIGNED_CERT','REQUEST_ABORTED','REQUEST_DEADLINE','RESPONSE_TOO_LARGE','SOCKET_TIMEOUT','OTHER_NETWORK_ERROR'].includes(error.networkCode)?{networkCode:error.networkCode}:{})};}
