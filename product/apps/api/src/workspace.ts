import {z} from 'zod';
import {pool,tx,type DB} from '@zhixu/db';
import {lockableGeneFields,seriesGeneFields,STUDIO_TOOL_PAGES,TOOL_IDS} from '@zhixu/contracts';
import {validateImage} from '@zhixu/providers-server';
import {hash,fail,id} from './security.js';
import {acquireDownload} from './download-capacity.js';

const briefFields=STUDIO_TOOL_PAGES.find(p=>p.id==='series-design')!.fields.filter(f=>f.group==='设计 Brief');
type DesignKind='briefs'|'genes';
export function designResourceFields(kind:DesignKind){
 return (kind==='briefs'?briefFields:seriesGeneFields).map(f=>({...f,personalLock:kind==='genes'&&lockableGeneFields.some(lock=>lock.id===f.id)}));
}
export function designResourceActions(kind:DesignKind,preset:boolean){
 return ['view','apply','copy',...(!preset?['edit','delete']:[]),...(kind==='genes'?['setPersonalLocks']:[])];
}
function resourceView(kind:DesignKind,row:any){
 const isPreset=row.isPreset===true;
 return {...row,isPreset,actions:designResourceActions(kind,isPreset)};
}
const params=z.object({digest:z.string().regex(/^[a-f0-9]{64}$/)});
const update=z.object({revision:z.number().int().nonnegative(),draft:z.record(z.string(),z.unknown())}).strict();
async function lock(c:DB, owner:string){
 await c.query('INSERT INTO user_workspaces(user_id) VALUES($1) ON CONFLICT DO NOTHING',[owner]);
 return (await c.query('SELECT revision,draft FROM user_workspaces WHERE user_id=$1 FOR UPDATE',[owner])).rows[0];
}
function references(draft:unknown, matches=(value:string)=>/^[a-f0-9]{64}$/.test(value)){
 const refs=new Set<string>(), stack=[draft];
 let entries=0;
 while(stack.length){
  if(++entries>50000)fail('DRAFT_SIZE',413,'草稿内容过多');
  const v=stack.pop();
  if(typeof v==='string'){
   if(v.length>16384 || v.startsWith('data:image/'))fail('DRAFT_SIZE',413,'请通过图片接口上传');
   if(matches(v))refs.add(v);
  }else if(v&&typeof v==='object'){
   for(const [key,value] of Object.entries(v)){
    // Draft image notes also use the image id as an object key.
    if(matches(key))refs.add(key);
    stack.push(value);
   }
  }
 }
 return [...refs];
}
function isRecord(value:unknown):value is Record<string,unknown>{
 return value!==null && typeof value==='object' && !Array.isArray(value);
}

// Flutter v1 previously kept closed tabs, including their files and local task bindings.
// Other snapshot formats are opaque to this endpoint and keep their previous behavior.
function compactWorkspace(draft:unknown):Record<string,unknown>|undefined {
 if(!isRecord(draft) || draft.version!==1 || !Array.isArray(draft.pages))return;
 const oldPages:unknown[]=draft.pages;
 const open=(page:unknown)=>!isRecord(page) || page.closed!==true;
 const pages=oldPages.filter(open);
 const oldIndex=Number.isSafeInteger(draft.current)?Number(draft.current):0;
 const prior=Math.max(0,Math.min(oldIndex,oldPages.length));
 const current=Math.min(oldPages.slice(0,prior).filter(open).length,Math.max(0,pages.length-1));
 const closed=pages.length!==oldPages.length;
 const images=Array.isArray(draft.images)?draft.images:undefined;
 if(!closed && current===draft.current && !(pages.length===0 && images?.length))return;
 const result:Record<string,unknown>={...draft,pages,current};
 if(images && (closed || pages.length===0)){
  const ids=new Set(images.filter(isRecord).map(i=>i.id).filter((v):v is string=>typeof v==='string'));
  const used=new Set(references({...result,images:[]},value=>ids.has(value)));
  const retained=images.filter(i=>!isRecord(i) || typeof i.id!=='string' || used.has(i.id));
  if(!closed && current===draft.current && retained.length===images.length)return;
  result.images=retained;
 }
 return result;
}

export const unusedDraftFileHours=24;

