import {currentToolNames} from './tool-catalog.js';
import {outputLabelSql} from './output-label.js';
import {z} from 'zod';
import {pool} from '@zhixu/db';
import {jobViews} from './jobs.js';
import {fail} from './security.js';

const groups = {
 running:['awaiting_upload','ready','queued','running','delivering'],review:['reconciliation_required'],
 completed:['succeeded','partial'], failed:['failed'],cancelled:['cancelled'],
};
const filters=z.object({group:z.enum(['all','running','review','completed','failed','cancelled']).default('all'),
 work:z.guid().optional(),cursor:z.guid().optional(),limit:z.coerce.number().int().min(1).max(100).default(30)}).strict();

export function registerTaskCenter(route:any,user:any){
 route('GET','/studio-overview',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id;
  const {rows}=await pool.query(`SELECT
   (SELECT count(*)::int FROM generated_outputs g JOIN job_items i ON i.id=g.item_id WHERE g.user_id=$1 AND NOT g.trashed AND i.state='settled' AND i.kind='image') AS results,
   (SELECT count(*)::int FROM asset_collections WHERE user_id=$1 AND kind='style') AS styles,
   (SELECT count(*)::int FROM visible_asset_members m JOIN asset_collections c ON c.id=m.collection_id WHERE m.user_id=$1 AND c.kind='material') AS materials,
   (SELECT available_units FROM wallets WHERE user_id=$1) AS credits,
   (SELECT coalesce(json_agg(item ORDER BY created_at DESC,id DESC),'[]'::json) FROM
    (SELECT g.created_at,g.item_id AS id,json_build_object('id',g.item_id,'name',${outputLabelSql},'toolId',j.tool_id,'operation',j.operation) AS item
    FROM generated_outputs g JOIN job_items i ON i.id=g.item_id JOIN jobs j ON j.id=i.job_id WHERE g.user_id=$1 AND NOT g.trashed AND i.state='settled' AND i.kind='image'
    ORDER BY g.created_at DESC,g.item_id DESC LIMIT 4) recent) AS recent`,[owner]);
  const toolNames=await currentToolNames();
  return reply.header('Cache-Control','private, no-store').send({...rows[0],recent:rows[0].recent.map((row:{toolId:string})=>({...row,toolName:toolNames[row.toolId]}))});
 });
 route('GET','/task-center',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,q=filters.parse(req.query);
  const args:any[]=[owner],where=['j.user_id=$1'];
  if(q.group!=='all'){args.push(groups[q.group]);where.push('j.status=ANY($'+args.length+'::text[])');}
  if(q.work){args.push(q.work);where.push('j.work_instance_id=$'+args.length);}
  if(q.cursor){
   args.push(q.cursor);where.push('(j.created_at,j.id)<(SELECT created_at,id FROM jobs WHERE id=$'+args.length+' AND user_id=$1)');
  }
  args.push(q.limit+1);
  const page=await pool.query('SELECT j.* FROM jobs j WHERE '+where.join(' AND ')+' ORDER BY j.created_at DESC,j.id DESC LIMIT $'+args.length,args);
  const rows=page.rows.slice(0,q.limit);
  return reply.header('Cache-Control','private, no-store').send({items:await jobViews(rows,owner),nextCursor:page.rows.length>q.limit?rows.at(-1).id:null});
 });
 route('GET','/task-center/:id/parameters',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,id=z.guid().parse(req.params.id);
  const r=await pool.query(`SELECT q.plan->'spec' AS spec FROM jobs j JOIN quotes q ON q.id=j.quote_id AND q.user_id=j.user_id WHERE j.user_id=$1 AND j.id=$2`,[owner,id]);
  if(!r.rowCount)fail('NOT_FOUND',404);
  // Never expose the execution plan or provider configuration.
  const s=r.rows[0].spec??{};
  return reply.header('Cache-Control','private, no-store').send({mode:s.mode,parameters:s.parameters??{},regions:s.regions??[],inputs:(s.inputs??[]).map((i:any)=>({role:i.role,mime:i.mime,bytes:i.bytes}))});
 });
}
