import {resolveToolPrice} from './tool-pricing.js';
import type {PriceRule} from '@zhixu/contracts';
import {currentToolNames} from './tool-catalog.js';
import {validateOutputImage} from '@zhixu/providers-server';
import {release} from './jobs.js';
import {outputLabelSql} from './output-label.js';
import {reserveRestoreMetadata,hasRestoreMetadata,registerLegacyRestoreMetadata} from './legacy-restore.js';
import {previewImage} from './asset-preview.js';
import {z} from 'zod';
import {assignStyle,lockCollectionOwner} from './collections.js';
import {pool,tx,type DB} from '@zhixu/db';
import {hash,id,fail} from './security.js';
import {settleItem,LIBRARY_POLICY_VERSION} from './delivery.js';
import {acquireDownload} from './download-capacity.js';

export {LIBRARY_POLICY_VERSION} from './delivery.js';
export const purgePrerequisite='请先将图片移至回收站';
export const libraryPolicy={
 billingPolicyVersion:LIBRARY_POLICY_VERSION,chargeBasis:'server_library',
 storage:'account',settleOn:'durable_publication',
};

// Called after validating the result under the execution lease and locking the job and item.
// Keeping the bytes, item metadata and any charge in this transaction makes a retry atomic.
export async function publishOutput(c:DB,job:any,item:any,result:{bytes:Uint8Array;mime:string},metadata?:unknown){
 const quote=await c.query("SELECT delivery_policy_version,plan->'spec'->'outputSettings' AS settings FROM quotes WHERE id=$1",[job.quote_id]);
 const cloud=quote.rows[0]?.delivery_policy_version===LIBRARY_POLICY_VERSION;
 const bytes=Buffer.from(result.bytes.buffer,result.bytes.byteOffset,result.bytes.byteLength);
 const settings=quote.rows[0]?.settings;
 let mismatch=false;
 if(settings && item.kind==='image'){
  const {width,height}=await validateOutputImage(bytes,result.mime);
  // UHD 16:9 uses 3840x2160 (or its portrait rotation).
  const aspect=settings.aspectRatio==='auto'?(item.metadata?.resolvedMotherAspect??'auto'):settings.aspectRatio;
  const uhd=settings.resolution==='4K'&&['16:9','9:16'].includes(aspect);
  const minimum=uhd?3840:Number.parseInt(settings.resolution,10)*1024;
  const [w,h]=String(aspect).split(':').map(Number);
  const target=String(item.metadata?.expectedProviderCanvas??'').match(/^(\d{1,5})x(\d{1,5})$/);
  const [expectedWidth,expectedHeight]=target?.slice(1).map(Number)??[];
  const usesProviderCanvas=Boolean(expectedWidth&&expectedHeight);
  const ratio=usesProviderCanvas?expectedWidth!/expectedHeight!:settings.aspectRatio==='auto'&&job.tool_id==='swatch'?1:w/h;
  const undersized=usesProviderCanvas?width<expectedWidth!||height<expectedHeight!:Math.max(width,height)<minimum;
  mismatch=job.tool_id==='region'?(metadata as any)?.regionRenderUndersized===true:
   undersized || (Number.isFinite(ratio)&&Math.abs(width/height/ratio-1)>.02);
  metadata={...(item.metadata??{}),...(metadata && typeof metadata==='object'?metadata:{}),imageSpec:{width,height,mismatch}};
  if(mismatch)await release(c,job,item,'图片尺寸未达到所选规格，释放本项预占');
 }
 const nonce=id();
 await c.query('INSERT INTO generated_outputs(item_id,user_id,content,nonce,preview) VALUES($1,$2,$3,$4,$5)',
  [item.id,job.user_id,bytes,nonce,item.kind==='image'?await previewImage(bytes):null]);
 await c.query(`UPDATE job_items SET state='available',output_digest=$2,output_bytes=$3,output_mime=$4,
  output_expires=CASE WHEN $5 THEN NULL ELSE now()+interval '10 minutes' END,
  nonce_hash=$6,metadata=coalesce($7,metadata) WHERE id=$1`,
  [item.id,hash(bytes),bytes.length,result.mime,cloud,hash(nonce),metadata??null]);
 await c.query("UPDATE async_image_operations SET status='consumed',output_url_cipher=NULL WHERE item_id=$1 AND status NOT IN ('cancelled','expired','consumed')",[item.id]);
 if(mismatch){
  // Delivery is complete with a zero net charge. Keep the release ledger entry.
  await c.query("UPDATE job_items SET state='settled',resolution_reason='图片规格有偏差，已交付原图并释放预占' WHERE id=$1",[item.id]);
 }else if(cloud)await settleItem(c,job,item,'server_library','生成结果已保存到账户图库');
}

