import {pool,type DB} from '@zhixu/db';
import {fail} from './security.js';

const minute=60_000;
const day=24*60*minute;
const GiB=1024**3;
type JobInput={inputId:string;bytes:number;mime:string};

function setting(name:string,fallback:number,min:number,max:number){
 const value=Number(process.env[name]??fallback);
 if(!Number.isSafeInteger(value)||value<min||value>max)throw new Error('Invalid '+name);
 return value;
}

export function queueDeadline(ready:boolean){
 const duration=ready?setting('DURABLE_QUEUE_WAIT_HOURS',72,1,168)*60*minute:60*minute;
 return new Date(Date.now()+duration);
}

export function initialHoldDeadline(deadline:Date){
 return new Date(deadline.getTime()+day);
}

export async function reserveQueueStorage(c:DB,inputs:JobInput[],maxJobBytes:number){
 const bytes=[...new Map(inputs.map(input=>[input.inputId,input.bytes])).values()].reduce((total,size)=>total+size,0);
 if(bytes>maxJobBytes)fail('INPUT_CAPACITY',413,'参考图总大小超出单任务上限，请压缩或减少图片后重试');
 const jobsLimit=setting('DURABLE_QUEUE_PENDING_LIMIT',6000,1,100000);
 const bytesLimit=setting('DURABLE_QUEUE_STORAGE_GIB',16,1,1024)*GiB;
 // Hold the reservation lock through insertion, away from image upload and execution.
 await c.query("SELECT pg_advisory_xact_lock(hashtextextended('durable-generation-admission',0))");
 const {rows:[usage]}=await c.query(`SELECT count(*) FILTER (WHERE status IN ('awaiting_upload','ready','queued')) AS pending,
  coalesce(sum(queue_input_bytes),0) AS bytes FROM jobs
  WHERE durable_queue AND (queue_input_bytes>0 OR status IN ('awaiting_upload','ready','queued'))`);
 if(Number(usage.pending)>=jobsLimit||Number(usage.bytes)+bytes>bytesLimit){
  fail('QUEUE_CAPACITY',503,'当前等待队列已满，请稍后重试。本次提交未预占积分');
 }
 return bytes;
}

export async function queuedInputIds(c:DB|typeof pool,jobId:string):Promise<Set<string>>{
 const result=await c.query('SELECT input_id FROM job_submission_inputs WHERE job_id=$1',[jobId]);
 return new Set(result.rows.map(row=>row.input_id));
}

export async function persistQueuedInput(c:DB,jobId:string,input:JobInput,bytes:Buffer){
 await c.query(`INSERT INTO job_submission_inputs(job_id,input_id,mime,content)
  VALUES($1,$2,$3,$4) ON CONFLICT(job_id,input_id) DO NOTHING`,[jobId,input.inputId,input.mime,bytes]);
}

export async function loadQueuedInputs(jobId:string){
 const result=await pool.query('SELECT input_id,mime,content FROM job_submission_inputs WHERE job_id=$1',[jobId]);
 return new Map<string,{mime:string;bytes:Buffer}>(result.rows.map(row=>[row.input_id,{mime:row.mime,bytes:row.content}]));
}

export async function clearQueuedInputs(c:DB,jobId:string){
 await c.query('DELETE FROM job_submission_inputs WHERE job_id=$1',[jobId]);
 await c.query('UPDATE jobs SET queue_input_bytes=0,queue_recognition=NULL WHERE id=$1',[jobId]);
}
