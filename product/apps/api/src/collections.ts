import {outputLabelSql} from './output-label.js';
import {previewImage} from './asset-preview.js';
import {pool,tx,type DB} from '@zhixu/db';
import {validateImage} from '@zhixu/providers-server';
import {z} from 'zod';
import {hash,id,fail} from './security.js';
import {acquireDownload} from './download-capacity.js';

const statuses=['草稿','评审中','已定款','已归档'] as const;
const scopeIds=['all','favorite','recent'] as const;
const limits={name:100,category:50,code:50,season:50,customer:100,notes:2000,role:64,tagCount:30,tagLength:50,search:200};
const textField=(id:keyof typeof limits,label:string)=>({id,label,maxLength:limits[id]});
const nameField={...textField('name','名称'),required:true};
const tagField={id:'tags',label:'标签（逗号分隔）',type:'tags',maxItems:limits.tagCount,itemMaxLength:limits.tagLength};
const statusField={id:'status',label:'定款状态',type:'select',options:statuses,defaultValue:statuses[0]};
export function collectionForm(kind:'style'|'material'){
 return {
  fields:kind==='style'?[nameField,textField('category','分类'),textField('code','款号'),textField('season','季节'),
   textField('customer','客户'),textField('notes','备注'),statusField]:
   [nameField,{...textField('category','分类'),whenPopulated:true},textField('notes','备注')],
  memberFields:[nameField,textField('role','图片用途'),textField('category','素材类别'),tagField,textField('notes','素材备注')],
  searchMaxLength:limits.search,
  scopes:kind==='material'?scopeIds.map((id,i)=>({id,label:['全部','已收藏','最近使用'][i]})):[],
 };
}
export const collectionName=z.string().trim().min(1).max(limits.name);
export const collectionTags=z.array(z.string().trim().min(1).max(limits.tagLength)).max(limits.tagCount);
const name=collectionName;
const kind=z.enum(['style','material']);
const status=z.enum(statuses);
export const collectionDetails=z.object({
 code:z.string().max(limits.code),category:z.string().max(limits.category),season:z.string().max(limits.season),
 customer:z.string().max(limits.customer),notes:z.string().max(limits.notes),status,
}).partial().strict();
function validateBoardFields(kind:'style'|'material',values:Record<string,unknown>={},previous:Record<string,unknown>={}){
 const allowed=new Set(collectionForm(kind).fields.map(field=>field.id));
 for(const [key,value] of Object.entries(values)){
  if(!allowed.has(key)&&previous[key]!==value)fail('INVALID_COLLECTION_FIELD',422,'该分类不支持此字段');
 }
}
const page=z.object({cursor:z.guid().optional(),limit:z.coerce.number().int().min(1).max(100).default(50)});
const params=z.object({collection:z.guid(),member:z.guid().optional()});
const edited=z.object({name:name.optional(),details:collectionDetails.optional()}).strict();
const collectionColumns=`c.*,(SELECT count(*) FROM visible_asset_members WHERE collection_id=c.id) AS member_count,
   (SELECT id FROM visible_asset_members WHERE id=c.cover_member_id) AS visible_cover`;
const colView=(r:any)=>({id:r.id,name:r.name,kind:r.kind,details:r.details,coverId:r.visible_cover,count:Number(r.member_count),createdAt:r.created_at.toISOString()});
const scope=z.enum(scopeIds).default('all');
const memberDetails=z.object({favorite:z.boolean().optional(),category:z.string().trim().max(limits.category),tags:collectionTags,notes:z.string().trim().max(limits.notes)}).partial().strict();
const assetView=(r:any)=>({id:r.id,details:r.details??{},name:r.name,role:r.role,itemId:r.item_id,mime:r.mime,createdAt:r.created_at.toISOString()});
const membersSql=`SELECT m.id,m.name,m.role,m.item_id,m.created_at,m.details,coalesce(i.output_mime,f.mime) AS mime
 FROM visible_asset_members m LEFT JOIN job_items i ON i.id=m.item_id LEFT JOIN collection_files f
 ON f.user_id=m.user_id AND f.digest=m.file_digest WHERE m.user_id=$1 AND m.collection_id=$2`;