const rowSql=`SELECT g.item_id AS id,i.job_id,j.work_instance_id,j.tool_id,j.operation,${outputLabelSql} AS label,g.created_at,g.tags,g.pick_status,g.trashed,
 i.metadata->'imageSpec' AS image_spec,i.output_mime,i.output_bytes,i.output_digest,g.style_name,g.favorite,
 CASE
  WHEN j.tool_id='seamless-repeat' THEN COALESCE(repeat_quote.plan#>>'{spec,parameters,repeatType}','四方连续')
  WHEN j.tool_id='pattern-generate' AND repeat_quote.plan#>>'{spec,parameters,transfer}'='四方连续' THEN '四方连续'
  WHEN j.tool_id='pattern-extract' AND repeat_quote.plan#>>'{spec,parameters,extractMode}'='无缝平铺' THEN '四方连续'
 END AS repeat_type
 FROM generated_outputs g
 JOIN job_items i ON i.id=g.item_id JOIN jobs j ON j.id=i.job_id
 LEFT JOIN quotes repeat_quote ON repeat_quote.id=j.quote_id AND j.tool_id IN ('seamless-repeat','pattern-generate','pattern-extract')
 WHERE g.user_id=$1 AND j.user_id=$1 AND i.state='settled' AND i.kind='image'`;
const galleryOperations=['view','download','compare','history','style','material','metadata','pick','favorite','continue','adjust','preview_edit','preview_hd','trash','restore','purge'] as const;
type GalleryOperation=typeof galleryOperations[number];
function galleryRestriction(op:GalleryOperation,trashed:boolean){
 if(op==='restore'||op==='purge')return trashed?null:'请先移至回收站';
 if(trashed&&!['view','download','compare'].includes(op))return '请先还原图片';
 return null;
}
function galleryActions(r:any,rules:PriceRule[]){
 const actions:GalleryOperation[]=[],unavailableActions:Record<string,string>={};
 for(const op of galleryOperations){
  let reason=galleryRestriction(op,r.trashed);
  if(!reason&&(op==='preview_edit'||op==='preview_hd')){
   if(r.output_bytes>12*1024*1024)reason='图片超过模型输入的 12 MiB 上限';
   else if(!resolveToolPrice('elements',op,rules).rule?.enabled)reason='此功能暂未定价';
  }
  if(reason)unavailableActions[op]=reason;else actions.push(op);
 }
 return {actions,unavailableActions};
}
export async function requireGallerySource(owner:string,spec:{toolId:string;operation:string;inputs:{inputId:string;sha256:string}[]},db?:DB){
 if(spec.toolId!=='elements'||!['preview_edit','preview_hd'].includes(spec.operation))return;
 const input=spec.inputs[0];
 if(!input||!z.guid().safeParse(input.inputId).success)fail('NOT_FOUND',404,'找不到原图');
 const row=(await (db??pool).query(rowSql+' AND g.item_id=$2'+(db?' FOR SHARE OF g':''),[owner,input.inputId])).rows[0];
 if(!row||row.output_digest!==input.sha256)fail('NOT_FOUND',404,'找不到原图');
 const reason=galleryRestriction(spec.operation as GalleryOperation,row.trashed);
 if(reason)fail('GALLERY_ACTION_UNAVAILABLE',409,reason);
}
const record=(r:any,names:Record<string,string>,rules:PriceRule[])=>({id:r.id,jobId:r.job_id,workInstanceId:r.work_instance_id,toolId:r.tool_id,toolName:names[r.tool_id],operation:r.operation,
 label:r.label,createdAt:r.created_at.toISOString(),mime:r.output_mime,bytes:r.output_bytes,sha256:r.output_digest,...galleryActions(r,rules),
 ...(r.image_spec?{imageSpec:r.image_spec}:{}),
 ...(r.repeat_type?{repeatType:r.repeat_type}:{}),
 tags:r.tags,pickStatus:r.pick_status,trashed:r.trashed,styleName:r.style_name,favorite:r.favorite,contentPath:'/api/v1/gallery/'+r.id+'/content',previewPath:'/api/v1/gallery/'+r.id+'/preview'});
