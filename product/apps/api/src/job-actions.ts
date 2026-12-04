import {STUDIO_TOOL_IDS,type PriceRule,type TaskSpec,type ToolId} from '@zhixu/contracts';
import {operationRegistry} from '@zhixu/workflows-server';
import {pool,type DB} from '@zhixu/db';
import {resolveToolPrice} from './tool-pricing.js';
import {canonical,fail,hash} from './security.js';
import {terminalJobStates} from './worker-state.js';

// New claims use exact item IDs. Unlinked pre-upgrade children conservatively
// claim the matching slot in an earlier batch with the same inputs and mode.
export const retryClaimSql = `CASE WHEN i.state IN ('failed','released') THEN EXISTS (
 SELECT 1 FROM jobs child JOIN quotes request ON request.id=child.quote_id
 WHERE child.user_id=parent.user_id AND child.work_instance_id=parent.work_instance_id
 AND child.status NOT IN ('failed','cancelled')
 AND (CASE WHEN coalesce(request.plan#>'{spec,followUp}',request.plan->'inferredFollowUp') IS NOT NULL THEN
   coalesce(request.plan#>>'{spec,followUp,jobId}',request.plan#>>'{inferredFollowUp,jobId}')=parent.id::text
   AND coalesce(request.plan#>'{spec,followUp,itemIds}',request.plan#>'{inferredFollowUp,itemIds}') ? i.id::text
 ELSE child.tool_id=parent.tool_id AND child.created_at>parent.created_at
   AND (child.operation IN ('retry','fill') OR (child.operation='generate' AND child.tool_id='look' AND request.plan#>>'{spec,mode}'='lookbook'))
   AND (request.plan#>'{spec,outputSelection}') ? i.item_key
   AND EXISTS(SELECT 1 FROM quotes source WHERE source.id=parent.quote_id
     AND source.plan#>'{spec,inputs}'=request.plan#>'{spec,inputs}'
     AND source.plan#>>'{spec,mode}'=request.plan#>>'{spec,mode}')
 END)
 AND NOT EXISTS (SELECT 1 FROM job_items result WHERE result.job_id=child.id
   AND result.item_key=i.item_key AND result.state IN ('released','failed'))
) ELSE false END AS retry_claimed`;

type Decision = {actions:string[],unavailableActions:Record<string,string>};
function decide(reasons:Record<string,string|null>):Decision {
 const actions:string[]=[],unavailableActions:Record<string,string>={};
 for(const [action,reason] of Object.entries(reasons)){
  if(reason)unavailableActions[action]=reason;
  else actions.push(action);
 }
 return {actions,unavailableActions};
}

type FollowUp=NonNullable<TaskSpec['followUp']>;
type LookbookMaster={itemId:string;sha256:string};
const studioIds=new Set<string>(STUDIO_TOOL_IDS);
type Pricing={rules:PriceRule[],visible:boolean,mode:string};
export function followUpPriceReason(tool:ToolId,mode:string,action:string,rules:PriceRule[]){
 const operations=action==='retry'&&tool==='look'&&mode==='lookbook'?['retry','generate']:[action];
 for(const operation of operations){
  const {rule}=resolveToolPrice(tool,operation,rules);
  if(!rule)return '此操作尚未定价';
  if(!rule.enabled)return '此操作已暂停提交';
 }
 return null;
}
function followUpRestriction(job:any,action:string,pricing?:Pricing){
 if(!operationRegistry[job.tool_id]?.includes(action))return '当前工具不支持此操作';
 if(pricing && !pricing.visible)return '此工具已下架';
 if(job.status==='reconciliation_required')return '请等待原任务核对完成';
 if(!terminalJobStates.has(job.status))return '请等待原任务结束';
 return pricing?followUpPriceReason(job.tool_id,pricing.mode,action,pricing.rules):null;
}

function itemRestriction(item:any){
 if(!['released','failed'].includes(item.state))return '仅未交付且已结束的项目可以重试';
 if(item.retry_claimed)return '此项目已有重试任务，请查看最新任务';
 return null;
}

export function jobItemActions(job:any,item:any,pricing?:Pricing){
 return decide({retry:followUpRestriction(job,'retry',pricing)??itemRestriction(item)});
}

