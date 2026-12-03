import type {FastifyReply,FastifyRequest} from 'fastify';
import sharp from 'sharp';
import {z} from 'zod';
import {pool,tx} from '@zhixu/db';
import {audit,fail,hash,id} from './security.js';

type Session = {subject_id:string;permissions:string[]};
type Route = (method:string,path:string,handler:(req:FastifyRequest,reply:FastifyReply)=>Promise<unknown>)=>void;
type Routes = {route:Route; user:(req:FastifyRequest)=>Promise<Session>; admin:(req:FastifyRequest,permission?:string)=>Promise<Session>};

const maxUpload = 2 * 1024 * 1024;
const maxPng = 4 * 1024 * 1024;
const plainText = z.string().trim().refine(v=>!v.includes('\0'),'文本包含无效字符');
const messageText = plainText.refine(v=>v.length>0 && Array.from(v).length<=2000,'请填写 1 至 2000 字');
const messageBody = z.object({clientId:z.guid(),message:messageText,subject:z.object({type:z.enum(['job','order']),id:z.guid().toLowerCase()}).strict().optional()}).strict();
const replyBody = z.object({reply:messageText}).strict();
const pageQuery = z.object({limit:z.coerce.number().int().min(1).max(20).default(20),cursor:z.guid().optional()}).strict();
const attentionQuery = pageQuery.pick({limit:true}).extend({page:z.coerce.number().int().min(1).max(2147483647).default(1)});
const inboxQuery = pageQuery.extend({status:z.enum(['all','pending','replied']).default('all')});
const contactBody = z.object({
 wechat:plainText.refine(v=>Array.from(v).length<=100,'微信号最多 100 字'),
 qr:z.object({mime:z.enum(['image/png','image/jpeg','image/webp']),base64:z.string().min(1)}).strict().nullable().optional(),
 expected:z.object({
  wechat:plainText.refine(v=>Array.from(v).length<=100),
  qrUrl:z.string().regex(/^\/support\/contact\/qr\?v=[0-9a-f]{64}$/).nullable(),
 }).strict().optional(),
}).strict();

function contactView(row:{wechat:string;qr_digest:string|null}) {
 return {wechat:row.wechat,qrUrl:row.qr_digest ? '/support/contact/qr?v='+row.qr_digest : null};
}
export async function supportContact() {
 return contactView((await pool.query('SELECT wechat,qr_digest FROM support_contact WHERE singleton')).rows[0]);
}
async function qrImage(qr:{mime:string;base64:string}) {
 if (qr.base64.length>4*Math.ceil(maxUpload/3)) fail('QR_TOO_LARGE',413,'二维码原图不能超过 2 MiB');
 const input=Buffer.from(qr.base64,'base64');
 if (input.length>maxUpload) fail('QR_TOO_LARGE',413,'二维码原图不能超过 2 MiB');
 if (input.length===0 || input.toString('base64')!==qr.base64) fail('INVALID_QR_IMAGE',400,'二维码图片数据无效');
 let png:Buffer;
 try {
  const source=sharp(input,{limitInputPixels:16_000_000,failOn:'warning'});
  const meta=await source.metadata();
  if (!meta.format || 'image/'+meta.format!==qr.mime || (meta.pages??1)!==1) throw new Error('format');
  png=await source.rotate().resize({width:1600,height:1600,fit:'inside',withoutEnlargement:true,kernel:'nearest'}).png().toBuffer();
 } catch {
  fail('INVALID_QR_IMAGE',400,'请选择有效的 PNG、JPEG 或 WebP 静态二维码图片');
 }
 if (png.length>maxPng) fail('QR_TOO_LARGE',413,'二维码图片过大，请裁剪二维码后重试');
 return png;
}

