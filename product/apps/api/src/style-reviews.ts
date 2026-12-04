import {randomBytes} from 'node:crypto';
import {z} from 'zod';
import {pool,tx,type DB} from '@zhixu/db';
import {assignStyle,collectionName,lockCollectionOwner} from './collections.js';
import {acquireDownload} from './download-capacity.js';
import {fail,id} from './security.js';

const uuid=z.guid();
const proposal=z.object({requestId:uuid,name:collectionName,candidates:z.array(uuid).min(2).max(4),
 winner:uuid.nullable(),keep:z.string().trim().max(600)}).strict();
const feedback=z.object({requestId:uuid,choice:uuid,reviewer:z.string().trim().max(60),
 annotations:z.array(z.object({image:uuid,x:z.number().min(0).max(1),y:z.number().min(0).max(1),
 text:z.string().trim().min(1).max(500)}).strict()).max(16)}).strict();

async function ownedReview(c:DB,owner:string,key:string){
 const {rows:[r]}=await c.query(`SELECT r.* FROM style_reviews r JOIN asset_collections s ON s.id=r.style_id
 WHERE r.id=$1 AND s.user_id=$2`,[key,owner]);
 if(!r)fail('NOT_FOUND',404);return r;
}
const shareLookup=`FROM style_review_links l JOIN style_reviews r ON r.id=l.review_id
 JOIN asset_collections s ON s.id=r.style_id WHERE l.token=$1 AND NOT l.revoked AND l.expires_at>now()`;