function cleanUnusedDraftFiles(c:DB,owner:string,refs:string[]){
 return c.query("DELETE FROM workspace_files WHERE user_id=$1 AND stored_at<now()-$3::integer*interval '1 hour' AND digest<>ALL($2::text[])",[owner,refs,unusedDraftFileHours]);
}
async function writeWorkspace(c:DB,owner:string,draft:Record<string,unknown>,refs:string[]) {
 const {rows}=await c.query('UPDATE user_workspaces SET draft=$2,revision=revision+1 WHERE user_id=$1 RETURNING revision',[owner,draft]);
 await cleanUnusedDraftFiles(c,owner,refs);
 return rows[0].revision as number;
}

async function readWorkspace(owner:string) {
 const {rows}=await pool.query('SELECT revision,draft FROM user_workspaces WHERE user_id=$1',[owner]);
 const state=rows[0]??{revision:0,draft:null};
 const cleaned=compactWorkspace(state.draft);
 if(!cleaned)return state;
 return tx(async c=>{
  const latest=await lock(c,owner);
  // Recheck under the same lock used for saves and file reclamation.
  const draft=latest.revision===state.revision?cleaned:compactWorkspace(latest.draft);
  if(!draft)return latest;
  const revision=await writeWorkspace(c,owner,draft,references(draft));
  return {revision,draft};
 });
}

