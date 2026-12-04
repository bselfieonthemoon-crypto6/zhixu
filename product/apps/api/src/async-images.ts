import {temporaryReference,releaseReferences} from './provider-references.js';
import {publishOutput} from './gallery.js';
import {pool,tx} from '@zhixu/db';
import {asyncImageServices,decrypt,encrypt,isTransientTransferError,validateOutputImage,providerDeadline} from '@zhixu/providers-server';
import {hash,id} from './security.js';
import {refreshJobStatusLocked,terminalItemStates} from './worker-state.js';
import {arena,release} from './jobs.js';
import {noteProviderOutage} from './provider-health.js';
import {definitiveImageRejection} from './provider-routing.js';
import {hasDeliveryEvidence} from './delivery.js';

export function asyncDeadlineSeconds(){const n=Number(process.env.ASYNC_IMAGE_DEADLINE_SECONDS??1800);if(!Number.isInteger(n)||n<1||n>86400)throw new Error('INVALID_ASYNC_IMAGE_DEADLINE');return n;}
export function generationView(row:any){if(!row?.async_status||terminalItemStates.has(row.state))return undefined;const stage=row.async_poll_errors>0?'retrying':({in_progress:'generating',completed:'downloading'} as Record<string,string>)[row.async_status]??row.async_status;if(!['submitting','queued','generating','retrying','downloading'].includes(stage))return undefined;return {stage,...(row.async_progress!=null?{progress:row.async_progress}:{}),submittedAt:new Date(row.async_submitted_at).toISOString(),deadlineAt:new Date(row.async_deadline_at).toISOString()};}
export const asyncItemJoin=" LEFT JOIN LATERAL (SELECT status AS async_status,poll_errors AS async_poll_errors,progress AS async_progress,submitted_at AS async_submitted_at,deadline_at AS async_deadline_at FROM async_image_operations WHERE item_id=i.id ORDER BY submitted_at DESC LIMIT 1) ao ON true ";
const failure=(code:string)=>Object.assign(new Error(code),{code,diagnostic:{stage:'image_request',operationDispatch:'sent'}});
export function pollDelay(errors=0,retryAfterMs?:number){return Math.max(retryAfterMs??0,Math.min(60000,5000*2**Math.min(errors,4))+Math.floor(Math.random()*5000));}
const delay=(ms:number,signal?:AbortSignal)=>new Promise<void>((resolve,reject)=>{if(signal?.aborted)return reject(failure('PROVIDER_ASYNC_INTERRUPTED'));const abort=()=>{clearTimeout(timer);reject(failure('PROVIDER_ASYNC_INTERRUPTED'));};const timer=setTimeout(()=>{signal?.removeEventListener('abort',abort);resolve();},ms);signal?.addEventListener('abort',abort,{once:true});});
export function retryAfterMillis(error:any){const raw=error?.diagnostic?.retryAfter;if(error?.diagnostic?.retryAfterMs!==undefined)return error.diagnostic.retryAfterMs;if(raw===undefined)return undefined;const n=Number(raw);return Number.isFinite(n)?Math.max(0,n*1000):Math.max(0,Date.parse(String(raw))-Date.now())||undefined;}
const adapterFor=(provider:any)=>asyncImageServices(provider.config,decrypt(provider.secret_cipher,provider.id));
// Only the reference transfer is repeatable. Submission below stays fenced by submit_started_at.
async function uploadReference(adapter:Pick<ReturnType<typeof asyncImageServices>,'upload'>,image:{bytes:Uint8Array;mime:string},signal:AbortSignal){
 for(let attempt=1;;attempt++){
  signal.throwIfAborted();
  try{return await adapter.upload(image,signal);}
  catch(error:any){
   if(error&&typeof error==='object')error.diagnostic={...error.diagnostic,phase:'reference_upload'};
   const wait=Math.max(500*attempt,retryAfterMillis(error)??0);
   if(attempt>=3||signal.aborted||!isTransientTransferError(error)||wait>10000)throw error;
   await delay(wait,signal);
  }
 }
}
export async function createAsyncIntent(c:any,{attempt,job,item,provider,request}:{attempt:string;job:string;item:any;provider:any;request:any}){
 await c.query("INSERT INTO async_image_operations(id,job_id,item_id,provider_id,client_business_id,recovery_mode,deadline_at) VALUES($1,$2,$3,$4,$5,$6,LEAST(now()+($7*interval '1 second'),(SELECT min(deadline_at) FROM async_image_operations WHERE item_id=$3)))",[attempt,job,item.id,provider.id,attempt,request.recoveryMode??'requires_inputs',asyncDeadlineSeconds()]);
 await c.query("UPDATE job_items SET hold_deadline=LEAST(hold_deadline,now()+($2*interval '1 second')) WHERE id=$1",[item.id,asyncDeadlineSeconds()]);
}
async function ownedUpdate(operation:string,owner:string,sql:string,params:any[]){return tx(async c=>{const job=(await c.query('SELECT j.* FROM jobs j JOIN async_image_operations o ON o.job_id=j.id WHERE o.id=$1 FOR UPDATE OF j',[operation])).rows[0];if(job?.lease_owner!==owner||new Date(job.lease_until)<=new Date())throw failure('PROVIDER_ASYNC_INTERRUPTED');return c.query(sql,params);});}
async function storeStatus(op:any,result:any,owner:string,fromSubmit=false){
 if((op.remote_id&&result.id!==op.remote_id)||(result.clientBusinessId&&result.clientBusinessId!==op.client_business_id)){
  throw failure('PROVIDER_INVALID_RESPONSE');
 }
 // A POST is the receipt, even when it already contains a preview or a final URL.
 // Only the matching task's completed GET supplies an image for delivery.
 const status=fromSubmit&&result.status==='completed'?'in_progress':result.status;
 const url=!fromSubmit&&status==='completed'?result.url:undefined;
 const interval=result.id?.startsWith('imgtask_')?Math.max(3000,result.retryAfterMs??0):undefined;
 const next=fromSubmit&&result.status==='completed'?(result.retryAfterMs??0):interval??pollDelay(0,result.retryAfterMs);
 const saved=await ownedUpdate(op.id,owner,`UPDATE async_image_operations SET remote_id=COALESCE(remote_id,$2),status=$3,progress=$4,
   output_url_cipher=$5,replay_cipher=NULL,failure_code=$7,poll_errors=0,next_poll_at=LEAST(deadline_at,now()+($6*interval '1 millisecond'))
   WHERE id=$1 AND (remote_id IS NULL OR remote_id=$2) AND status NOT IN ('expired','cancelled','failed','consumed')
     AND (status<>'completed' OR $3='completed' OR output_url_cipher IS NULL)`,[
   op.id,result.id,status,Number.isFinite(result.progress)?Math.max(0,Math.min(100,Math.round(result.progress))):null,url?encrypt(url,op.id):null,next,result.failureCode??null]);
 if(!saved.rowCount)throw failure('PROVIDER_ASYNC_INTERRUPTED');
 if(status==='failed'||status==='completed')releaseReferences(op.id);
 if(status==='failed'&&result.channelUnavailable)await noteProviderOutage(op.provider_id,'image',{code:'PROVIDER_ASYNC_FAILED',diagnostic:{channelUnavailable:true}});
}