const columns='m.id,m.message,m.created_at,m.reply,m.replied_at,m.order_id,m.job_id,m.read_at';
const userColumns='u.id AS owner_id,u.name AS owner_name,u.email AS owner_email';
const linkedOrderStatus="CASE WHEN o.status='pending' AND o.expires_at<=now() THEN 'expired' ELSE o.status END";
function messageView(row:any,includeUser=false) {
 const subjectId=row.order_id??row.job_id;
 return {id:row.id,message:row.message,createdAt:row.created_at.toISOString(),reply:row.reply,
  repliedAt:row.replied_at?.toISOString()??null,
  ...(row.reply?{readAt:row.read_at?.toISOString()??null}:{}),
  ...(subjectId?{subject:{id:subjectId,type:row.order_id?'order':'job',...(row.subject_status?{status:row.subject_status}:{})}}:{}),
  ...(includeUser?{user:{id:row.owner_id,name:row.owner_name,email:row.owner_email}}:{})};
}
async function messagePage(query:z.infer<typeof inboxQuery>,owner?:string) {
 const args:unknown[]=[];
 const conditions:string[]=[];
 if(owner){args.push(owner);conditions.push('m.user_id=$1');}
 if(query.status!=='all')conditions.push('m.reply IS '+(query.status==='pending'?'NULL':'NOT NULL'));
 if(query.cursor){
  args.push(query.cursor);
  conditions.push(`(m.created_at,m.id)<(SELECT created_at,id FROM support_messages WHERE id=$${args.length}${owner?' AND user_id=$1':''})`);
 }
 args.push(query.limit+1);
 const staffColumns=owner?'':`,${userColumns},coalesce(${linkedOrderStatus},j.status) AS subject_status`;
 const {rows}=await pool.query(`SELECT ${columns}${staffColumns} FROM support_messages m
    ${owner?'':'JOIN users u ON u.id=m.user_id LEFT JOIN orders o ON o.id=m.order_id AND o.user_id=m.user_id LEFT JOIN jobs j ON j.id=m.job_id AND j.user_id=m.user_id'} ${conditions.length?'WHERE '+conditions.join(' AND '):''}
    ORDER BY m.created_at DESC,m.id DESC LIMIT $${args.length}`,args);
 const items=rows.slice(0,query.limit).map(row=>messageView(row,!owner));
 return {items,nextCursor:rows.length>query.limit?items.at(-1)!.id:null};
}

