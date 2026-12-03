import {readDirectory,directoryEntries,directoryEntry,defaultDirectory,directoryParents,saveDirectory} from './tool-directory.js';
import {z} from 'zod';
import type {FastifyRequest} from 'fastify';
import {TOOL_IDS,type PriceRule,type ToolId} from '@zhixu/contracts';
import {pool,tx,type DB} from '@zhixu/db';
import {operationRegistry} from '@zhixu/workflows-server';
import {audit,fail} from './security.js';
import {toolPricing} from './tool-pricing.js';

export function catalogNames(directory:Awaited<ReturnType<typeof readDirectory>>) {
 const entries=directoryEntries(directory.categories);
 return Object.fromEntries(TOOL_IDS.map(id=>[id,directoryEntry(entries,id)!.name]));
}
export function orderedExecutionIds(directory:Awaited<ReturnType<typeof readDirectory>>) {
 return directory.categories.flatMap(group=>group.tools.flatMap(tool=>TOOL_IDS.filter(id=>(directoryParents[id]??id)===tool.id)));
}
export async function currentToolNames(db:DB|typeof pool=pool) {
 return catalogNames(await readDirectory(db));
}

export async function getToolVisibility() {
 const {rows}=await pool.query('SELECT tool_id FROM tool_visibility WHERE visible');
 return new Set<string>(rows.map(row=>row.tool_id));
}

function isGalleryEdit(toolId:ToolId,operation:string) {
 return toolId==='elements' && ['preview_hd','preview_edit'].includes(operation);
}

export function publicToolPrices(rules:PriceRule[],visible:ReadonlySet<string>,names:Record<string,string>=catalogNames(defaultDirectory)) {
 const priced=new Set(rules.map(rule=>rule.toolId));
 return TOOL_IDS.filter(id=>priced.has(id)).flatMap(id=>{
  const operations=toolPricing(id,rules).filter(op=>visible.has(id)||isGalleryEdit(id,op.operation));
  return operations.length?[{id,name:visible.has(id)?names[id]:'生成记录',operations}]:[];
 });
}

export async function requireVisibleTool(spec:{toolId:ToolId;operation:string}, transaction?:DB) {
 const {toolId,operation}=spec;
 // Gallery editing shares the elements billing namespace, but has its own entry point.
 if (isGalleryEdit(toolId,operation)) return;
 const sql='SELECT visible FROM tool_visibility WHERE tool_id=$1'+(transaction?' FOR SHARE':'');
 const {rows}=await (transaction??pool).query(sql,[toolId]);
 if (!rows[0]?.visible) fail('TOOL_HIDDEN',409,'此工具已下架，请返回工具目录选择其他工具');
}

type Dependencies = {
 route:(method:string,path:string,handler:(req:FastifyRequest)=>Promise<unknown>)=>unknown;
 admin:(req:FastifyRequest,permission:string,recent?:boolean)=>Promise<{subject_id:string}>;
 priceView:(price:any)=>unknown;
};
export function registerToolCatalog({route,admin,priceView}:Dependencies) {
 route('GET','/admin/tool-catalog',async req=>{
  await admin(req,'billing.read');
  const [directory,visible,published]=await Promise.all([readDirectory(),getToolVisibility(),pool.query("SELECT * FROM prices WHERE status='published' ORDER BY published_at DESC LIMIT 1")]);
  const price=published.rows[0];
  const names=catalogNames(directory);
  const ordered=orderedExecutionIds(directory);
  return {directory,tools:ordered.map(id=>({id,name:names[id],visible:visible.has(id),operations:operationRegistry[id],
   billableOperations:toolPricing(id,price?.rules??[])})),prices:price?priceView(price):null};
 });
 route('POST','/admin/tool-directory',async req=>{
  const actor=await admin(req,'prices.publish',true);
  return saveDirectory(actor.subject_id,req.body);
 });
 route('POST','/admin/tools/:id/visibility',async req=>{
  const actor=await admin(req,'prices.publish',true);
  const {id}=z.object({id:z.enum(TOOL_IDS)}).parse(req.params);
  const {visible,expectedVisible}=z.object({visible:z.boolean(),expectedVisible:z.boolean()}).strict().parse(req.body);
  return tx(async c=>{
   const {rows}=await c.query('SELECT visible FROM tool_visibility WHERE tool_id=$1 FOR UPDATE',[id]);
   if (!rows.length) fail('TOOL_NOT_CONFIGURED',409,'工具目录尚未初始化');
   if (rows[0].visible===visible) return {id,visible};
   if (rows[0].visible!==expectedVisible) fail('TOOL_VISIBILITY_CHANGED',409,'显示状态已更改，请刷新后确认');
   await c.query('UPDATE tool_visibility SET visible=$2 WHERE tool_id=$1',[id,visible]);
   await audit(c,actor.subject_id,'prices.publish',id,'tool-visibility',visible?'在前台显示工具':'从前台隐藏工具');
   return {id,visible};
  });
 });

}
