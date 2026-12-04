import {pool,tx,type DB} from '@zhixu/db';
import {fail,ledger} from './security.js';
export const LIBRARY_POLICY_VERSION='server-library-v1';
// The same evidence is used for the operator's screen and again under the item lock.
export const reviewEvidence=`q.delivery_policy_version,
 EXISTS(SELECT 1 FROM generated_outputs saved WHERE saved.item_id=i.id) AS has_stored_output,
 EXISTS(SELECT 1 FROM async_image_operations op WHERE op.item_id=i.id
  AND op.deadline_at>now() AND op.status NOT IN ('failed','expired','consumed','cancelled')) AS recoverable_operation`;
export function heldUnits(item:any){
 return (BigInt(item.quoted_units)-BigInt(item.settled_units)-BigInt(item.released_units)).toString();
}
export const DELIVERY_POLICY_VERSION='delivery-evidence-v2';
export function hasDeliveryEvidence(item:any){
 return Boolean(item.has_stored_output||item.output_digest||item.output_bytes!=null||item.output_expires||item.nonce_hash||item.output_mime||
  item.delivery_started_at||item.delivery_completed_at||item.transfer_complete||item.acknowledged_at);
}
export function deliveryView(item:any){return {status:item.acknowledged_at?'acknowledged':item.state==='delivery_review'?'review_required':item.transfer_complete||item.delivery_completed_at?'complete':item.delivery_started_at?'started':'not_started',...(item.delivery_started_at?{startedAt:item.delivery_started_at.toISOString()}:{}),...(item.delivery_completed_at?{completedAt:item.delivery_completed_at.toISOString()}:{}),...(item.acknowledged_at?{acknowledgedAt:item.acknowledged_at.toISOString()}:{}),...(item.settlement_basis?{settlementBasis:item.settlement_basis}:{}),holdDeadline:item.hold_deadline?.toISOString(),evidenceSource:item.delivery_evidence_version};}
export async function settleItem(c:DB,job:any,item:any,basis:'receipt'|'delivery_deadline'|'admin_settle'|'server_library',reason:string,actor?:string){
 if(item.state==='released'||BigInt(item.released_units)>0n||item.state==='settled')return false;
 if(basis!=='server_library'){
  const policy=(await c.query('SELECT delivery_policy_version FROM quotes WHERE id=$1',[job.quote_id])).rows[0];
  if(policy?.delivery_policy_version===LIBRARY_POLICY_VERSION)fail('CLOUD_PUBLICATION_REQUIRED',409,'云端任务只在结果保存到账户时结算');
 }
 const units=BigInt(item.quoted_units)-BigInt(item.settled_units);
 if(units>0n)await ledger(c,job.user_id,0n,-units,'settle','settle:'+item.id,reason,actor,job.id);
 await c.query("UPDATE job_items SET settled_units=quoted_units,state='settled',settlement_basis=$2,resolution_reason=$3 WHERE id=$1",[item.id,basis,reason]);
 return true;
}
export async function beginDelivery(jobId:string,itemId:string,userId:string,recordStart=true){return tx(async c=>{
 const job=(await c.query('SELECT * FROM jobs WHERE id=$1 AND user_id=$2 FOR UPDATE',[jobId,userId])).rows[0];if(!job)fail('NOT_FOUND',404);
 const item=(await c.query('SELECT * FROM job_items WHERE id=$1 AND job_id=$2 FOR UPDATE',[itemId,jobId])).rows[0];
 if(!item||!item.output_digest||!item.output_expires||item.output_expires<new Date()||!['available','settled','delivery_uncertain','delivery_review'].includes(item.state))fail('OUTPUT_EXPIRED',410,'输出已从临时内存释放');
 if(recordStart)await c.query("UPDATE job_items SET delivery_started_at=coalesce(delivery_started_at,now()),delivery_evidence_version=CASE WHEN delivery_evidence_version='legacy-unknown' THEN 'transport-v2' ELSE delivery_evidence_version END WHERE id=$1",[item.id]);
 return item;
 });}
const pendingFinishes=new Map<string,Promise<void>>();
export function finishDelivery(jobId:string,itemId:string){
 const operation=tx(async c=>{
  const job=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[jobId])).rows[0];if(!job)return;
  const item=(await c.query('SELECT * FROM job_items WHERE id=$1 AND job_id=$2 FOR UPDATE',[itemId,jobId])).rows[0];if(!item||!item.delivery_started_at)return;
  await c.query('UPDATE job_items SET transfer_complete=true,delivery_completed_at=coalesce(delivery_completed_at,now()) WHERE id=$1',[item.id]);
  // Released is irrevocable here: a late finish must never turn a refund into a new debit.
  if(item.state!=='released'&&item.state!=='settled'&&item.hold_deadline&&item.hold_deadline<=new Date())await settleItem(c,job,item,'delivery_deadline','已完整传输，交付确认期限届满结算');
 });
 pendingFinishes.set(itemId,operation);void operation.catch(()=>{console.error(JSON.stringify({event:'delivery_evidence_write_failed',jobId,itemId}));}).finally(()=>{if(pendingFinishes.get(itemId)===operation)pendingFinishes.delete(itemId);});return operation;
}
export async function awaitDeliveryFinish(itemId:string,jobId?:string,userId?:string){
 const operation=pendingFinishes.get(itemId);if(operation){try{await operation;}catch{fail('DELIVERY_EVIDENCE_PENDING',409,'交付证据正在核对，请稍后重试回执');}}
 // A receipt may arrive at a different API before the owning API commits its finish event.
 // Only wait for an owned transfer already known to have started; never manufacture completion.
 if(jobId&&userId)for(const delay of [0,20,40,80,160,320]){
  if(delay)await new Promise(resolve=>setTimeout(resolve,delay));
  const item=(await pool.query('SELECT i.transfer_complete,i.delivery_started_at FROM job_items i JOIN jobs j ON j.id=i.job_id WHERE i.id=$1 AND j.id=$2 AND j.user_id=$3',[itemId,jobId,userId])).rows[0];
  if(!item||item.transfer_complete||!item.delivery_started_at)return;
 }
}
export async function deadlineDisposition(c:DB,job:any,item:any){
 if(['settled','released'].includes(item.state)||!item.hold_deadline||item.hold_deadline>new Date())return 'unchanged';
 if(item.recoverable_operation)return 'unchanged';
 if(item.delivery_policy_version===LIBRARY_POLICY_VERSION){
  if(job.lease_owner&&job.lease_until&&new Date(job.lease_until)>new Date())return 'unchanged';
  if(hasDeliveryEvidence(item)){
   await c.query("UPDATE job_items SET state='delivery_review',review_required_at=coalesce(review_required_at,now()) WHERE id=$1 AND state<>'delivery_review'",[item.id]);
   return 'review';
  }
  return 'release';
 }
 if(item.transfer_complete||item.delivery_completed_at){await settleItem(c,job,item,'delivery_deadline','已完整传输，交付确认期限届满结算');return 'settled';}
 if(item.delivery_started_at||item.delivery_evidence_version==='legacy-unknown'){
  await c.query("UPDATE job_items SET state='delivery_review',review_required_at=coalesce(review_required_at,now()) WHERE id=$1",[item.id]);return 'review';
 }
 return 'release';
}