async function retryQuery(op:any,owner:string,error:any){
 if(!op.output_url_cipher)await noteProviderOutage(op.provider_id,'image',error,'query');
 await ownedUpdate(op.id,owner,`UPDATE async_image_operations SET output_url_cipher=NULL,poll_errors=poll_errors+1,
  next_poll_at=LEAST(deadline_at,now()+($2*interval '1 millisecond')) WHERE id=$1`,
  [op.id,pollDelay(op.poll_errors+1,retryAfterMillis(error))]);
}
async function readReceipt(op:any,adapter:any,signal:AbortSignal,owner:string){
 if(op.remote_id || adapter.protocol!=='br-async')return adapter.query(op.remote_id??op.client_business_id,signal);
 // Only the identical encrypted body and the same provider/key may recover this receipt.
 if(!op.submit_started_at||!op.replay_cipher)throw failure('PROVIDER_UNCERTAIN');
 const active=await ownedUpdate(op.id,owner,`SELECT o.id FROM async_image_operations o JOIN jobs j ON j.id=o.job_id
   JOIN job_items i ON i.id=o.item_id WHERE o.id=$1 AND o.status='submitting' AND o.remote_id IS NULL
   AND o.deadline_at>now() AND NOT j.cancel_requested AND i.state='running' AND i.released_units=0`,[op.id]);
 if(!active.rowCount)throw failure('PROVIDER_ASYNC_INTERRUPTED');
 const receipt=await adapter.replay(decrypt(op.replay_cipher,op.id),op.client_business_id,signal);
 return {...receipt,status:receipt.status==='completed'?'in_progress':receipt.status,url:undefined};
}
export async function executeAsyncImage(provider:any,attempt:string,request:any,signal:AbortSignal,adapter:any=adapterFor(provider),expectedOwner?:string){
 let op=(await pool.query('SELECT * FROM async_image_operations WHERE id=$1',[attempt])).rows[0];
 if(!op||op.provider_id!==provider.id)throw failure('PROVIDER_ASYNC_INTERRUPTED');
 const originalOwner=expectedOwner??(await pool.query('SELECT lease_owner FROM jobs WHERE id=$1',[op.job_id])).rows[0]?.lease_owner;
 signal=AbortSignal.any([signal,AbortSignal.timeout(Math.max(1,new Date(op.deadline_at).getTime()-Date.now()))]);
 if(op.status==='submitting'&&!op.submit_started_at&&!op.remote_id){
  let claimed=false;
  try{
   adapter.validate?.(request);
   const uploadedUrls=[];
   const images=request.parts?request.parts.filter((p:any)=>p.image).map((p:any)=>p.image):request.images??[];
   for(const image of images)uploadedUrls.push(adapter.protocol==='br-async'?await temporaryReference(image,new Date(op.deadline_at),attempt):await uploadReference(adapter,image,signal));
   const submission={...request,uploadedUrls,clientBusinessId:op.client_business_id,signal};
   const body=adapter.protocol==='br-async'?adapter.prepare(submission):undefined;
   if(signal.aborted)throw failure(Date.now()>=new Date(op.deadline_at).getTime()?'PROVIDER_ASYNC_DEADLINE':'PROVIDER_ASYNC_INTERRUPTED');
   const start=await ownedUpdate(attempt,originalOwner,`UPDATE async_image_operations o SET submit_started_at=now(),replay_cipher=$2
    FROM jobs j,job_items i WHERE o.id=$1 AND j.id=o.job_id AND i.id=o.item_id AND NOT j.cancel_requested
    AND j.status IN ('running','delivering') AND i.state='running' AND i.released_units=0 AND o.deadline_at>now()
    AND o.status='submitting' AND o.submit_started_at IS NULL AND o.remote_id IS NULL
    AND NOT EXISTS(SELECT 1 FROM provider_channel_pauses p WHERE p.provider_version_id=o.provider_id AND p.role='image') RETURNING o.id`,[attempt,body?encrypt(body,attempt):null]);
   if(start.rowCount){
    claimed=true;
    try{
     const result=body?await adapter.replay(body,op.client_business_id,signal):await adapter.submit(submission);
     await storeStatus(op,result,originalOwner,true);
    }catch(error:any){
     if(error.diagnostic?.dispatch==='not_sent'&&error.diagnostic?.operationDispatch!=='sent'||definitiveImageRejection(error)){
      await ownedUpdate(attempt,originalOwner,"UPDATE async_image_operations SET status='failed',replay_cipher=NULL WHERE id=$1",[attempt]);
      releaseReferences(attempt);
      throw error;
     }
     await noteProviderOutage(provider.id,'image',error);
    }
   }else{
    const existing=(await pool.query("SELECT o.submit_started_at,EXISTS(SELECT 1 FROM provider_channel_pauses p WHERE p.provider_version_id=o.provider_id AND p.role='image') AS paused FROM async_image_operations o WHERE o.id=$1",[attempt])).rows[0];
    if(!existing?.submit_started_at&&existing?.paused)throw failure('PROVIDER_CHANNEL_PAUSED');
    if(!existing?.submit_started_at)throw failure(Date.now()>=new Date(op.deadline_at).getTime()?'PROVIDER_ASYNC_DEADLINE':'PROVIDER_ASYNC_INTERRUPTED');
   }
  }catch(error:any){
   if(claimed)throw error;
   const stopped=await ownedUpdate(attempt,originalOwner,"UPDATE async_image_operations SET status='failed',replay_cipher=NULL WHERE id=$1 AND status='submitting' AND submit_started_at IS NULL",[attempt]);
   if(stopped.rowCount){
    releaseReferences(attempt);
    error.diagnostic={...error.diagnostic,operationDispatch:'not_sent',dispatch:'not_sent',stage:'image_request'};
    throw error;
   }
   // Another invocation claimed this operation during our input upload.
   // Follow its original task instead of initiating a fallback.
  }
 }
 while(true){
  op=(await pool.query('SELECT * FROM async_image_operations WHERE id=$1',[attempt])).rows[0];
  if(op.status!=='completed')op.output_url_cipher=null;
  if(signal.aborted)throw failure(Date.now()>=new Date(op.deadline_at).getTime()?'PROVIDER_ASYNC_DEADLINE':'PROVIDER_ASYNC_INTERRUPTED');
  if(Date.now()>=new Date(op.deadline_at).getTime())throw failure('PROVIDER_ASYNC_DEADLINE');
  if(op.status==='failed')throw failure(op.failure_code??'PROVIDER_ASYNC_FAILED');
  if(['expired','consumed','cancelled'].includes(op.status))throw failure('PROVIDER_ASYNC_INTERRUPTED');
  const wait=Math.min(new Date(op.next_poll_at).getTime(),new Date(op.deadline_at).getTime())-Date.now();
  if(!op.output_url_cipher&&wait>0){
   try{await delay(wait,signal);}catch(e){if(Date.now()>=new Date(op.deadline_at).getTime())throw failure('PROVIDER_ASYNC_DEADLINE');throw e;}
   continue;
  }
  try{
   if(op.output_url_cipher){const image=await adapter.download(decrypt(op.output_url_cipher,op.id),signal);await validateOutputImage(image.bytes,image.mime);if(Date.now()>=new Date(op.deadline_at).getTime())throw failure('PROVIDER_ASYNC_DEADLINE');return image;}
   const result=await readReceipt(op,adapter,signal,originalOwner);await storeStatus(op,result,originalOwner);
   if(result.status==='failed')throw failure(result.failureCode??'PROVIDER_ASYNC_FAILED');
  }catch(error:any){if(op.output_url_cipher&&adapter.protocol==='br-async'&&error.diagnostic?.httpStatus===410){
    await ownedUpdate(op.id,originalOwner,"UPDATE async_image_operations SET status='failed',failure_code='PROVIDER_OUTPUT_EXPIRED',output_url_cipher=NULL WHERE id=$1",[op.id]);
    throw failure('PROVIDER_OUTPUT_EXPIRED');
   }if(['PROVIDER_ASYNC_FAILED','PROVIDER_INPUT_REJECTED','PROVIDER_ASYNC_CANCELLED','PROVIDER_ASYNC_DEADLINE','PROVIDER_ASYNC_INTERRUPTED'].includes(error.code))throw error;await retryQuery(op,originalOwner,error);}
 }
}

