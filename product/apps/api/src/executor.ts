import {internalOrigin,allowedInternalOrigins} from './memory-routing.js';
import {fork,type ChildProcess} from 'node:child_process';
import {pool,tx} from '@zhixu/db';
import {arena,putRecognition,clearInputs,failWorkflowRun} from './jobs.js';
import {id} from './security.js';
import {temporaryReference,releaseReferences} from './provider-references.js';
import {executionLimits,localWorkerLimit} from './execution-settings.js';
import {supplierQueueAllowance} from './budget.js';
export async function claimQueued(node:string){return tx(async c=>{
 await c.query('SELECT pg_advisory_xact_lock(41804180)');
 const limits=await executionLimits(c);
 const active=Number((await c.query('SELECT count(*) FROM jobs WHERE lease_owner IS NOT NULL AND lease_until>now()')).rows[0].count);
 if(active>=limits.globalConcurrency)return null;
 const supplier=await supplierQueueAllowance(c,limits);
 const j=(await c.query(`SELECT j.*,jsonb_array_length(q.plan->'spec'->'inputs') AS input_count FROM jobs j JOIN quotes q ON q.id=j.quote_id LEFT JOIN execution_fairness f ON f.user_id=j.user_id
 WHERE j.status='queued' AND NOT j.cancel_requested
 AND ((j.durable_queue AND j.queue_expires_at>now()) OR
      (NOT j.durable_queue AND j.queued_at>now()-interval '10 minutes' AND j.execution_node=$1))
 AND (NOT j.durable_queue OR $3 OR coalesce(jsonb_array_length(q.plan->'capabilities'),0)=0)
 AND EXISTS(SELECT 1 FROM users u WHERE u.id=j.user_id AND u.status='active')
 AND (SELECT count(*) FROM jobs active WHERE active.user_id=j.user_id AND active.lease_owner IS NOT NULL AND active.lease_until>now())<$2
 ORDER BY f.last_started NULLS FIRST,j.queued_at,j.id FOR UPDATE OF j SKIP LOCKED LIMIT 1`,[node,limits.perUserConcurrency,supplier.available])).rows[0];
 if(!j)return null;const owner=id();
 await c.query("UPDATE jobs SET status='running',execution_node=$3,lease_owner=$2,lease_until=now()+interval '90 seconds',revision=revision+1 WHERE id=$1",[j.id,owner,node]);
 await c.query('INSERT INTO execution_fairness(user_id,last_started) VALUES($1,now()) ON CONFLICT(user_id) DO UPDATE SET last_started=excluded.last_started',[j.user_id]);
 return {id:j.id,owner,inputCount:j.input_count,...(j.durable_queue?{durable:true}:{})};
 });}