async function galleryRecords(rows:any[], db:DB|typeof pool=pool) {
 if (!rows.length) return [];
 const names=await currentToolNames(db);
 const price=(await db.query("SELECT rules FROM prices WHERE status='published' ORDER BY published_at DESC LIMIT 1")).rows[0];
 return rows.map(row=>record(row,names,price?.rules??[]));
}
const itemIdSchema=z.object({itemId:z.guid()});
const itemIdsSchema=z.array(z.guid().transform(value=>value.toLowerCase())).min(1).max(100);
const galleryOffset=z.coerce.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const versionQuery=z.object({offset:galleryOffset.default(0),limit:z.coerce.number().int().min(1).max(100).default(100)}).strict();
const querySchema=z.object({
 cursor:z.guid().optional(),offset:galleryOffset.optional(),
 limit:z.coerce.number().int().min(1).max(100).default(50),
 search:z.string().trim().max(100).optional(),toolId:z.string().max(40).optional(),since:z.string().datetime().optional(),pickStatus:z.enum(['pending','selected','revise']).optional(),
 trashed:z.enum(['true','false']).optional(),favorite:z.enum(['true','false']).optional(),archived:z.enum(['true','false']).optional(),
}).strict().refine(q=>q.offset===undefined||q.cursor===undefined,{message:'请选择一种分页方式'});

