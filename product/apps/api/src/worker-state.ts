import {LIBRARY_POLICY_VERSION} from './delivery.js';
import {clearQueuedInputs} from './durable-queue.js';
import type {DB} from '@zhixu/db';
export const terminalJobStates=new Set(['succeeded','failed','partial','cancelled']);
export const terminalItemStates=new Set(['settled','released']);
export function workerCanMutate(job:any,owner:string|null,now=Date.now()){
 return !!owner&&job.lease_owner===owner&&!!job.lease_until&&new Date(job.lease_until).getTime()>now&&!job.cancel_requested&&['running','delivering'].includes(job.status);
}
export function resolutionEligibility(job:any,item:any,now=Date.now()){
 const deny=(reasonCode:string)=>({canRelease:false,canSettle:false,reasonCode});
 const cloud=item.delivery_policy_version===LIBRARY_POLICY_VERSION;
 if(item.recoverable_operation)return deny('operation_recoverable');
 if(item.state==='delivery_review'&&!cloud)return{canRelease:true,canSettle:true,reasonCode:'eligible_delivery_review'};
 if((item.state!=='delivery_uncertain'&&!(cloud&&item.state==='delivery_review'))||job.status!=='reconciliation_required'||BigInt(item.settled_units)>0n||BigInt(item.released_units)>0n)return deny('terminal_or_ineligible');
 if(job.lease_owner!==null||job.lease_until&&new Date(job.lease_until).getTime()>now)return deny('worker_active');
 if(item.delivery_evidence_version!=='transport-v2'||item.delivery_started_at||item.delivery_completed_at||item.acknowledged_at||item.transfer_complete)return deny('delivery_evidence_present');
 if(item.has_stored_output||[item.output_digest,item.output_bytes,item.output_mime,item.output_expires,item.nonce_hash].some(x=>x!==null&&x!==undefined))return deny('output_evidence_present');
 return{canRelease:true,canSettle:false,reasonCode:'eligible_uncertain_no_delivery'};
}
// Caller holds the parent row lock, then locks its items in the same order as delivery.
export async function refreshJobStatusLocked(c:DB,job:any){
 if(terminalJobStates.has(job.status))return job.status;
 const states=(await c.query('SELECT state FROM job_items WHERE job_id=$1 ORDER BY id FOR UPDATE',[job.id])).rows.map(x=>x.state);
 const needsReview=states.some(x=>['delivery_uncertain','delivery_review'].includes(x));
 // An uncertain item stays reserved while its siblings finish under the live lease.
 const liveBatchRemainder=states.includes('delivery_uncertain')&&!states.includes('delivery_review')&&!job.cancel_requested&&!!job.lease_owner&&!!job.lease_until&&new Date(job.lease_until).getTime()>Date.now()&&['running','delivering'].includes(job.status)&&states.some(x=>x==='pending'||x==='running');
 const status=(needsReview&&!liveBatchRemainder||job.cancel_requested&&states.some(x=>!terminalItemStates.has(x)))?'reconciliation_required':states.every(x=>x==='settled')?'succeeded':states.every(x=>terminalItemStates.has(x))?states.includes('settled')?'partial':job.cancel_requested?'cancelled':'failed':states.some(x=>x==='available')?'delivering':'running';
 await c.query('UPDATE jobs SET status=$2,revision=revision+1 WHERE id=$1',[job.id,status]);
 if(job.durable_queue&&terminalJobStates.has(status))await clearQueuedInputs(c,job.id);
 job.status=status;return status;
}
export function safeFailureCode(error:{code?:unknown;message?:unknown}){
 const code=typeof error.code==='string'&&(/^PROVIDER_[A-Z_]+$/.test(error.code)||['SUPPLIER_BUDGET_EXCEEDED','VARIANT_DEDUP_INSUFFICIENT','MASK_ASPECT_MISMATCH','PATTERN_SOURCE_COLOR_MISSING','PATTERN_REPEAT_DISCONTINUITY','TEXTILE_OUTPUT_TOO_LARGE'].includes(error.code))?error.code:'PROVIDER_FAILED';
 if(code==='PROVIDER_SCHEMA_MISMATCH'){const diagnostic=String(error.message??'').match(/^PROVIDER_SCHEMA_MISMATCH at (\$(?:\.[A-Za-z_][A-Za-z_0-9]*|\.\<unexpected\>|\[\d{1,4}\]){0,12}): (missing_required_property|unexpected_property|expected_object|expected_array|expected_string|expected_integer|expected_number|expected_boolean|expected_null|array_length|string_length|number_range|enum_mismatch|unsupported_type)$/);if(diagnostic)return code+':'+diagnostic[1]+':'+diagnostic[2];}
 const network=String(error.message??'').match(/\b(ECONNRESET|ETIMEDOUT|ENOTFOUND|EAI_AGAIN|ECONNREFUSED|ERR_TLS_CERT_ALTNAME_INVALID|CERT_HAS_EXPIRED|UNABLE_TO_VERIFY_LEAF_SIGNATURE|DEPTH_ZERO_SELF_SIGNED_CERT|SOCKET_TIMEOUT|REQUEST_ABORTED|REQUEST_DEADLINE|RESPONSE_TOO_LARGE|OTHER_NETWORK_ERROR)\b/)?.[1];
 return ['PROVIDER_UNCERTAIN','PROVIDER_TIMEOUT'].includes(code)&&network?code+':'+network:code;
}
