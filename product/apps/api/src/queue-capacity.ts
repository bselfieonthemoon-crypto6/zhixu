import {pool,type DB} from '@zhixu/db';
import {executionLimits,localWorkerLimit} from './execution-settings.js';
import {transientUsage,arena} from './jobs.js';
import {fail} from './security.js';
export const QUEUE_WINDOW_SECONDS=600;
export const overloadCounters={admissionRejections:0,uploadRejections:0};
function integer(name:string,fallback:number,min:number,max:number){const n=Number(process.env[name]??fallback);if(!Number.isSafeInteger(n)||n<min||n>max)throw new Error('Invalid '+name);return n;}
export function capacityPolicy(){return {globalPendingLimit:integer('EXECUTION_GLOBAL_PENDING_LIMIT',64,1,100000),nodePendingLimit:integer('EXECUTION_NODE_PENDING_LIMIT',16,1,10000),estimatedJobSeconds:integer('EXECUTION_ESTIMATED_JOB_SECONDS',180,1,3600),memoryReservePercent:integer('TRANSIENT_CAPACITY_RESERVE_PERCENT',50,10,90)};}
// Same lock as executor claims; admissions across API processes cannot oversubscribe a shared queue.
export async function lockAdmission(c:DB){await c.query('SELECT pg_advisory_xact_lock(41804180)');}
export async function capacitySnapshot(node:string,c:DB|typeof pool=pool,excludeJob?:string,user?:string){
 const policy=capacityPolicy(),limits=await executionLimits(c),memory=transientUsage();
 const row=(await c.query(`SELECT count(*) FILTER(WHERE j.status IN ('awaiting_upload','ready','queued')) AS pending,
 count(*) FILTER(WHERE j.status='queued') AS queued,
 count(*) FILTER(WHERE j.lease_owner IS NOT NULL AND j.lease_until>now()) AS running,
 count(*) FILTER(WHERE j.execution_node=$1 AND j.status IN ('awaiting_upload','ready','queued')) AS node_pending,
 count(*) FILTER(WHERE j.execution_node=$1 AND j.lease_owner IS NOT NULL AND j.lease_until>now()) AS node_running,
 count(*) FILTER(WHERE j.user_id=$3 AND j.status IN ('awaiting_upload','ready','queued')) AS user_pending,
 count(*) FILTER(WHERE j.user_id=$3 AND j.lease_owner IS NOT NULL AND j.lease_until>now()) AS user_running,
 coalesce(sum((SELECT coalesce(sum(CASE WHEN (v->>'bytes') ~ '^[0-9]+$' THEN (v->>'bytes')::numeric ELSE 0 END),0) FROM jsonb_array_elements(coalesce(q.plan->'spec'->'inputs','[]'::jsonb)) v)) FILTER(WHERE j.execution_node=$1 AND j.status IN ('awaiting_upload','ready','queued','running')),0) AS input_bytes, array_agg(j.id) FILTER(WHERE j.execution_node=$1 AND j.status IN ('awaiting_upload','ready','queued','running')) AS reserved_jobs
 FROM jobs j JOIN quotes q ON q.id=j.quote_id WHERE j.status IN ('awaiting_upload','ready','queued','running','delivering') AND ($2::uuid IS NULL OR j.id<>$2)`,[node,excludeJob??null,user??null])).rows[0];
 const pending=Number(row.pending),queued=Number(row.queued),running=Number(row.running),nodePending=Number(row.node_pending),inputBytes=Number(row.input_bytes),nodeRunning=Number(row.node_running),userPending=Number(row.user_pending),userRunning=Number(row.user_running);
 const inputBudget=Math.floor(memory.totalLimit*(100-policy.memoryReservePercent)/100);
 // Planned bytes reserve space before any upload. Actual retained outputs also consume the shared arena.
 const reservedJobs=new Set(row.reserved_jobs??[]);let unmatchedInputs=0;for(const [job,a]of arena)if(!reservedJobs.has(job))for(const image of a.inputs.values())unmatchedInputs+=image.bytes.length;
 const reservedBytes=inputBytes+unmatchedInputs+memory.outputBytes;
 const slots=Math.min(limits.globalConcurrency,localWorkerLimit()),waves=Math.max(0,Math.floor((QUEUE_WINDOW_SECONDS-1)/policy.estimatedJobSeconds));
 const globalPendingLimit=Math.min(policy.globalPendingLimit,Math.max(0,(waves+1)*limits.globalConcurrency-running)),nodePendingLimit=Math.min(policy.nodePendingLimit,Math.max(0,(waves+1)*slots-nodeRunning)),userPendingLimit=Math.min(limits.perUserQueued+limits.perUserConcurrency,Math.max(0,(waves+1)*Math.min(limits.perUserConcurrency,slots)-userRunning));
 const estimatedWaitSeconds=Math.max(Math.floor((pending+running)/limits.globalConcurrency),Math.floor((nodePending+nodeRunning)/slots),...(user?[Math.floor((userPending+userRunning)/Math.min(limits.perUserConcurrency,slots))]:[]))*policy.estimatedJobSeconds;
 const accepting=pending<globalPendingLimit&&nodePending<nodePendingLimit&&(!user||userPending<userPendingLimit)&&reservedBytes<inputBudget;
 return {overload:{...overloadCounters},accepting,retryAfterSeconds:5,pending,queued,running,nodePending,estimatedWaitSeconds,queueExpiresSeconds:QUEUE_WINDOW_SECONDS,limits:{globalPending:globalPendingLimit,nodePending:nodePendingLimit,userPending:userPendingLimit,globalConcurrency:limits.globalConcurrency,localWorkers:slots},memory:{reservedBytes,inputBudget,jobInputLimit:Math.min(Math.floor(memory.jobLimit*(100-policy.memoryReservePercent)/100),inputBudget)}};
}
export async function admitJob(c:DB,node:string,inputs:{inputId:string;bytes:number}[],excludeJob?:string,user?:string){
 await lockAdmission(c);const snapshot=await capacitySnapshot(node,c,excludeJob,user);
 const unique=new Map(inputs.map(i=>[i.inputId,i.bytes])),bytes=[...unique.values()].reduce((n,b)=>n+b,0);
 if(bytes>snapshot.memory.jobInputLimit)fail('INPUT_CAPACITY',413,excludeJob?'参考图超过当前节点容量，请取消已有任务释放预占，压缩图片后重试':'参考图总大小超过单任务临时容量，请压缩图片后重试；未预占积分');
 if(!snapshot.accepting||snapshot.memory.reservedBytes+bytes>snapshot.memory.inputBudget){overloadCounters.admissionRejections++;fail('QUEUE_CAPACITY',503,excludeJob?'当前图片节点繁忙，请稍后继续上传，已有任务无需重复创建':'当前生成任务较多，暂未接单，也未预占积分，请稍后重试');}
 return snapshot;
}
export async function queueViews(jobs:any[]){
 const queued=jobs.filter(j=>j.status==='queued'),result=new Map<string,{ahead:number;estimatedWaitSeconds:number;expiresAt:string;estimateOnly:true}>();if(!queued.length)return result;
 const limits=await executionLimits(),seconds=capacityPolicy().estimatedJobSeconds,slots=Math.min(limits.globalConcurrency,localWorkerLimit());
 const rows=(await pool.query(`SELECT target.id,count(earlier.id) AS ahead,count(earlier.id) FILTER(WHERE earlier.user_id=target.user_id) AS user_ahead,(SELECT count(*) FROM jobs active WHERE active.execution_node=target.execution_node AND active.lease_owner IS NOT NULL AND active.lease_until>now()) AS running,(SELECT count(*) FROM jobs active WHERE active.user_id=target.user_id AND active.lease_owner IS NOT NULL AND active.lease_until>now()) AS user_running FROM jobs target LEFT JOIN jobs earlier ON earlier.status='queued' AND earlier.execution_node=target.execution_node AND (earlier.queued_at,earlier.id)<(target.queued_at,target.id) WHERE target.id=ANY($1::uuid[]) GROUP BY target.id`,[queued.map(j=>j.id)])).rows;
 const aheadById=new Map(rows.map(r=>[r.id,Number(r.ahead)])),runningById=new Map(rows.map(r=>[r.id,Number(r.running)])),userWaitingById=new Map(rows.map(r=>[r.id,Number(r.user_ahead)+Number(r.user_running)]));
 for(const job of queued)result.set(job.id,{ahead:aheadById.get(job.id)??0,estimatedWaitSeconds:Math.max(Math.floor(((aheadById.get(job.id)??0)+(runningById.get(job.id)??0))/slots),Math.floor((userWaitingById.get(job.id)??0)/Math.min(limits.perUserConcurrency,slots)))*seconds,expiresAt:new Date(new Date(job.queued_at).getTime()+QUEUE_WINDOW_SECONDS*1000).toISOString(),estimateOnly:true});
 return result;
}