export function jobActions(job:any,items:any[],pricing?:Pricing){
 const missing=items.filter(item=>!itemRestriction(item));
 const inactive=terminalJobStates.has(job.status)||job.status==='reconciliation_required';
 const cancel=job.cancel_requested?'已提交取消请求':inactive?'当前任务已结束或正在核对':
  job.status==='delivering'&&!items.some(item=>['pending','running'].includes(item.state))?'结果正在交付':null;
 const retry=missing.length?null:'没有可以重试的项目';
 return decide({
  cancel,
  resume:!job.cancel_requested&&['ready','awaiting_upload'].includes(job.status)?null:'当前任务无需继续提交',
  retry:followUpRestriction(job,'retry',pricing)??retry,
  fill:followUpRestriction(job,'fill',pricing)??retry,
  append:followUpRestriction(job,'append',pricing)??(job.tool_id==='swatch'&&missing.length?'请先补齐本批未完成的小样':null),
 });
}

function legacyAction(spec:TaskSpec):FollowUp['action']|undefined{
 switch(spec.operation){
  case 'append': case 'retry': case 'fill': return spec.operation;
  case 'generate': if(spec.toolId==='look' && spec.mode==='lookbook' && spec.outputSelection?.length)return 'retry';
 }
}
async function inferFollowUp(owner:string,spec:TaskSpec,db:typeof pool|DB){
 const action=legacyAction(spec);
 if(!action)return;
 const selection=spec.outputSelection??[];
 if(action==='append'?selection.length:!selection.length)
  fail('FOLLOW_UP_MISMATCH',409,'原任务的输出选择无效，请刷新后从任务记录进入');
 // Old Flutter copies the parent's mode, regions, inputs and parameters. Only
 // these tool-specific history and recovery fields are rebuilt by repeatJob.
 const rebuilt:string[]=[];
 if(action==='append'){
  if(['outfit','swatch','revision','knit'].includes(spec.toolId))rebuilt.push('history');
  if(spec.toolId==='outfit')rebuilt.push('acceptedHistory');
 }else if(spec.toolId==='outfit')rebuilt.push('retryOriginalHistory','retryPlans');
 else if(spec.toolId==='swatch')rebuilt.push('plans','materials');
 const candidates=await db.query(`SELECT j.id,ARRAY(SELECT i.id FROM job_items i
   WHERE i.job_id=j.id AND i.item_key=ANY($6::text[]) ORDER BY i.item_key) AS items
   FROM jobs j JOIN quotes q ON q.id=j.quote_id
   WHERE j.user_id=$1 AND j.work_instance_id=$2 AND j.tool_id=$3
    AND q.plan#>>'{spec,mode}'=$4 AND q.plan#>'{spec,inputs}'=$5::jsonb
    AND coalesce(q.plan#>'{spec,regions}','[]'::jsonb)=$7::jsonb
    AND ((q.plan#>'{spec,parameters}')-$8::text[])=($9::jsonb-$8::text[])
    AND NOT EXISTS (SELECT 1 FROM unnest($6::text[]) key WHERE NOT EXISTS
      (SELECT 1 FROM job_items i WHERE i.job_id=j.id AND i.item_key=key))
   LIMIT 2`,[owner,spec.workInstanceId,spec.toolId,spec.mode,JSON.stringify(spec.inputs),selection,JSON.stringify(spec.regions??[]),rebuilt,JSON.stringify(spec.parameters)]);
 if(candidates.rows.length!==1)fail('FOLLOW_UP_SOURCE_REQUIRED',409,'无法唯一确认原任务，请刷新后从任务记录进入');
 return {jobId:candidates.rows[0].id as string,action,itemIds:candidates.rows[0].items as string[]};
}

export async function retryWorkflowVersion(owner:string,spec:TaskSpec) {
 if(spec.operation!=='retry'||!studioIds.has(spec.toolId))return;
 if(spec.followUp?.action!=='retry')fail('FOLLOW_UP_SOURCE_REQUIRED',409,'请从原任务选择要重试的项目');
 const {rows:[source]}=await pool.query(`SELECT q.plan->>'version' AS version
   FROM jobs j JOIN quotes q ON q.id=j.quote_id WHERE j.id=$1 AND j.user_id=$2 AND j.tool_id=$3`,[spec.followUp!.jobId,owner,spec.toolId]);
 if(!source)fail('NOT_FOUND',404);
 if(!source.version)fail('FOLLOW_UP_SOURCE_REQUIRED',409,'原任务版本缺失，请重新创建任务');
 return source.version as string;
}

function retrySource(spec:TaskSpec){
 const {operation,outputSelection,followUp,...source}=spec;
 return source;
}