const shareKey=z.string().regex(/^[0-9a-f]{48}$/);
async function shared(c:DB|typeof pool,token:string,lock=false){
 const {rows:[r]}=await c.query('SELECT l.id,l.expires_at,r.candidates,s.user_id,s.name,r.version '+shareLookup+
  (lock?' FOR UPDATE OF l':''),[shareKey.parse(token)]);
 if(!r)fail('SHARE_UNAVAILABLE',404,'链接已失效');return r;
}
async function available(c:DB|typeof pool,owner:string,ids:string[]){
 return (await c.query('SELECT item_id FROM generated_outputs WHERE user_id=$1 AND item_id=ANY($2::uuid[]) AND NOT trashed',[owner,ids])).rows.map(r=>r.item_id);
}
export function registerStyleReviews(route:any,user:any){
 const owner=async(req:any)=>(await user(req)).subject_id;
 route('POST','/style-reviews',async(req:any)=>{
  const u=await owner(req),v=proposal.parse(req.body);
  if(new Set(v.candidates).size!==v.candidates.length||(v.winner&&!v.candidates.includes(v.winner)))fail('INVALID_SELECTION',400,'请选择不同的候选图');
  return tx(async c=>{
   await lockCollectionOwner(c,u);
   const prior=(await c.query('SELECT r.*,s.name FROM style_reviews r JOIN asset_collections s ON s.id=r.style_id WHERE r.id=$1 AND s.user_id=$2',[v.requestId,u])).rows[0];
   if(prior){
    if(prior.name!==v.name||prior.winner!==v.winner||prior.keep_text!==v.keep||JSON.stringify(prior.candidates)!==JSON.stringify(v.candidates))fail('REVIEW_CHANGED',409,'请重新确认选款版本');
    return {id:prior.id,style_id:prior.style_id};
   }
   const rows=await c.query('SELECT item_id,style_name FROM generated_outputs WHERE user_id=$1 AND item_id=ANY($2::uuid[]) AND NOT trashed',[u,v.candidates]);
   if(rows.rowCount!==v.candidates.length)fail('UNAVAILABLE',409,'候选图片已不可用');
   if(rows.rows.some(r=>r.style_name&&r.style_name!==v.name))fail('STYLE_MISMATCH',409,'候选图已归入其他款式，请先统一归款');
   for(const item of v.candidates)await assignStyle(c,u,item,v.name);
   const {rows:[style]}=await c.query("SELECT id FROM asset_collections WHERE user_id=$1 AND kind='style' AND name=$2",[u,v.name]);
   await c.query(`INSERT INTO style_reviews(id,style_id,version,candidates,winner,keep_text)
    SELECT $1,$2,coalesce(max(version),0)+1,$3,$4,$5 FROM style_reviews WHERE style_id=$2`,[v.requestId,style.id,v.candidates,v.winner,v.keep]);
   if(v.winner)await c.query(`UPDATE asset_collections SET details=details || '{"status":"已定款"}'::jsonb,cover_member_id=(SELECT id FROM asset_members WHERE collection_id=$1 AND item_id=$2) WHERE id=$1`,[style.id,v.winner]);
   else await c.query(`UPDATE asset_collections SET details=details || '{"status":"评审中"}'::jsonb WHERE id=$1 AND coalesce(details->>'status','草稿')='草稿'`,[style.id]);
   return {id:v.requestId,style_id:style.id};
  });
 });
 route('GET','/collections/:collection/reviews',async(req:any)=>{
  const u=await owner(req),style=uuid.parse(req.params.collection);
  const page=z.coerce.number().int().min(1).max(100000).default(1).parse(req.query.page);
  const {rows}=await pool.query(`SELECT r.*, (SELECT count(*)::int FROM style_review_responses f JOIN style_review_links l ON l.id=f.link_id WHERE l.review_id=r.id) AS replies
   FROM style_reviews r JOIN asset_collections s ON s.id=r.style_id WHERE s.user_id=$1 AND s.id=$2 ORDER BY r.version DESC LIMIT 21 OFFSET $3`,[u,style,(page-1)*20]);
  const {rows:[main]}=await pool.query(`SELECT r.* FROM style_reviews r JOIN asset_collections s ON s.id=r.style_id
   WHERE s.user_id=$1 AND s.id=$2 AND r.winner IS NOT NULL ORDER BY version DESC LIMIT 1`,[u,style]);
  return {items:rows.slice(0,20),hasNext:rows.length>20,main:main??null};
 });
 route('POST','/style-reviews/:review/links',async(req:any)=>{
  const u=await owner(req),review=uuid.parse(req.params.review),{days}=z.object({days:z.union([z.literal(1),z.literal(7),z.literal(30)])}).strict().parse(req.body);
  return tx(async c=>{
   await lockCollectionOwner(c,u);
   const r=await ownedReview(c,u,review);
   if((await available(c,u,r.candidates)).length!==r.candidates.length)fail('UNAVAILABLE',409,'候选图已变更，请重新选图');
   const {rows:[link]}=await c.query("INSERT INTO style_review_links(id,review_id,token,expires_at) VALUES($1,$2,$3,now()+$4*interval '1 day') RETURNING id,token,expires_at",[id(),review,randomBytes(24).toString('hex'),days]);
   return link;
  });
 });
 route('GET','/style-reviews/:review/feedback',async(req:any)=>{
  const u=await owner(req),review=uuid.parse(req.params.review),page=z.coerce.number().int().min(1).max(100000).default(1).parse(req.query.page);
  return tx(async c=>{
   await ownedReview(c,u,review);
   const links=await c.query('SELECT id,token,expires_at FROM style_review_links WHERE review_id=$1 AND NOT revoked AND expires_at>now() ORDER BY expires_at DESC',[review]);
   const replies=await c.query(`SELECT f.* FROM style_review_responses f JOIN style_review_links l ON l.id=f.link_id WHERE l.review_id=$1 ORDER BY created_at DESC,f.id LIMIT 21 OFFSET $2`,[review,(page-1)*20]);
   const site=(await c.query('SELECT public_site_url FROM affiliate_settings WHERE singleton')).rows[0]?.public_site_url;
   return {links:links.rows,items:replies.rows.slice(0,20),hasNext:replies.rows.length>20,site};
  });
 });
 route('DELETE','/style-review-links/:link',async(req:any)=>{
  const u=await owner(req);
  const changed=await pool.query(`UPDATE style_review_links l SET revoked=true FROM style_reviews r JOIN asset_collections s ON s.id=r.style_id
   WHERE l.review_id=r.id AND s.user_id=$1 AND l.id=$2`,[u,uuid.parse(req.params.link)]);
  if(!changed.rowCount)fail('NOT_FOUND',404);return {ok:true};
 });
 route('GET','/public/style-reviews/:token',async(req:any,reply:any)=>{
  const r=await shared(pool,req.params.token),ids=await available(pool,r.user_id,r.candidates);
  if(ids.length!==r.candidates.length)fail('UNAVAILABLE',410,'候选图片已变更，请联系设计师');
  return reply.header('Cache-Control','no-store').send({name:r.name,version:r.version,candidates:r.candidates,expiresAt:r.expires_at});
 });
 route('GET','/public/style-reviews/:token/images/:image',async(req:any,reply:any)=>{
  const image=uuid.parse(req.params.image),token=shareKey.parse(req.params.token);
  acquireDownload('review:'+token,reply,true);
  const {rows:[r]}=await pool.query(`SELECT o.content,i.output_mime FROM generated_outputs o JOIN job_items i ON i.id=o.item_id
    JOIN (SELECT s.user_id,r.candidates ${shareLookup}) access ON access.user_id=o.user_id AND o.item_id=ANY(access.candidates)
    WHERE o.item_id=$2 AND NOT o.trashed`,[token,image]);
  if(!r)fail('NOT_FOUND',404);return reply.header('Cache-Control','no-store').header('X-Content-Type-Options','nosniff').type(r.output_mime).send(r.content);
 });
 route('POST','/public/style-reviews/:token/responses',async(req:any)=>{
  const v=feedback.parse(req.body);
  return tx(async c=>{
   const r=await shared(c,req.params.token,true);
   if(!r.candidates.includes(v.choice)||v.annotations.some(a=>!r.candidates.includes(a.image)))fail('INVALID_SELECTION',400);
   if((await available(c,r.user_id,r.candidates)).length!==r.candidates.length)fail('UNAVAILABLE',410,'候选图片已变更');
   const existing=(await c.query('SELECT link_id,choice,reviewer,annotations=$2::jsonb AS same_notes FROM style_review_responses WHERE id=$1',[v.requestId,JSON.stringify(v.annotations)])).rows[0];
   if(existing){
    if(existing.link_id!==r.id||existing.choice!==v.choice||existing.reviewer!==v.reviewer||!existing.same_notes)fail('FEEDBACK_CHANGED',409,'该意见已提交，请刷新查看');
    return {ok:true};
   }
   if((await c.query('SELECT count(*)::int AS n FROM style_review_responses WHERE link_id=$1',[r.id])).rows[0].n>=200)fail('REVIEW_FULL',429,'反馈已满，请联系设计师');
   await c.query('INSERT INTO style_review_responses(id,link_id,choice,annotations,reviewer) VALUES($1,$2,$3,$4,$5)',[v.requestId,r.id,v.choice,JSON.stringify(v.annotations),v.reviewer]);
   return {ok:true};
  });
 });
}
