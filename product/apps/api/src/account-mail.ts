import {isIP} from 'node:net';
import {lookup} from 'node:dns/promises';
import nodemailer from 'nodemailer';
import {z} from 'zod';
import {pool,tx} from '@zhixu/db';
import {encrypt,decrypt} from '@zhixu/providers-server';
import {id,token,hash,passwordHashAsync,fail,audit} from './security.js';

const email=z.string().trim().email().max(254).transform(x=>x.toLowerCase());
const configSchema=z.object({enabled:z.boolean(),host:z.string().trim().min(1).max(253),port:z.union([z.literal(465),z.literal(587)]),from:email,username:z.string().trim().min(1).max(254),password:z.string().min(1).max(500).optional(),reason:z.string().trim().min(3).max(500)}).strict();
type MailConfig={enabled:boolean;host:string;port:465|587;from:string;username:string};
type MailMessage={to:string;subject:string;text:string};
const pendingDeliveries=new Set<Promise<void>>();
const mailSlots=new Set<symbol>();
export async function drainAccountMailForTest(){if(!process.env.DATABASE_SCHEMA?.startsWith('test_'))throw Error('Test schema required');await Promise.all(pendingDeliveries);}
let testSender:((message:MailMessage)=>Promise<void>)|undefined;
export function setAccountMailTestSender(sender:typeof testSender){if(!process.env.DATABASE_SCHEMA?.startsWith('test_'))throw Error('Test schema required');testSender=sender;}
export function publicMailAddress(address:string){
 if(isIP(address)===4){const parts=address.split('.').map(Number),[a,b]=parts;return !(a===0||a===10||a===127||a>=224||a===169&&b===254||a===172&&b>=16&&b<=31||a===192&&(b===168||b===0)||a===100&&b>=64&&b<=127||a===198&&(b===18||b===19)||a===192&&b===0||a===198&&b===51||a===203&&b===0);}
 // SMTP resolves and pins a public IPv4 address; IPv6-only servers can be added after equivalent range validation.
 return false;
}
async function config(){return (await pool.query('SELECT * FROM account_mail_configs ORDER BY created_at DESC,id DESC LIMIT 1')).rows[0];}
function publicConfig(row:any){return row?{id:row.id,...row.config,passwordConfigured:true,createdAt:row.created_at.toISOString()}:{enabled:false,passwordConfigured:false};}
async function send(row:any,message:MailMessage){
 if(testSender){await testSender(message);return;}
 const c=row.config as MailConfig;const ips=await lookup(c.host,{all:true,family:4});if(!ips.length||ips.some(x=>!publicMailAddress(x.address)))fail('MAIL_HOST_INVALID',503,'邮件服务器地址不可用');
 const transport=nodemailer.createTransport({host:ips[0].address,port:c.port,secure:c.port===465,requireTLS:true,auth:{user:c.username,pass:decrypt(row.secret_cipher,row.id)},tls:{servername:c.host,rejectUnauthorized:true},connectionTimeout:8000,greetingTimeout:8000,socketTimeout:15000});
 try{await transport.sendMail({from:c.from,...message,disableFileAccess:true,disableUrlAccess:true});}finally{transport.close();}
}
const accepted={accepted:true,message:'如果该邮箱可以接收邮件，验证码会发送至邮箱，请稍后查看。验证码有效期为 15 分钟。'};
async function issue(userId:string,purpose:'verify'|'reset',row:any){
 if(mailSlots.size>=10)return;const slot=Symbol();mailSlots.add(slot);let detached=false;try{const code=token();const ticket=await tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(hashtextextended($1,0))',['account-mail:'+userId+':'+purpose]);
  const u=(await c.query("SELECT * FROM users WHERE id=$1 AND status='active' FOR UPDATE",[userId])).rows[0];if(!u?.email||purpose==='verify'&&u.email_verified_at)return null;
  const recent=(await c.query("SELECT count(*) AS total,count(*) FILTER(WHERE created_at>now()-interval '60 seconds') AS minute FROM account_mail_tokens WHERE user_id=$1 AND purpose=$2 AND created_at>now()-interval '1 hour'",[userId,purpose])).rows[0];if(Number(recent.total)>=5||Number(recent.minute)>0)return null;
  const tid=id();await c.query('UPDATE account_mail_tokens SET used_at=now() WHERE user_id=$1 AND purpose=$2 AND used_at IS NULL',[userId,purpose]);await c.query("INSERT INTO account_mail_tokens(id,user_id,purpose,token_hash,password_digest,expires_at) VALUES($1,$2,$3,$4,$5,now()+interval '15 minutes')",[tid,userId,purpose,hash(code),hash(u.password_hash)]);return {id:tid,email:u.email};
 });
 if(!ticket)return;
 const message={to:ticket.email,subject:purpose==='verify'?'织序 · 验证登录邮箱':'织序 · 重置账户密码',text:`${purpose==='verify'?'验证邮箱':'重置密码'}的验证码为：\n\n${code}\n\n请复制完整验证码到织序中，有效期 15 分钟，仅可使用一次。新验证码会替换旧验证码。如非本人操作，请忽略本邮件。`};
 if(purpose==='reset'){
  // Public recovery responses never wait for SMTP/DNS. A bounded in-memory dispatch owns failure cleanup.
  const delivery=send(row,message).catch(async()=>{await pool.query('UPDATE account_mail_tokens SET used_at=now() WHERE id=$1',[ticket.id]);}).catch(()=>{console.error(JSON.stringify({event:'account_mail_delivery_cleanup_failed'}));});
  detached=true;pendingDeliveries.add(delivery);void delivery.finally(()=>{pendingDeliveries.delete(delivery);mailSlots.delete(slot);});return;
 }
 try{await send(row,message);}catch{await pool.query('UPDATE account_mail_tokens SET used_at=now() WHERE id=$1',[ticket.id]);fail('MAIL_DELIVERY_FAILED',503,'邮件暂时无法发送，请稍后重试或联系管理员');}
 }finally{if(!detached)mailSlots.delete(slot);}
}
export async function registerAccountMailRoutes({route,user,admin,userView}:{route:(method:string,path:string,handler:any)=>void;user:(req:any)=>Promise<any>;admin:(req:any,permission?:string,recent?:boolean)=>Promise<any>;userView:(u:any)=>any}){
 route('GET','/auth/email-options',async(_req:any,reply:any)=>{reply.header('Cache-Control','no-store');return {enabled:!!(await config())?.config.enabled};});
 route('GET','/admin/mail-config',async(req:any)=>{await admin(req,'admins.manage');return publicConfig(await config());});
 route('POST','/admin/mail-config',async(req:any)=>{const a=await admin(req,'admins.manage',true),b=configSchema.parse(req.body),previous=await config();if(isIP(b.host)||b.host.includes('/')||b.host.includes(':')||!/^[a-zA-Z0-9.-]+$/.test(b.host))fail('MAIL_HOST_INVALID',400,'请填写邮件服务商的域名');if(!b.password&&previous&&(b.host.toLowerCase()!==previous.config.host||b.username!==previous.config.username))fail('MAIL_PASSWORD_REQUIRED',400,'更换邮件服务器或账号时，请重新填写授权码');const key=b.password??(previous?decrypt(previous.secret_cipher,previous.id):null);if(!key)fail('MAIL_PASSWORD_REQUIRED',400,'首次配置需要填写邮件授权码');const cid=id(),c:MailConfig={enabled:b.enabled,host:b.host.toLowerCase(),port:b.port,from:b.from,username:b.username};await tx(async db=>{await db.query('INSERT INTO account_mail_configs(id,config,secret_cipher) VALUES($1,$2,$3)',[cid,c,encrypt(key,cid)]);await audit(db,a.subject_id,'admins.manage',cid,'account-mail-config',b.reason);});return publicConfig((await pool.query('SELECT * FROM account_mail_configs WHERE id=$1',[cid])).rows[0]);});
 route('POST','/auth/password-reset/request',async(req:any)=>{const b=z.object({email}).strict().parse(req.body),row=await config();if(!row?.config.enabled)fail('MAIL_NOT_CONFIGURED',503,'邮件找回尚未启用，请联系管理员');const u=(await pool.query("SELECT id FROM users WHERE email=$1 AND status='active'",[b.email])).rows[0];if(u){try{await issue(u.id,'reset',row);}catch{ /* Do not reveal whether a public recovery address exists or accepted delivery. */ }}return accepted;});
 route('POST','/auth/email-verification/request',async(req:any)=>{const s=await user(req);z.object({}).strict().parse(req.body??{});const row=await config();if(!row?.config.enabled)fail('MAIL_NOT_CONFIGURED',503,'邮箱验证尚未启用，请联系管理员');await issue(s.subject_id,'verify',row);return accepted;});
 route('POST','/auth/email-verification/confirm',async(req:any)=>{const s=await user(req),b=z.object({code:z.string().trim().min(32).max(100)}).strict().parse(req.body);return tx(async c=>{const u=(await c.query("SELECT * FROM users WHERE id=$1 AND status='active' FOR UPDATE",[s.subject_id])).rows[0];if(!u)fail('UNAUTHORIZED',401,'请重新登录');const t=(await c.query("SELECT * FROM account_mail_tokens WHERE user_id=$1 AND purpose='verify' AND token_hash=$2 AND used_at IS NULL AND expires_at>now() FOR UPDATE",[u.id,hash(b.code)])).rows[0];if(!t)fail('EMAIL_CODE_INVALID',400,'验证码无效或已过期，请重新发送');await c.query('UPDATE account_mail_tokens SET used_at=now() WHERE id=$1',[t.id]);const verified=(await c.query('UPDATE users SET email_verified_at=now() WHERE id=$1 RETURNING *',[u.id])).rows[0];return userView(verified);});});
 route('POST','/auth/password-reset/confirm',async(req:any)=>{const b=z.object({email,code:z.string().trim().min(32).max(100),newPassword:z.string().min(12).max(128)}).strict().parse(req.body);await tx(async c=>{const u=(await c.query("SELECT * FROM users WHERE email=$1 AND status='active' FOR UPDATE",[b.email])).rows[0];if(!u)fail('EMAIL_CODE_INVALID',400,'验证码无效或已过期，请重新发送');const t=(await c.query("SELECT * FROM account_mail_tokens WHERE user_id=$1 AND purpose='reset' AND token_hash=$2 AND used_at IS NULL AND expires_at>now() FOR UPDATE",[u.id,hash(b.code)])).rows[0];if(!t||t.password_digest!==hash(u.password_hash))fail('EMAIL_CODE_INVALID',400,'验证码无效或已过期，请重新发送');await c.query('UPDATE users SET password_hash=$2 WHERE id=$1',[u.id,await passwordHashAsync(b.newPassword)]);await c.query("UPDATE sessions SET revoked_at=now() WHERE subject_id=$1 AND subject_type='user'",[u.id]);await c.query("UPDATE account_mail_tokens SET used_at=now() WHERE user_id=$1 AND purpose='reset' AND used_at IS NULL",[u.id]);});return {changed:true,message:'密码已重置，请使用新密码重新登录。'};});
}