async function findLookbookMaster(c:DB|typeof pool,owner:string,parent:string,pinned?:LookbookMaster):Promise<LookbookMaster> {
 const {rows:[master]}=await c.query(`SELECT i.id,i.output_digest FROM job_items i
  JOIN jobs j ON j.id=i.job_id JOIN quotes q ON q.id=j.quote_id
  JOIN generated_outputs g ON g.item_id=i.id AND g.user_id=j.user_id AND g.trashed=false
  WHERE j.user_id=$1 AND j.tool_id='look' AND q.plan#>>'{spec,mode}'='lookbook'
   AND i.item_key='pose-1' AND i.state='settled' AND i.kind='image' AND i.output_digest IS NOT NULL
   AND (CASE WHEN $3::uuid IS NOT NULL THEN i.id=$3 AND i.output_digest=$4
    ELSE j.id=$2::uuid OR (coalesce(q.plan#>>'{spec,followUp,jobId}',q.plan#>>'{inferredFollowUp,jobId}')=($2::uuid)::text
      AND coalesce(q.plan#>>'{spec,followUp,action}',q.plan#>>'{inferredFollowUp,action}')='retry'
      AND (q.plan#>'{spec,outputSelection}') ? 'pose-1') END)
  ORDER BY (j.id=$2::uuid) DESC,j.created_at,i.id LIMIT 1`,[owner,parent,pinned?.itemId??null,pinned?.sha256??null]);
 if(!master)fail('LOOKBOOK_MASTER_UNAVAILABLE',409,'请先完成套图首张母图，再重试其他机位');
 return {itemId:master.id,sha256:master.output_digest};
}

export async function loadLookbookMaster(owner:string,binding:LookbookMaster){
 const {rows:[master]}=await pool.query(`SELECT g.content,i.output_mime FROM generated_outputs g
  JOIN job_items i ON i.id=g.item_id WHERE g.user_id=$1 AND g.item_id=$2 AND g.trashed=false
   AND i.item_key='pose-1' AND i.state='settled' AND i.kind='image' AND i.output_digest=$3`,[owner,binding.itemId,binding.sha256]);
 if(!master||hash(master.content)!==binding.sha256)fail('LOOKBOOK_MASTER_UNAVAILABLE',409,'套图母图已不可用，请重新生成');
 return {bytes:master.content as Uint8Array,mime:master.output_mime as string};
}

export async function requireJobFollowUp(owner:string,spec:TaskSpec,db?:DB,quotedLink?:FollowUp){
 const link=spec.followUp??quotedLink??await inferFollowUp(owner,spec,db??pool);
 if(!link)return;
 const client=db??pool;
 const result=await client.query('SELECT j.*,q.plan AS original_plan FROM jobs j JOIN quotes q ON q.id=j.quote_id WHERE j.id=$1 AND j.user_id=$2'+(db?' FOR UPDATE OF j':''),[link.jobId,owner]);
 const parent=result.rows[0];
 if(!parent)fail('NOT_FOUND',404);
 const lookbookRetry=link.action==='retry'&&spec.toolId==='look'&&spec.mode==='lookbook'&&spec.operation==='generate';
 if(parent.tool_id!==spec.toolId||parent.work_instance_id!==spec.workInstanceId||
    (spec.operation!==link.action&&!lookbookRetry))fail('FOLLOW_UP_MISMATCH',409,'操作与原任务不一致');
 if((lookbookRetry||spec.operation==='retry'&&studioIds.has(spec.toolId))&&
    (!parent.original_plan?.spec||canonical(retrySource(spec))!==canonical(retrySource(parent.original_plan.spec))))
  fail('FOLLOW_UP_MISMATCH',409,'重试必须使用原任务的素材和生成设置');
 const items=(await client.query(`SELECT i.id,i.item_key,i.state,${retryClaimSql}
   FROM job_items i JOIN jobs parent ON parent.id=i.job_id WHERE parent.id=$1`,[parent.id])).rows;
 const restriction=jobActions(parent,items).unavailableActions[link.action];
 if(restriction)fail('FOLLOW_UP_UNAVAILABLE',409,restriction);
 if(link.action==='append'){
  if(link.itemIds.length)fail('FOLLOW_UP_MISMATCH',409,'追加批次不能指定重试项目');
  return {link};
 }
 const selected=items.filter(item=>link.itemIds.includes(item.id));
 const keys=new Set(spec.outputSelection??[]);
 if(!selected.length||selected.length!==link.itemIds.length||keys.size!==selected.length||
    selected.some(item=>!keys.has(item.item_key)))fail('FOLLOW_UP_MISMATCH',409,'所选项目与原任务不一致');
 for(const item of selected){
  const reason=itemRestriction(item);
  if(reason)fail('FOLLOW_UP_UNAVAILABLE',409,reason);
 }
 return {link,...(lookbookRetry&&!keys.has('pose-1')?{
  lookbookMaster:await findLookbookMaster(client,owner,parent.id,parent.original_plan?.lookbookMaster),
 }:{})};
}