export function registerSupportRoutes({route,user,admin}:Routes) {
 const staff=async(req:FastifyRequest,action:'read'|'reply'|'configure')=>{
  const actor=await admin(req);
  const allowed=actor.permissions.includes('*') || actor.permissions.includes('admins.manage')
   || action!=='configure' && actor.permissions.includes('support.manage')
   || action==='read' && actor.permissions.includes('users.read');
  if (!allowed) fail('FORBIDDEN',403,'此账号没有相应客服权限');
  return actor;
 };
 route('GET','/support/contact',async(_req,res)=>{
  res.header('Cache-Control','no-store');return supportContact();
 });
 route('GET','/support/contact/qr',async(req,res)=>{
  const {v}=z.object({v:z.string().regex(/^[0-9a-f]{64}$/).optional()}).strict().parse(req.query);
  const row=(await pool.query('SELECT qr_png FROM support_contact WHERE singleton AND qr_png IS NOT NULL AND ($1::text IS NULL OR qr_digest=$1)',[v??null])).rows[0];
  if (!row) fail('NOT_FOUND',404,'尚未设置客服二维码');
  return res.header('Cache-Control','no-store').header('X-Content-Type-Options','nosniff').type('image/png').send(row.qr_png);
 });
 route('GET','/admin/support/contact',async(req,res)=>{
  await staff(req,'configure');res.header('Cache-Control','no-store');return supportContact();
 });
 route('PUT','/admin/support/contact',async(req,res)=>{
  const actor=await staff(req,'configure');
  const input=contactBody.parse(req.body),png=input.qr?await qrImage(input.qr):null;
  res.header('Cache-Control','no-store');
  return tx(async c=>{
   const expectedQr=input.expected?.qrUrl?.split('=').pop()??null;
   const {rows}=await c.query(`UPDATE support_contact SET wechat=$1,
    qr_png=CASE WHEN $2 THEN $3::bytea ELSE qr_png END,
    qr_digest=CASE WHEN $2 THEN $4::text ELSE qr_digest END
    WHERE singleton AND ($5::text IS NULL OR (wechat=$5 AND qr_digest IS NOT DISTINCT FROM $6::text))
    RETURNING wechat,qr_digest`,[input.wechat,input.qr!==undefined,png,png?hash(png):null,input.expected?.wechat??null,expectedQr]);
   if(!rows.length)fail('CONTACT_CHANGED',409,'客服联系方式已由其他管理员修改，请载入最新设置后再编辑');
   await audit(c,actor.subject_id,'admins.manage','support-contact','support-contact-update','更新客服联系方式');
   return contactView(rows[0]);
  });
 });
 route('GET','/support/messages',async(req,res)=>{
  const actor=await user(req),query=pageQuery.parse(req.query);
  res.header('Cache-Control','private, no-store');
  return messagePage({...query,status:'all'},actor.subject_id);
 });
 route('POST','/support/messages',async(req,res)=>{
  const actor=await user(req),input=messageBody.parse(req.body);
  res.header('Cache-Control','private, no-store');
  return tx(async c=>{
   const subject=input.subject;
   if(subject) {
    const table=subject.type==='job'?'jobs':'orders';
    if(!(await c.query(`SELECT 1 FROM ${table} WHERE id=$1 AND user_id=$2 FOR KEY SHARE`,[subject.id,actor.subject_id])).rowCount)
     fail('NOT_FOUND',404,'关联记录不存在');
   }
   const orderId=subject?.type==='order'?subject.id:null, jobId=subject?.type==='job'?subject.id:null;
   const saved=await c.query(`INSERT INTO support_messages(id,user_id,client_id,message,order_id,job_id) VALUES($1,$2,$3,$4,$5,$6)
    ON CONFLICT(user_id,client_id) DO NOTHING RETURNING *`,[id(),actor.subject_id,input.clientId,input.message,orderId,jobId]);
   if (saved.rowCount) return messageView(saved.rows[0]);
   const row=(await c.query('SELECT * FROM support_messages WHERE user_id=$1 AND client_id=$2',[actor.subject_id,input.clientId])).rows[0];
   if (row.message!==input.message || row.order_id!==orderId || row.job_id!==jobId) fail('IDEMPOTENCY_CONFLICT',409,'此留言提交标识已用于另一条内容');
   return messageView(row);
  });
 });
 route('POST','/support/messages/:id/read',async(req,res)=>{
  const actor=await user(req),{id}=z.object({id:z.guid()}).parse(req.params);
  const row=(await pool.query(`UPDATE support_messages SET read_at=coalesce(read_at,now())
    WHERE id=$1 AND user_id=$2 AND reply IS NOT NULL RETURNING *`,[id,actor.subject_id])).rows[0];
  if(!row)fail('NOT_FOUND',404,'回复不存在');
  res.header('Cache-Control','private, no-store');return messageView(row);
 });
 route('GET','/account/attention',async(req,res)=>{
  const owner=(await user(req)).subject_id;
  const {page,limit}=attentionQuery.parse(req.query);
  const {rows}=await pool.query(`WITH attention AS (
    SELECT id,'reply' AS kind,left(message,64) AS label,replied_at AS created_at FROM support_messages
     WHERE user_id=$1 AND reply IS NOT NULL AND read_at IS NULL
    UNION ALL SELECT id,'order','付款待核对',created_at FROM orders WHERE user_id=$1 AND status='reconciliation_required'
    UNION ALL SELECT r.id,'refund','退款处理中',r.created_at FROM refunds r JOIN orders o ON o.id=r.order_id
     WHERE o.user_id=$1 AND r.state NOT IN ('succeeded','closed')
    UNION ALL SELECT r.id,'refundUpdate',CASE WHEN r.state='succeeded' THEN '退款已完成' ELSE '退款已关闭' END,r.customer_update_at
     FROM refunds r JOIN orders o ON o.id=r.order_id WHERE o.user_id=$1 AND r.state IN ('succeeded','closed')
     AND r.customer_update_at IS NOT NULL AND r.customer_read_at IS NULL
    UNION ALL SELECT id,'job','任务交付待核对',created_at FROM jobs WHERE user_id=$1 AND status='reconciliation_required'
   ), totals AS (SELECT count(*)::int AS total FROM attention),
    bounds AS (SELECT total,least($2::int,1+greatest(total-1,0)/$3::int) AS page FROM totals)
    SELECT total,page,page::bigint*$3<total AS "hasNext",
      (SELECT coalesce(json_agg(row_to_json(item) ORDER BY item."createdAt" DESC,item.id DESC,item.kind),'[]'::json) FROM
        (SELECT id,kind,label,created_at AS "createdAt" FROM attention
          ORDER BY created_at DESC,id DESC,kind LIMIT $3 OFFSET (bounds.page::bigint-1)*$3) item) AS items
     FROM bounds`,[owner,page,limit]);
  res.header('Cache-Control','private, no-store');return rows[0];
 });
 route('GET','/account/refunds/:id',async(req,res)=>{
  const owner=(await user(req)).subject_id,{id}=z.object({id:z.guid()}).parse(req.params);
  const row=(await pool.query(`SELECT r.id,r.order_id AS "orderId",r.state AS status,r.created_at AS "createdAt",
    r.amount_fen AS "amountFen",r.credit_units AS "creditUnits" FROM refunds r JOIN orders o ON o.id=r.order_id
    WHERE r.id=$1 AND o.user_id=$2`,[id,owner])).rows[0];
  if(!row) fail('NOT_FOUND',404,'退款记录不存在');
  res.header('Cache-Control','private, no-store');return row;
 });
 route('POST','/account/refunds/:id/read',async(req,res)=>{
  const owner=(await user(req)).subject_id,{id}=z.object({id:z.guid()}).parse(req.params);
  const row=(await pool.query(`UPDATE refunds r SET customer_read_at=coalesce(customer_read_at,now())
    FROM orders o WHERE r.order_id=o.id AND o.user_id=$1 AND r.id=$2 AND r.customer_update_at IS NOT NULL
    RETURNING r.id,r.order_id AS "orderId",r.state AS status,r.amount_fen AS "amountFen",r.credit_units AS "creditUnits",
    r.created_at AS "createdAt",r.customer_update_at AS "updatedAt",r.customer_read_at AS "readAt"`,[owner,id])).rows[0];
  if(!row)fail('NOT_FOUND',404,'退款通知不存在');
  res.header('Cache-Control','private, no-store');return row;
 });
 route('GET','/admin/support/messages/:id/subject',async(req,res)=>{
  await staff(req,'read');
  const {id}=z.object({id:z.guid()}).parse(req.params);
  const {rows}=await pool.query(`SELECT o.id,'order' AS type,
    ${linkedOrderStatus} AS status,
    o.created_at AS "createdAt",o.amount_fen AS "amountFen",o.credit_units AS "creditUnits",
    o.package_id AS "packageVersionId",o.topup_rule_id AS "topupRuleVersionId",
    NULL AS "toolId",NULL AS "settledUnits",NULL AS "releasedUnits"
    FROM support_messages m JOIN orders o ON o.id=m.order_id AND o.user_id=m.user_id WHERE m.id=$1
    UNION ALL SELECT j.id,'job',j.status,j.created_at,NULL,NULL,NULL,NULL,j.tool_id,
    (SELECT coalesce(sum(settled_units),0) FROM job_items WHERE job_id=j.id),
    (SELECT coalesce(sum(released_units),0) FROM job_items WHERE job_id=j.id)
    FROM support_messages m JOIN jobs j ON j.id=m.job_id AND j.user_id=m.user_id WHERE m.id=$1`,[id]);
  if(!rows.length)fail('NOT_FOUND',404,'关联记录不存在');
  res.header('Cache-Control','private, no-store');return rows[0];
 });
 route('GET','/admin/support/messages',async(req,res)=>{
  await staff(req,'read');res.header('Cache-Control','private, no-store');
  return messagePage(inboxQuery.parse(req.query));
 });
 route('POST','/admin/support/messages/:id/reply',async(req,res)=>{
  const actor=await staff(req,'reply');
  const params=z.object({id:z.guid()}).parse(req.params),input=replyBody.parse(req.body);
  res.header('Cache-Control','private, no-store');
  return tx(async c=>{
   const {rows}=await c.query(`SELECT ${columns},${userColumns} FROM support_messages m JOIN users u ON m.user_id=u.id WHERE m.id=$1 FOR UPDATE OF m`,[params.id]);
   const row=rows[0];
   if(!row) fail('NOT_FOUND',404,'留言不存在');
   if(row.reply!==null){
    if(row.reply!==input.reply) fail('ALREADY_REPLIED',409,'该留言已有回复，请刷新查看');
    return messageView(row,true);
   }
   const updated=await c.query('UPDATE support_messages SET reply=$2,replied_by=$3,replied_at=now() WHERE id=$1 RETURNING reply,replied_at',[params.id,input.reply,actor.subject_id]);
   await audit(c,actor.subject_id,actor.permissions.includes('support.manage')?'support.manage':'admins.manage',params.id,'support-reply','回复客服留言');
   return messageView({...row,...updated.rows[0]},true);
  });
 });
}