export function registerGalleryRoutes(route:any,user:any){
 registerLegacyRestoreMetadata(route,user);
 route('GET','/gallery',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,q=querySchema.parse(req.query);
  const args:any[]=[owner];let sql=rowSql;
  args.push(q.trashed==='true');sql+=' AND g.trashed=$'+args.length;
  if(q.search){args.push(q.search);sql+=` AND (strpos(lower(${outputLabelSql}),lower($${args.length}))>0 OR EXISTS(SELECT 1 FROM unnest(g.tags) AS t WHERE strpos(lower(t),lower($${args.length}))>0))`;}
  if(q.pickStatus){args.push(q.pickStatus);sql+=' AND g.pick_status=$'+args.length;}
  if(q.toolId){args.push(q.toolId);sql+=' AND j.tool_id=$'+args.length;}
  if(q.since){args.push(q.since);sql+=' AND g.created_at >= $'+args.length+'::timestamptz';}
  if(q.favorite!==undefined){args.push(q.favorite==='true');sql+=' AND g.favorite=$'+args.length;}
  if(q.archived!==undefined)sql+=' AND g.style_name IS '+(q.archived==='true'?'NOT NULL':'NULL');
  if(q.cursor){args.push(q.cursor);sql+=' AND (g.created_at,g.item_id)<(SELECT created_at,item_id FROM generated_outputs WHERE user_id=$1 AND item_id=$'+args.length+')';}
  args.push(q.limit+1);
  sql+=' ORDER BY g.created_at DESC,g.item_id DESC LIMIT $'+args.length;
  if(q.offset!==undefined){args.push(q.offset);sql+=' OFFSET $'+args.length;}
  // Check before listing: if the last image commits between the reads, the list includes it.
  const newest=!q.cursor&&!q.offset&&!q.search&&!q.toolId&&!q.since&&!q.pickStatus&&q.trashed!=='true'&&q.archived===undefined&&q.favorite===undefined;
  const pendingImages=newest&&(await pool.query(`SELECT EXISTS(SELECT 1 FROM jobs j
    WHERE j.user_id=$1 AND j.status IN ('awaiting_upload','ready','queued','running','delivering') AND EXISTS
     (SELECT 1 FROM job_items i WHERE i.job_id=j.id AND i.kind='image' AND i.state IN ('pending','running'))) AS pending`,[owner])).rows[0].pending;
  const {rows}=await pool.query(sql,args);
  const items=await galleryRecords(rows.slice(0,q.limit));
  return reply.header('Cache-Control','private, no-store').send({items,...(pendingImages?{pendingImages:true}:{}),nextCursor:rows.length>q.limit?items.at(-1)!.id:null});
 });
 const edit=z.object({
  styleName:z.string().trim().min(1).max(100).nullable().optional(),favorite:z.boolean().optional(),label:z.string().trim().min(1).max(100).optional(),
  tags:z.array(z.string().trim().min(1).max(50)).max(30).optional(),pickStatus:z.enum(['pending','selected','revise']).optional(),trashed:z.boolean().optional()
 }).strict().refine(o=>Object.keys(o).length>0);
 const update=async(owner:string,ids:string[],patch:z.infer<typeof edit>)=>tx(async c=>{
  await lockCollectionOwner(c,owner);
  for(const itemId of ids){
   const current=(await c.query(rowSql+' AND g.item_id=$2 FOR UPDATE OF g',[owner,itemId])).rows[0];
   if(!current)fail('NOT_FOUND',404);
   // Replaying a completed trash/restore is a no-op. Metadata must still be writable.
   for(const field of Object.keys(patch)){
    if(field==='trashed')continue;
    const op=field==='styleName'?'style':field==='pickStatus'?'pick':field==='favorite'?'favorite':'metadata';
    const reason=galleryRestriction(op,current.trashed);
    if(reason)fail('GALLERY_ACTION_UNAVAILABLE',409,reason);
   }
   if(patch.styleName!==undefined)await assignStyle(c,owner,itemId,patch.styleName);
   const changed=await c.query(`UPDATE generated_outputs g SET favorite=coalesce($3,favorite),display_name=coalesce($4,display_name),
    tags=coalesce($5::text[],tags),pick_status=coalesce($6,pick_status),trashed=coalesce($7,trashed)
    FROM job_items i WHERE g.user_id=$1 AND i.id=g.item_id AND g.item_id=$2 AND i.state='settled' AND i.kind='image'`,
    [owner,itemId,patch.favorite??null,patch.label??null,patch.tags??null,patch.pickStatus??null,patch.trashed??null]);
   if(!changed.rowCount)fail('NOT_FOUND',404);
  }
  return galleryRecords((await c.query(rowSql+' AND g.item_id=ANY($2::uuid[])',[owner,ids])).rows,c);
 });
 route('PATCH','/gallery/batch',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,{itemIds,changes}=z.object({itemIds:itemIdsSchema,changes:edit}).strict().parse(req.body);
  return reply.header('Cache-Control','private, no-store').send({items:await update(owner,[...new Set(itemIds)],changes)});
 });
 route('POST','/gallery/purge',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id;
  const request=z.object({itemIds:itemIdsSchema}).strict().parse(req.body);
  const ids=[...new Set(request.itemIds)];
  await tx(async c=>{
   // Serializes with recycle, restore, collection membership and legacy backup writes.
   await lockCollectionOwner(c,owner);
   const {rows}=await c.query(`SELECT i.id,i.gallery_purged_at,g.trashed
    FROM job_items i JOIN jobs j ON j.id=i.job_id
    LEFT JOIN generated_outputs g ON g.item_id=i.id AND g.user_id=j.user_id
    WHERE j.user_id=$1 AND i.kind='image' AND i.state='settled' AND i.id=ANY($2::uuid[])`,[owner,ids]);
   if(rows.length!==ids.length||rows.some(row=>!row.gallery_purged_at&&row.trashed===null))fail('NOT_FOUND',404);
   if(rows.some(row=>row.trashed===false))fail('IMAGE_NOT_TRASHED',409,purgePrerequisite);
   const pending=rows.filter(row=>!row.gallery_purged_at).map(row=>row.id);
   if(!pending.length)return;
   await c.query('UPDATE job_items SET gallery_purged_at=now() WHERE id=ANY($1::uuid[])',[pending]);
   // Cascading foreign keys remove item memberships and clear affected collection covers.
   await c.query('DELETE FROM generated_outputs WHERE user_id=$1 AND item_id=ANY($2::uuid[])',[owner,pending]);
  });
  return reply.header('Cache-Control','private, no-store').send({itemIds:ids});
 });
 route('PATCH','/gallery/:itemId',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,{itemId}=itemIdSchema.parse(req.params);
  return reply.header('Cache-Control','private, no-store').send((await update(owner,[itemId],edit.parse(req.body)))[0]);
 });
 route('GET','/gallery/:itemId/summary',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,{itemId}=itemIdSchema.parse(req.params);
  const {rows}=await pool.query(rowSql+' AND g.item_id=$2',[owner,itemId]);
  if(!rows[0])fail('NOT_FOUND',404);
  return reply.header('Cache-Control','private, no-store').send((await galleryRecords(rows))[0]);
 });
 route('GET','/gallery/:itemId/versions',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,{itemId}=itemIdSchema.parse(req.params);
  const q=versionQuery.parse(req.query);
  const source=(await pool.query(rowSql+' AND g.item_id=$2',[owner,itemId])).rows[0];
  if(!source)fail('NOT_FOUND',404);
  const reason=galleryRestriction('history',source.trashed);
  if(reason)fail('GALLERY_ACTION_UNAVAILABLE',409,reason);
  // The submitted spec already records the source item and hash. Reconstruct
  // edit branches without trusting names, inferred timestamps, or client labels.
  const {rows}=await pool.query(`WITH RECURSIVE edges AS MATERIALIZED (
    SELECT child.item_id AS child,parent.item_id AS parent
    FROM generated_outputs child JOIN job_items ci ON ci.id=child.item_id
    JOIN jobs j ON j.id=ci.job_id JOIN quotes q ON q.id=j.quote_id
    JOIN generated_outputs parent ON parent.user_id=child.user_id AND parent.item_id::text=q.plan#>>'{spec,inputs,0,inputId}'
    JOIN job_items pi ON pi.id=parent.item_id AND pi.output_digest=q.plan#>>'{spec,inputs,0,sha256}'
    WHERE child.user_id=$1 AND j.operation IN ('preview_edit','preview_hd') AND ci.state='settled'
   ), family(id) AS (
    SELECT item_id FROM generated_outputs WHERE user_id=$1 AND item_id=$2
    UNION SELECT CASE WHEN f.id=e.child THEN e.parent ELSE e.child END
    FROM family f JOIN edges e ON f.id=e.child OR f.id=e.parent
   ) `+rowSql+` AND g.item_id IN (SELECT id FROM family) AND g.trashed=false
   ORDER BY g.created_at DESC,g.item_id DESC LIMIT $3 OFFSET $4`,[owner,itemId,q.limit+1,q.offset]);
  if(!rows.length&&(q.offset===0||!(await pool.query('SELECT 1 FROM generated_outputs WHERE user_id=$1 AND item_id=$2',[owner,itemId])).rowCount))fail('NOT_FOUND',404);
  return reply.header('Cache-Control','private, no-store').send({items:await galleryRecords(rows.slice(0,q.limit)),hasMore:rows.length>q.limit});
 });
 const galleryFile=(small:boolean)=>async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,{itemId}=itemIdSchema.parse(req.params);
  acquireDownload(owner,reply,!small);
  const r=(await pool.query(`SELECT ${small?"coalesce(g.preview,g.content) AS content,CASE WHEN g.preview IS NOT NULL THEN 'image/webp' ELSE i.output_mime END AS output_mime":'g.content,i.output_mime'},i.output_digest FROM generated_outputs g
   JOIN job_items i ON i.id=g.item_id WHERE g.user_id=$1 AND g.item_id=$2 AND i.state='settled' AND i.kind='image'`,[owner,itemId])).rows[0];
  if(!r)fail('NOT_FOUND',404);
  if(!small)reply.header('X-Content-SHA256',r.output_digest);
  return reply.header('Cache-Control','private, no-store').header('X-Content-Type-Options','nosniff')
   .type(r.output_mime).send(r.content);
 }; 
 route('GET','/gallery/:itemId/content',galleryFile(false));
 route('GET','/gallery/:itemId/preview',galleryFile(true));
 route('PUT','/gallery/:itemId/restore',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,{itemId}=itemIdSchema.parse(req.params);
  const metadata=z.object({metadata:z.literal('1').optional()}).parse(req.query).metadata==='1';
  const restored=await tx(async c=>{
   await lockCollectionOwner(c,owner);
   const item=(await c.query(`SELECT i.output_bytes,i.output_digest,i.output_mime,i.gallery_purged_at,j.created_at FROM job_items i
    JOIN jobs j ON j.id=i.job_id WHERE i.id=$1 AND j.user_id=$2 AND i.state='settled' AND i.kind='image'
    FOR UPDATE OF i`,[itemId,owner])).rows[0];
   if(!item)fail('NOT_FOUND',404);
   if(item.gallery_purged_at)fail('IMAGE_PURGED',410,'图片已永久删除');
   const bytes=req.body;
   if(!Buffer.isBuffer(bytes)||bytes.length!==item.output_bytes||req.headers['content-type']!==item.output_mime||hash(bytes)!==item.output_digest)
    fail('OUTPUT_MISMATCH',422,'文件与原任务生成结果不一致');
   if(!(await c.query('SELECT 1 FROM generated_outputs WHERE item_id=$1 AND user_id=$2',[itemId,owner])).rowCount){
    const inserted=await c.query('INSERT INTO generated_outputs(item_id,user_id,content,created_at,preview) VALUES($1,$2,$3,$4,$5) RETURNING xmin::text AS version',
    [itemId,owner,bytes,item.created_at,await previewImage(bytes)]);
    if(metadata)await reserveRestoreMetadata(c,owner,itemId,inserted.rows[0].version);
   }
   return {...(await galleryRecords((await c.query(rowSql+' AND g.item_id=$2',[owner,itemId])).rows,c))[0],
    ...(metadata?{metadataPending:await hasRestoreMetadata(c,owner,itemId)}:{})};
  });
  return reply.header('Cache-Control','private, no-store').send(restored);
 });
}