export async function lockCollectionOwner(c:DB,owner:string){
 await c.query('SELECT id FROM users WHERE id=$1 FOR UPDATE',[owner]);
}
async function owned(c:DB|typeof pool,owner:string,key:string){
 const row=(await c.query('SELECT * FROM asset_collections WHERE user_id=$1 AND id=$2',[owner,key])).rows[0];
 if(!row)fail('NOT_FOUND',404);
 return row;
}
async function asset(c:DB,owner:string,item:string){
 const r=(await c.query(`SELECT ${outputLabelSql} AS label,g.style_name FROM generated_outputs g JOIN job_items i ON i.id=g.item_id JOIN jobs j ON j.id=i.job_id
  WHERE g.user_id=$1 AND g.item_id=$2 AND NOT g.trashed AND i.state='settled' AND i.kind='image'`,[owner,item])).rows[0];
 if(!r)fail('NOT_FOUND',404);
 return r;
}
// Caller holds the owner's lock. A result has one primary style and can belong to many material boards.
export async function assignStyle(c:DB,owner:string,item:string,newName:string|null){
 const img=await asset(c,owner,item);
 let collection:string|null=null;
 if(newName!==null){
  collection=(await c.query(`INSERT INTO asset_collections(id,user_id,kind,name) VALUES($1,$2,'style',$3)
   ON CONFLICT(user_id,kind,name) DO UPDATE SET name=excluded.name RETURNING id`,[id(),owner,newName])).rows[0].id;
 }
 await c.query(`DELETE FROM asset_members m USING asset_collections c WHERE c.id=m.collection_id AND c.kind='style'
  AND m.user_id=$1 AND m.item_id=$2 AND m.collection_id IS DISTINCT FROM $3`,[owner,item,collection]);
 if(collection)await c.query(`INSERT INTO asset_members(id,collection_id,user_id,name,item_id) VALUES($1,$2,$3,$4,$5)
  ON CONFLICT(collection_id,item_id) DO NOTHING`,[id(),collection,owner,img.label,item]);
 await c.query('UPDATE generated_outputs SET style_name=$3 WHERE user_id=$1 AND item_id=$2',[owner,item,newName]);
}
async function cleanupFiles(c:DB,owner:string){
 await c.query(`DELETE FROM collection_files f WHERE f.user_id=$1 AND NOT EXISTS
  (SELECT 1 FROM asset_members m WHERE m.user_id=f.user_id AND m.file_digest=f.digest)`,[owner]);
}
function responsePage(rows:any[],limit:number,view:(row:any)=>any){
 const items=rows.slice(0,limit).map(view);
 return {items,nextCursor:rows.length>limit?items[items.length-1].id:null};
}
export function registerCollectionRoutes(route:any,user:any){
 const auth=async(req:any,reply:any)=>{
  reply.header('Cache-Control','private, no-store');
  return (await user(req)).subject_id as string;
 };
 route('GET','/collections',async(req:any,reply:any)=>{
  const owner=await auth(req,reply),q=page.extend({kind,scope,status:status.optional(),search:z.string().trim().max(limits.search).optional()}).strict().parse(req.query);
  const {rows}=await pool.query(`SELECT ${collectionColumns}
   FROM asset_collections c WHERE user_id=$1 AND kind=$2 AND ($3::uuid IS NULL OR (preset_priority,created_at,id)<
    (SELECT preset_priority,created_at,id FROM asset_collections WHERE user_id=$1 AND kind=$2 AND id=$3))
   AND ($7='all' OR EXISTS(SELECT 1 FROM visible_asset_members m WHERE m.collection_id=c.id AND (($7='favorite' AND m.details->>'favorite'='true') OR ($7='recent' AND m.details?'lastUsedAt')))) AND ($6::text IS NULL OR coalesce(c.details->>'status',$8)=$6) AND ($5::text IS NULL OR EXISTS(SELECT 1 FROM visible_asset_members m WHERE m.collection_id=c.id AND strpos(lower(concat_ws(' ',m.name,m.role,m.details->>'tags',m.details->>'category',m.details->>'notes')),lower($5))>0) OR strpos(lower(concat_ws(' ',c.name,c.details->>'code',c.details->>'customer',c.details->>'category',c.details->>'season',c.details->>'notes')),lower($5))>0) ORDER BY preset_priority DESC,created_at DESC,id DESC LIMIT $4`,[owner,q.kind,q.cursor??null,q.limit+1,q.search??null,q.status??null,q.scope,statuses[0]]);
  return {...responsePage(rows,q.limit,colView),form:collectionForm(q.kind)};
 });
 route('POST','/collections',async(req:any,reply:any)=>{
  const owner=await auth(req,reply),v=z.object({kind,name,details:collectionDetails.optional()}).strict().parse(req.body);
  validateBoardFields(v.kind,v.details);
  return tx(async c=>{
   await lockCollectionOwner(c,owner);
   const result=await c.query(`INSERT INTO asset_collections AS c (id,user_id,kind,name,details) VALUES($1,$2,$3,$4,$5) ON CONFLICT DO NOTHING RETURNING ${collectionColumns}`,[id(),owner,v.kind,v.name,v.details??{}]);
   if(!result.rowCount)fail('COLLECTION_EXISTS',409,'名称已存在');
   return colView(result.rows[0]);
  });
 });
 route('PATCH','/collections/:collection',async(req:any,reply:any)=>{
  const owner=await auth(req,reply),{collection}=params.parse(req.params),v=edited.parse(req.body);
  return tx(async c=>{
   await lockCollectionOwner(c,owner);const col=await owned(c,owner,collection);
   validateBoardFields(col.kind,v.details,col.details);
   if(v.name&&v.name!==col.name){
    const used=await c.query('SELECT 1 FROM asset_collections WHERE user_id=$1 AND kind=$2 AND name=$3',[owner,col.kind,v.name]);
    if(used.rowCount)fail('COLLECTION_EXISTS',409,'名称已存在');
    if(col.kind==='style')await c.query('UPDATE generated_outputs SET style_name=$3 WHERE user_id=$1 AND style_name=$2',[owner,col.name,v.name]);
   }
   const res=await c.query(`UPDATE asset_collections AS c SET name=coalesce($3,name),details=details||$4::jsonb WHERE user_id=$1 AND id=$2 RETURNING ${collectionColumns}`,[owner,collection,v.name,v.details??{}]);return colView(res.rows[0]);
  });
 });
 route('PATCH','/collections/:collection/cover',async(req:any,reply:any)=>{
  const owner=await auth(req,reply),{collection}=params.parse(req.params),{memberId}=z.object({memberId:z.guid()}).strict().parse(req.body);
  return tx(async c=>{
   await lockCollectionOwner(c,owner);
   const r=await c.query(`UPDATE asset_collections AS c SET cover_member_id=$3 WHERE user_id=$1 AND id=$2 AND kind='style'
    AND EXISTS(SELECT 1 FROM visible_asset_members WHERE user_id=$1 AND collection_id=$2 AND id=$3) RETURNING ${collectionColumns}`,[owner,collection,memberId]);
   if(!r.rowCount)fail('NOT_FOUND',404);return colView(r.rows[0]);
  });
 });
 route('DELETE','/collections/:collection',async(req:any,reply:any)=>{
  const owner=await auth(req,reply),{collection}=params.parse(req.params);
  await tx(async c=>{
   await lockCollectionOwner(c,owner);const col=await owned(c,owner,collection);
   if(col.kind==='style')await c.query('UPDATE generated_outputs SET style_name=NULL WHERE user_id=$1 AND style_name=$2',[owner,col.name]);
   await c.query('DELETE FROM asset_collections WHERE id=$1 AND user_id=$2',[collection,owner]);await cleanupFiles(c,owner);
  });return {ok:true};
 });
 route('GET','/collections/:collection/members',async(req:any,reply:any)=>{
  const owner=await auth(req,reply),{collection}=params.parse(req.params),q=page.extend({scope}).strict().parse(req.query);
  await owned(pool,owner,collection);
  const column=q.scope==='recent'?"(m.details->>'lastUsedAt')::timestamptz":"m.created_at";
  const {rows}=await pool.query(membersSql+` AND ($5='all' OR ($5='favorite' AND m.details->>'favorite'='true') OR ($5='recent' AND m.details?'lastUsedAt'))
    AND ($3::uuid IS NULL OR (${column},m.id)<(SELECT ${column},m.id FROM asset_members m WHERE m.user_id=$1 AND m.collection_id=$2 AND m.id=$3))
    ORDER BY ${column} DESC,m.id DESC LIMIT $4`,[owner,collection,q.cursor??null,q.limit+1,q.scope]);
  return responsePage(rows,q.limit,assetView);
 });
 route('POST','/collections/:collection/results',async(req:any,reply:any)=>{
  const owner=await auth(req,reply),{collection}=params.parse(req.params),v=z.object({itemIds:z.array(z.guid()).min(1).max(100)}).strict().parse(req.body);
  await tx(async c=>{
   await lockCollectionOwner(c,owner);const col=await owned(c,owner,collection);
   for(const item of new Set(v.itemIds)){
    if(col.kind==='style'){await assignStyle(c,owner,item,col.name);continue;}
    const img=await asset(c,owner,item);
    await c.query('INSERT INTO asset_members(id,user_id,collection_id,name,item_id) VALUES($1,$2,$3,$4,$5) ON CONFLICT(collection_id,item_id) DO NOTHING',[id(),owner,collection,img.label,item]);
   }
  });return {ok:true};
 });
 route('PUT','/collections/:collection/files/:digest',async(req:any,reply:any)=>{
  const owner=await auth(req,reply),{collection,digest}=params.extend({digest:z.string().regex(/^[0-9a-f]{64}$/)}).parse(req.params);
  const {name:label}=z.object({name}).strict().parse(req.query);
  const bytes=req.body,mime=req.headers['content-type'];
  await owned(pool,owner,collection);
  if(!Buffer.isBuffer(bytes)||hash(bytes)!==digest)fail('IMAGE_MISMATCH',422,'文件内容与摘要不符');
  try{await validateImage(bytes,mime);}catch{fail('INVALID_IMAGE',422,'请使用有效的 JPG、PNG 或 WebP 图片');}
  await tx(async c=>{
   await lockCollectionOwner(c,owner);await owned(c,owner,collection);
   if(!(await c.query('SELECT 1 FROM collection_files WHERE user_id=$1 AND digest=$2',[owner,digest])).rowCount){
    const used=(await c.query('SELECT coalesce(sum(octet_length(content)),0) AS bytes FROM collection_files WHERE user_id=$1',[owner])).rows[0].bytes;
    if(Number(used)+bytes.length>512*1024*1024)fail('COLLECTION_FULL',413,'上传素材空间已满（512 MiB）');
    await c.query('INSERT INTO collection_files(user_id,digest,mime,content,preview) VALUES($1,$2,$3,$4,$5)',[owner,digest,mime,bytes,await previewImage(bytes)]);
   }
   await c.query('INSERT INTO asset_members(id,user_id,collection_id,name,file_digest) VALUES($1,$2,$3,$4,$5) ON CONFLICT(collection_id,file_digest) DO NOTHING',[id(),owner,collection,label,digest]);
  });return {ok:true};
 });
 const memberFile=(small:boolean)=>async(req:any,reply:any)=>{
  const owner=await auth(req,reply),{collection,member}=params.parse(req.params);
  acquireDownload(owner,reply,!small);
  const r=(await pool.query(`SELECT ${small?"coalesce(o.preview,f.preview,o.content,f.content) AS content,CASE WHEN coalesce(o.preview,f.preview) IS NOT NULL THEN 'image/webp' ELSE coalesce(i.output_mime,f.mime) END AS mime":'coalesce(o.content,f.content) AS content,coalesce(i.output_mime,f.mime) AS mime'} FROM visible_asset_members m
   LEFT JOIN generated_outputs o ON o.item_id=m.item_id AND o.user_id=m.user_id LEFT JOIN job_items i ON i.id=o.item_id
   LEFT JOIN collection_files f ON f.user_id=m.user_id AND f.digest=m.file_digest WHERE m.user_id=$1 AND m.collection_id=$2 AND m.id=$3`,[owner,collection,member])).rows[0];
  if(!r?.content)fail('NOT_FOUND',404);return reply.header('X-Content-Type-Options','nosniff').type(r.mime).send(r.content);
 };
 route('GET','/collections/:collection/members/:member/content',memberFile(false));
 route('GET','/collections/:collection/members/:member/preview',memberFile(true));
 route('POST','/collections/:collection/members/:member/use',async(req:any,reply:any)=>{
  const owner=await auth(req,reply),{collection,member}=params.parse(req.params);
  const result=await pool.query(`UPDATE asset_members SET details=details||jsonb_build_object('lastUsedAt',now()) WHERE user_id=$1 AND collection_id=$2 AND id=$3 AND EXISTS(SELECT 1 FROM visible_asset_members WHERE id=$3)`,[owner,collection,member]);
  if(!result.rowCount)fail('NOT_FOUND',404);return {ok:true};
 });
 route('PATCH','/collections/:collection/members/:member',async(req:any,reply:any)=>{
  const owner=await auth(req,reply),{collection,member}=params.parse(req.params);
  const v=z.object({name:name.optional(),role:z.string().trim().max(limits.role).optional(),details:memberDetails.optional()}).strict().parse(req.body);
  const result=await pool.query('UPDATE asset_members SET name=coalesce($4,name),role=coalesce($5,role),details=details||$6::jsonb WHERE user_id=$1 AND collection_id=$2 AND id=$3',[owner,collection,member,v.name,v.role,v.details??{}]);
  if(!result.rowCount)fail('NOT_FOUND',404);return {ok:true};
 });
 route('DELETE','/collections/:collection/members/:member',async(req:any,reply:any)=>{
  const owner=await auth(req,reply),{collection,member}=params.parse(req.params);
  await tx(async c=>{
   await lockCollectionOwner(c,owner);const col=await owned(c,owner,collection);
   const res=await c.query('DELETE FROM asset_members WHERE user_id=$1 AND collection_id=$2 AND id=$3 RETURNING item_id',[owner,collection,member]);
   if(!res.rowCount)fail('NOT_FOUND',404);
   if(col.kind==='style'&&res.rows[0].item_id)await c.query('UPDATE generated_outputs SET style_name=NULL WHERE user_id=$1 AND item_id=$2 AND style_name=$3',[owner,res.rows[0].item_id,col.name]);
   await cleanupFiles(c,owner);
  });return {ok:true};
 });
}