/** Recover persisted attempts. BR may replay the identical idempotent submission to recover a lost receipt. */
export async function recoverAsyncImages(node?:string,adapterFactory:any=adapterFor){
 await pool.query("UPDATE async_image_operations o SET status='consumed',output_url_cipher=NULL,replay_cipher=NULL FROM job_items i WHERE o.item_id=i.id AND i.state IN ('settled','released') AND (o.status!='consumed' OR o.output_url_cipher IS NOT NULL OR o.replay_cipher IS NOT NULL)");
 const passDeadline=Date.now()+20000;const jobs=(await pool.query("SELECT j.id FROM jobs j JOIN async_image_operations o ON o.job_id=j.id JOIN job_items i ON i.id=o.item_id WHERE o.status NOT IN ('expired','cancelled','consumed') AND i.state NOT IN ('settled','released') AND (o.status!='failed' OR i.state IN ('pending','running') AND i.output_digest IS NULL) AND (o.status!='failed' OR NOT EXISTS(SELECT 1 FROM async_image_operations newer WHERE newer.item_id=o.item_id AND newer.status NOT IN ('failed','expired','cancelled','consumed'))) AND (j.lease_owner IS NULL OR j.lease_until<now()) AND (o.next_poll_at<=now() OR o.deadline_at<=now() AND o.status NOT IN ('failed','expired','cancelled','consumed')) AND (j.execution_node IS NULL OR j.execution_node=$1 OR NOT EXISTS(SELECT 1 FROM executor_nodes n WHERE n.id=j.execution_node AND n.expires_at>now())) GROUP BY j.id ORDER BY min(o.next_poll_at),j.id LIMIT 3",[node??null])).rows;
 for(const row of jobs){if(Date.now()>=passDeadline)break;const owner=id();const claimed=await tx(async c=>{const j=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[row.id])).rows[0];if(!j||j.lease_owner&&new Date(j.lease_until)>new Date())return false;if(j.execution_node&&j.execution_node!==node){const live=(await c.query('SELECT expires_at FROM executor_nodes WHERE id=$1',[j.execution_node])).rows[0];if(live&&new Date(live.expires_at)>new Date())return false;}if(node)await c.query('UPDATE jobs SET execution_node=$2 WHERE id=$1',[j.id,node]);await c.query("UPDATE jobs SET lease_owner=$2,lease_until=now()+interval '90 seconds' WHERE id=$1",[j.id,owner]);return true;});if(!claimed)continue;
  const controller=new AbortController();let renewing=false;const heartbeat=setInterval(()=>{if(renewing)return;renewing=true;void pool.query("UPDATE jobs SET lease_until=now()+interval '90 seconds' WHERE id=$1 AND lease_owner=$2 AND lease_until>now() RETURNING id",[row.id,owner]).then(r=>{if(!r.rowCount)controller.abort();},()=>controller.abort()).finally(()=>{renewing=false;});},10000);heartbeat.unref();
  try{
   const ops=(await pool.query("SELECT o.*,p.config,p.secret_cipher FROM async_image_operations o JOIN providers p ON p.id=o.provider_id WHERE o.job_id=$1 AND o.status NOT IN ('expired','cancelled','consumed') AND (o.status!='failed' OR NOT EXISTS(SELECT 1 FROM async_image_operations newer WHERE newer.item_id=o.item_id AND newer.status NOT IN ('failed','expired','cancelled','consumed'))) ORDER BY o.submitted_at",[row.id])).rows;
   for(const op of ops){if(Date.now()>=passDeadline)break;if(new Date(op.next_poll_at)>new Date()&&new Date(op.deadline_at)>new Date())continue;
    if(op.status!=='completed')op.output_url_cipher=null;
    const before=(await pool.query('SELECT i.*,j.cancel_requested FROM job_items i JOIN jobs j ON j.id=i.job_id WHERE i.id=$1',[op.item_id])).rows[0];
    if(terminalItemStates.has(before.state)){await pool.query("UPDATE async_image_operations SET status='consumed',output_url_cipher=NULL,replay_cipher=NULL WHERE id=$1",[op.id]);continue;}
    let reason:string|undefined,code:string|undefined,image:any;
    const unsent=op.status==='submitting'&&!op.submit_started_at&&!op.remote_id;
    if(before.cancel_requested){reason='任务取消，异步结果不再交付，释放预留';code='PROVIDER_ASYNC_CANCELLED';}
    else if(unsent){reason='执行进程中断，原始输入无法恢复且尚未发出生成请求，释放预留';code='RECOVERY_INPUTS_UNAVAILABLE';}
    else if(op.status==='failed'){reason='供应商异步生成已确认失败，释放预留';code=op.failure_code??'PROVIDER_ASYNC_FAILED';}
    else if(new Date(op.deadline_at)<=new Date()){reason='异步任务交付期限届满，释放未交付预留';code='PROVIDER_ASYNC_DEADLINE';
     if((op.remote_id||op.submit_started_at)&&op.status!=='completed'&&['pending','running'].includes(before.state))await noteProviderOutage(op.provider_id,'image',failure(code));}
    else if(before.state==='available'&&arena.get(op.job_id)?.outputs.has(op.item_id)||before.delivery_started_at||before.transfer_complete||before.delivery_completed_at){await ownedUpdate(op.id,owner,"UPDATE async_image_operations SET next_poll_at=now()+interval '30 seconds' WHERE id=$1",[op.id]);continue;}
    else try{
     const adapter=adapterFactory({id:op.provider_id,config:op.config,secret_cipher:op.secret_cipher});
     const boundedSignal=(ms:number)=>AbortSignal.any([controller.signal,AbortSignal.timeout(Math.max(1,Math.min(ms,new Date(op.deadline_at).getTime()-Date.now())))]);let result:any;if(!op.output_url_cipher){result=await readReceipt(op,adapter,boundedSignal(25000),owner);await storeStatus(op,result,owner);if(result.status==='failed'){reason='供应商异步生成失败，释放预留';code=result.failureCode??'PROVIDER_ASYNC_FAILED';}if(result.status==='completed'&&result.url)op.output_url_cipher=encrypt(result.url,op.id);}
     if(op.output_url_cipher&&!reason){if(op.recovery_mode==='requires_inputs'){reason='原始临时输入已丢失，无法完成必要后处理，释放预留';code='RECOVERY_INPUTS_UNAVAILABLE';}else{image=await adapter.download(decrypt(op.output_url_cipher,op.id),boundedSignal(providerDeadline('download')*3+1000));await validateOutputImage(image.bytes,image.mime);}}
    }catch(error:any){if(op.output_url_cipher&&error.diagnostic?.httpStatus===410){reason='供应商图片链接已过期，释放未交付预留';code='PROVIDER_OUTPUT_EXPIRED';}
      else{if(error.code!=='PROVIDER_ASYNC_INTERRUPTED')await retryQuery(op,owner,error);continue;}}
    await tx(async c=>{const j=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[row.id])).rows[0];const item=(await c.query('SELECT * FROM job_items WHERE id=$1 FOR UPDATE',[op.item_id])).rows[0];if(j.lease_owner!==owner||new Date(j.lease_until)<=new Date()||terminalItemStates.has(item.state))return;
     if(j.cancel_requested||new Date(op.deadline_at)<=new Date()){reason='异步结果已取消或超过交付期限，释放预留';code=j.cancel_requested?'PROVIDER_ASYNC_CANCELLED':'PROVIDER_ASYNC_DEADLINE';}
     if(reason){
      if(unsent){
       const cancelled=await c.query(`UPDATE async_image_operations SET status='failed',failure_code=$2,output_url_cipher=NULL,replay_cipher=NULL
        WHERE id=$1 AND status='submitting' AND submit_started_at IS NULL AND remote_id IS NULL`,[op.id,code]);
       if(!cancelled.rowCount)return;
       await c.query("UPDATE attempts SET status='not_dispatched',estimated_cost_fen=0 WHERE id=$1",[op.id]);
       const {rows:[evidence]}=await c.query(`SELECT EXISTS(SELECT 1 FROM generated_outputs WHERE item_id=$1) AS has_stored_output,
        EXISTS(SELECT 1 FROM async_image_operations WHERE item_id=$1 AND id<>$2 AND status NOT IN ('failed','expired','cancelled','consumed')) AS recoverable_operation`,[item.id,op.id]);
       if(!evidence.recoverable_operation&&!hasDeliveryEvidence({...item,...evidence})){
        await release(c,j,item,reason);await c.query('UPDATE job_items SET safe_error=$2 WHERE id=$1',[item.id,code]);
       }
      }else{
       if(!item.delivery_started_at&&!item.transfer_complete&&!item.delivery_completed_at){await release(c,j,item,reason);await c.query('UPDATE job_items SET safe_error=$2 WHERE id=$1',[item.id,code]);}
       await c.query("UPDATE async_image_operations SET status=$2,output_url_cipher=NULL,replay_cipher=NULL WHERE id=$1",[op.id,code==='PROVIDER_ASYNC_CANCELLED'?'cancelled':code==='PROVIDER_ASYNC_DEADLINE'?'expired':'failed']);
      }
     }
     else if(image){if(item.delivery_started_at||item.transfer_complete||item.delivery_completed_at)return;if(item.output_digest&&(item.output_digest!==hash(image.bytes)||item.output_bytes!==image.bytes.length||item.output_mime!==image.mime)){await release(c,j,item,'恢复结果与已发布图片摘要不一致，释放未交付预留');await c.query("UPDATE job_items SET safe_error='RECOVERY_OUTPUT_CHANGED' WHERE id=$1",[item.id]);return;}await publishOutput(c,j,item,image);}
     await refreshJobStatusLocked(c,j);
    });
   }
   await tx(async c=>{
    const j=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[row.id])).rows[0];
    if(j.lease_owner!==owner)return;
    const items=(await c.query(`SELECT i.*,
      EXISTS(SELECT 1 FROM generated_outputs WHERE item_id=i.id) AS has_stored_output
      FROM job_items i WHERE job_id=$1 AND state IN ('pending','running') AND NOT EXISTS(
       SELECT 1 FROM async_image_operations o WHERE o.item_id=i.id AND o.status NOT IN ('failed','expired','cancelled','consumed')) FOR UPDATE`,[row.id])).rows;
    for(const item of items){
     if(hasDeliveryEvidence(item)){
      await c.query("UPDATE job_items SET state='delivery_uncertain' WHERE id=$1",[item.id]);
      continue;
     }
     await release(c,j,item,'执行进程重启，原始临时输入不可用，本项不再提交');
     await c.query("UPDATE job_items SET safe_error='RECOVERY_INPUTS_UNAVAILABLE' WHERE id=$1",[item.id]);
    }
    await refreshJobStatusLocked(c,j);
   });
  }finally{clearInterval(heartbeat);controller.abort();await pool.query('UPDATE jobs SET lease_owner=NULL,lease_until=now() WHERE id=$1 AND lease_owner=$2',[row.id,owner]);}
 }
}