export function registerWorkspaceRoutes(route:any,user:any){
 const toolList=z.array(z.enum(TOOL_IDS)).max(TOOL_IDS.length);
 const favoriteChanges=z.object({add:toolList,remove:toolList}).strict().refine(b=>!b.add.some(id=>b.remove.includes(id)));
 async function favoriteTools(owner:string,c:Pick<DB,'query'>=pool){
  const {rows}=await c.query('SELECT tool_id FROM user_favorite_tools WHERE user_id=$1 ORDER BY added_at,tool_id',[owner]);
  return {tools:rows.map(r=>r.tool_id)};
 }
 const promptBody = z.object({name:z.string().trim().min(1).max(80), text:z.string().trim().min(1).max(20000)}).strict();
 route('GET','/me/prompt-library',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id;
  if(req.query?.page!==undefined){
   const {page,q}=z.object({page:z.coerce.number().int().min(1).max(10000),q:z.string().trim().max(200).default('')}).parse(req.query);
   const {rows}=await pool.query(
    'SELECT id,name,body AS text FROM user_prompt_library WHERE user_id=$1 AND strpos(lower(name || chr(32) || body),lower($2))>0 ORDER BY created_at DESC,id DESC LIMIT 21 OFFSET $3',
    [owner,q,(page-1)*20]);
   return reply.header('Cache-Control','private, no-store').send({items:rows.slice(0,20),hasNext:rows.length>20,page});
  }
  const {rows}=await pool.query('SELECT id,name,body AS text FROM user_prompt_library WHERE user_id=$1 ORDER BY created_at DESC,id DESC',[owner]);
  return reply.header('Cache-Control','private, no-store').send({items:rows});
 });
 route('POST','/me/prompt-library',async(req:any)=>{
  const owner=(await user(req)).subject_id;
  const {name,text}=promptBody.parse(req.body);
  return tx(async c=>{
   await c.query('SELECT id FROM users WHERE id=$1 FOR UPDATE',[owner]);
   const duplicate=await c.query('SELECT id,name,body AS text FROM user_prompt_library WHERE user_id=$1 AND name=$2 AND body=$3 LIMIT 1',[owner,name,text]);
   if(duplicate.rowCount) return duplicate.rows[0];
   const total=await c.query('SELECT count(*) FROM user_prompt_library WHERE user_id=$1',[owner]);
   if(Number(total.rows[0].count)>=200) fail('PROMPT_LIMIT',409,'提示词库已满，请移除不用的提示词');
   return (await c.query('INSERT INTO user_prompt_library(id,user_id,name,body) VALUES($1,$2,$3,$4) RETURNING id,name,body AS text',[id(),owner,name,text])).rows[0];
  });
 });
 route('PATCH','/me/prompt-library/:id',async(req:any)=>{
  const owner=(await user(req)).subject_id;
  const {name,text}=promptBody.parse(req.body);
  const result=await pool.query('UPDATE user_prompt_library SET name=$3,body=$4 WHERE user_id=$1 AND id=$2 RETURNING id,name,body AS text',[owner,z.guid().parse(req.params.id),name,text]);
  if(!result.rowCount) fail('NOT_FOUND',404);
  return result.rows[0];
 });
 route('DELETE','/me/prompt-library/:id',async(req:any)=>{
  const owner=(await user(req)).subject_id;
  await pool.query('DELETE FROM user_prompt_library WHERE user_id=$1 AND id=$2',[owner,z.guid().parse(req.params.id)]);
  return {ok:true};
 });
 const designKind=z.enum(['briefs','genes']);
 route('GET','/me/design-resources/:kind',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,kind=designKind.parse(req.params.kind);
  const q=z.object({page:z.coerce.number().int().min(1).max(100000).default(1),q:z.string().trim().max(200).default(''),includePresets:z.enum(['1']).optional()}).parse(req.query);
  const includePresets=q.includePresets==='1';
  const presetTable=kind==='genes'?'design_gene_presets':'design_brief_presets';
  const preferences=kind==='genes'
   ? ",coalesce((SELECT locks FROM user_gene_preferences WHERE user_id=$1 AND gene_id=resources.id),'{}'::jsonb) AS locks":'';
  const {rows}=await pool.query(`SELECT id,name,fields,preset AS "isPreset"${preferences} FROM (
    SELECT id,name,fields,false AS preset,0 AS display_order,updated_at FROM user_design_resources WHERE user_id=$1 AND kind=$2
    ${includePresets?'UNION ALL SELECT id,name,fields,true,display_order,NULL FROM '+presetTable:''}
   ) resources WHERE strpos(lower(name),lower($3))>0 OR EXISTS(SELECT 1 FROM jsonb_each_text(fields) f WHERE strpos(lower(f.value),lower($3))>0)
   ORDER BY preset,display_order,updated_at DESC,id DESC LIMIT 21 OFFSET $4`,[owner,kind,q.q,(q.page-1)*20]);
  return reply.header('Cache-Control','private, no-store').send({items:rows.slice(0,20).map(row=>resourceView(kind,row)),hasNext:rows.length>20,fields:designResourceFields(kind)});
 });
 const geneLockKey=z.string().refine(key=>lockableGeneFields.some(f=>f.id===key));
 route('PATCH','/me/design-resources/genes/:id/locks',async(req:any)=>{
  const owner=(await user(req)).subject_id,key=z.guid().parse(req.params.id);
  const {field,locked}=z.object({field:geneLockKey,locked:z.boolean()}).strict().parse(req.body);
  return tx(async c=>{
   const mine=await c.query("SELECT fields FROM user_design_resources WHERE id=$1 AND user_id=$2 AND kind='genes' FOR SHARE",[key,owner]);
   const gene=mine.rows[0]??(await c.query('SELECT fields FROM design_gene_presets WHERE id=$1',[key])).rows[0];
   if(!gene)fail('NOT_FOUND',404);
   if(!gene.fields[field])fail('INVALID_RESOURCE',422,'该基因未设置此项');
   const result=await c.query(`INSERT INTO user_gene_preferences(user_id,gene_id,locks) VALUES($1,$2,$3)
    ON CONFLICT(user_id,gene_id) DO UPDATE SET locks=user_gene_preferences.locks || excluded.locks RETURNING locks`,[owner,key,{[field]:locked}]);
   return result.rows[0];
  });
 });
 async function saveDesign(req:any,editing:boolean){
  const owner=(await user(req)).subject_id,kind=designKind.parse(req.params.kind);
  const {name,fields,locks}=z.object({name:z.string().trim().min(1).max(80),fields:z.record(z.string(),z.string().trim().min(1).max(2000)),locks:z.record(geneLockKey,z.boolean()).optional()}).strict().parse(req.body);
  const allowed=designResourceFields(kind);
  if(kind!=='genes'&&!Object.keys(fields).length)fail('INVALID_RESOURCE',422,'请至少填写一项设计内容');
  for(const [key,value] of Object.entries(fields)){
   const spec=allowed.find(f=>f.id===key);
   if(!spec || (spec.options && !spec.options.includes(value)))fail('INVALID_RESOURCE',422,'设计字段或选项无效');
  }
  const key=editing?z.guid().parse(req.params.id):id();
  const sql=editing?'UPDATE user_design_resources SET name=$4,fields=$5,updated_at=now() WHERE id=$1 AND user_id=$2 AND kind=$3':
   'INSERT INTO user_design_resources(id,user_id,kind,name,fields) VALUES($1,$2,$3,$4,$5)';
  if(locks&&(kind!=='genes'||editing))fail('INVALID_RESOURCE',422);
  return tx(async c=>{
   const result=await c.query(sql+' RETURNING id,name,fields',[key,owner,kind,name,fields]);
   if(!result.rowCount)fail('NOT_FOUND',404);
   if(locks)await c.query('INSERT INTO user_gene_preferences(user_id,gene_id,locks) VALUES($1,$2,$3)',[owner,key,locks]);
   return resourceView(kind,result.rows[0]);
  });
 }
 route('POST','/me/design-resources/:kind',(req:any)=>saveDesign(req,false));
 route('PATCH','/me/design-resources/:kind/:id',(req:any)=>saveDesign(req,true));
 route('DELETE','/me/design-resources/:kind/:id',async(req:any)=>{
  const owner=(await user(req)).subject_id,kind=designKind.parse(req.params.kind);
  return tx(async c=>{
   const key=z.guid().parse(req.params.id);
   const result=await c.query('DELETE FROM user_design_resources WHERE user_id=$1 AND kind=$2 AND id=$3',[owner,kind,key]);
   if(!result.rowCount)fail('NOT_FOUND',404);
   if(kind==='genes')await c.query('DELETE FROM user_gene_preferences WHERE user_id=$1 AND gene_id=$2',[owner,key]);
   return {ok:true};
  });
 });
 route('GET','/me/favorite-tools',async(req:any,reply:any)=>{
  const {subject_id}=await user(req);
  return reply.header('Cache-Control','private, no-store').send(await favoriteTools(subject_id));
 });
 route('PATCH','/me/favorite-tools',async(req:any,reply:any)=>{
  const {subject_id}=await user(req), changes=favoriteChanges.parse(req.body);
  const result=await tx(async c=>{
   await c.query('SELECT id FROM users WHERE id=$1 FOR UPDATE',[subject_id]);
   await c.query('DELETE FROM user_favorite_tools WHERE user_id=$1 AND tool_id=ANY($2::text[])',[subject_id,changes.remove]);
   await c.query('INSERT INTO user_favorite_tools(user_id,tool_id) SELECT $1,unnest($2::text[]) ON CONFLICT DO NOTHING',[subject_id,changes.add]);
   return favoriteTools(subject_id,c);
  });
  return reply.header('Cache-Control','private, no-store').send(result);
 });
 route('GET','/workspace',async(req:any,reply:any)=>{
  const id=(await user(req)).subject_id;
  return reply.header('Cache-Control','private, no-store').send(await readWorkspace(id));
 });
 route('PUT','/workspace',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id, b=update.parse(req.body);
  if(Buffer.byteLength(JSON.stringify(b.draft))>1024*1024)fail('DRAFT_SIZE',413,'草稿内容过多');
  const submittedRefs=references(b.draft);
  const draft=compactWorkspace(b.draft)??b.draft;
  const refs=draft===b.draft?submittedRefs:references(draft);
  const revision=await tx(async c=>{
   const state=await lock(c,owner);
   if(state.revision!==b.revision)fail('DRAFT_CONFLICT',409,'另一台设备已更新工作页，请重新加载后再保存');
   return writeWorkspace(c,owner,draft,refs);
  });
  return reply.header('Cache-Control','private, no-store').send({revision});
 });
 route('PUT','/workspace/files/:digest',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,{digest}=params.parse(req.params), bytes=req.body;
  const mime=req.headers['content-type'];
  if(!Buffer.isBuffer(bytes)||!['image/png','image/jpeg','image/webp'].includes(mime)||hash(bytes)!==digest)fail('IMAGE_MISMATCH',422,'文件与图片摘要不匹配');
  try{await validateImage(bytes,mime);}catch{fail('INVALID_IMAGE',422,'图片格式或尺寸不受支持');}
  await tx(async c=>{
   const state=await lock(c,owner);
   const exists=await c.query('UPDATE workspace_files SET stored_at=now() WHERE user_id=$1 AND digest=$2',[owner,digest]);
   if(exists.rowCount)return;
   await cleanUnusedDraftFiles(c,owner,references(state.draft));
   const {rows}=await c.query('SELECT coalesce(sum(octet_length(content)),0) AS used FROM workspace_files WHERE user_id=$1',[owner]);
   if(Number(rows[0].used)+bytes.length>512*1024*1024)fail('WORKSPACE_FULL',413,'工作页原图空间已满');
   await c.query('INSERT INTO workspace_files(user_id,digest,mime,content) VALUES($1,$2,$3,$4)',[owner,digest,mime,bytes]);
  });
  return reply.header('Cache-Control','private, no-store').send({digest});
 });
 route('GET','/workspace/files/:digest',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,{digest}=params.parse(req.params);
  acquireDownload(owner,reply);
  const row=(await pool.query('SELECT mime,content FROM workspace_files WHERE user_id=$1 AND digest=$2',[owner,digest])).rows[0];
  if(!row)fail('NOT_FOUND',404);
  return reply.header('Cache-Control','private, no-store').header('X-Content-Type-Options','nosniff').type(row.mime).send(row.content);
 });
}
