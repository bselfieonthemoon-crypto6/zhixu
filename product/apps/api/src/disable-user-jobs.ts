import type {DB} from '@zhixu/db';
import {release} from './jobs.js';
import {refreshJobStatusLocked} from './worker-state.js';
// Caller holds the user row lock; lock each parent before its items.
export async function stopDisabledUserJobs(c:DB,userId:string){
 const jobs=(await c.query("SELECT * FROM jobs WHERE user_id=$1 AND status NOT IN ('succeeded','failed','partial','cancelled') ORDER BY id FOR UPDATE",[userId])).rows;
 for(const job of jobs){
  const items=(await c.query('SELECT * FROM job_items WHERE job_id=$1 ORDER BY id FOR UPDATE',[job.id])).rows;
  const pending=items.filter(i=>i.state==='pending');
  if(!pending.length&&!items.some(i=>i.state==='running'))continue;
  await c.query('UPDATE jobs SET cancel_requested=true,revision=revision+1 WHERE id=$1',[job.id]);job.cancel_requested=true;
  for(const item of pending){
   const dispatched=(await c.query("SELECT 1 FROM attempts WHERE item_id=$1 AND (estimated_cost_fen>0 OR status IN ('vision_dispatched','edit_dispatched','completed','uncertain')) LIMIT 1",[item.id])).rowCount;
   if(dispatched)await c.query("UPDATE job_items SET state='delivery_uncertain',safe_error='ACCOUNT_DISABLED' WHERE id=$1",[item.id]);
   else await release(c,job,item,'用户停用，释放未派发任务预占');
  }
  await refreshJobStatusLocked(c,job);
 }
}