function send(child:ChildProcess,message:any){if(!child.connected)return false;try{child.send(message,error=>{if(error)child.kill();});return true;}catch{child.kill();return false;}}
export async function startExecutor({spawnWorker}:{spawnWorker?:()=>ChildProcess}={}){
 const node=id(),children=new Map<string,{child:ChildProcess;owner:string}>(),cleanups=new Map<string,Promise<void>>();let draining=false,busy=false;
 const localSlots=localWorkerLimit();
 allowedInternalOrigins();await pool.query("INSERT INTO executor_nodes(id,expires_at,endpoint) VALUES($1,now()+interval '90 seconds',$2)",[node,internalOrigin()]);
 async function launch(job:{id:string;owner:string;inputCount:number;durable?:boolean}){
  const data=arena.get(job.id);if(!job.durable&&!data&&job.inputCount!==0){await failWorkflowRun(job.id,job.owner,'INPUTS_UNAVAILABLE');await pool.query('UPDATE jobs SET lease_owner=NULL,lease_until=now() WHERE id=$1 AND lease_owner=$2',[job.id,job.owner]);return;}
  let child:ChildProcess;try{child=spawnWorker?spawnWorker():fork(new URL('./execution-worker.ts',import.meta.url),[],{execArgv:['--import','tsx'],serialization:'advanced',stdio:['ignore','ignore','inherit','ipc'],env:{...process.env,DB_POOL_MAX:'2'}});}catch{await failWorkflowRun(job.id,job.owner,'WORKER_START_FAILED');await pool.query('UPDATE jobs SET lease_owner=NULL,lease_until=now() WHERE id=$1 AND lease_owner=$2',[job.id,job.owner]);clearInputs(job.id);return;}
  children.set(job.id,{child,owner:job.owner});
  let done=false;
  child.on('message',(message:any)=>{
   if(message.type==='reference-create'){
    void temporaryReference(message.image,new Date(message.deadline),message.attempt).then(
     url=>send(child,{type:'reference-result',request:message.request,url}),
     ()=>send(child,{type:'reference-result',request:message.request})
    );
   }else if(message.type==='reference-release'){
    releaseReferences(message.attempt);
   }else if(message.type==='recognition'&&message.job===job.id){
    void (async()=>{const row=(await pool.query('SELECT j.lease_owner,j.cancel_requested,q.plan FROM jobs j JOIN quotes q ON q.id=j.quote_id WHERE j.id=$1',[job.id])).rows[0];if(row?.lease_owner!==job.owner||row.cancel_requested||row.plan?.spec?.toolId!=='knit'||row.plan.spec.mode==='creative')return;const ref=row.plan.spec.inputs.find((i:any)=>i.role==='refImage');if(ref?.sha256!==message.recognition?.sha256||!arena.has(job.id))return;putRecognition(job.id,message.recognition);})().catch(()=>{});
   }else if(message.type==='done')done=true;
  });
  const finish=async()=>{children.delete(job.id);if(!done)await failWorkflowRun(job.id,job.owner,'WORKER_INTERRUPTED');await pool.query('UPDATE jobs SET lease_owner=NULL,lease_until=now() WHERE id=$1 AND lease_owner=$2',[job.id,job.owner]);const a=arena.get(job.id);if(a){a.expires=Date.now()+600000;clearInputs(job.id);}if(!draining)void tick();};
  const cleanup=new Promise<void>(resolve=>{child.once('close',()=>{void finish().catch(()=>console.error(JSON.stringify({event:'worker_cleanup_failed',jobId:job.id}))).finally(()=>{cleanups.delete(job.id);resolve();});});});cleanups.set(job.id,cleanup);
  child.on('error',()=>{child.kill();});
  send(child,{type:'start',job:job.id,owner:job.owner,inputs:data?[...data.inputs]:[],recognition:data?.recognition});
 }
 async function tick(){if(busy||draining)return;busy=true;try{
  await pool.query("UPDATE executor_nodes SET expires_at=now()+interval '90 seconds' WHERE id=$1",[node]);
  for(const [jobId,{child}]of children){const j=(await pool.query('SELECT cancel_requested,lease_until FROM jobs WHERE id=$1',[jobId])).rows[0];if(j?.cancel_requested)send(child,{type:'cancel'});if(!j||new Date(j.lease_until)<new Date())child.kill('SIGKILL');else{const a=arena.get(jobId);if(a)a.expires=Date.now()+600000;}}
  while(children.size<localSlots&&!draining){const job=await claimQueued(node);if(!job)break;await launch(job);}
 }catch{console.error(JSON.stringify({event:'executor_tick_failed',node}));}finally{busy=false;}}
 const timer=setInterval(()=>void tick(),1000);timer.unref();
 const heartbeat=setInterval(()=>{void pool.query("UPDATE executor_nodes SET expires_at=now()+interval '90 seconds',draining=$2 WHERE id=$1",[node,draining]).catch(()=>console.error(JSON.stringify({event:'executor_heartbeat_failed',node})));},10000);heartbeat.unref();
 let drainOperation:Promise<void>|undefined;
 const drain=()=>drainOperation??=(async()=>{
  draining=true;clearInterval(timer);await pool.query('UPDATE executor_nodes SET draining=true WHERE id=$1',[node]);
  const duration=Number(process.env.EXECUTION_DRAIN_MS??30000);if(!Number.isInteger(duration)||duration<0||duration>900000)throw new Error('Invalid EXECUTION_DRAIN_MS');
  const deadline=Date.now()+duration;while((children.size||busy)&&Date.now()<deadline)await new Promise(r=>setTimeout(r,100));
  for(const {child}of children.values())child.kill('SIGTERM');
  const killTimer=setTimeout(()=>{for(const {child}of children.values())child.kill('SIGKILL');},3000);
  try{await Promise.all([...cleanups.values()]);}finally{clearTimeout(killTimer);}
 })();
 return {node,wake:()=>void tick(),drain,async close(){try{await drain();}finally{clearInterval(heartbeat);for(const {child}of children.values())child.kill('SIGTERM');await pool.query('UPDATE executor_nodes SET expires_at=now(),draining=true WHERE id=$1',[node]);}}};
}
