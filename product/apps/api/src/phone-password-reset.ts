import {createHmac,timingSafeEqual} from 'node:crypto';
import {pool,tx} from '@zhixu/db';
import {fail,passwordHashAsync} from './security.js';
import {definiteSmsFailure,deliverSms,newSmsCode,reserveSmsSend,smsChannel,type SmsChannel} from './sms.js';

function digest(channel:SmsChannel,user:{id:string;phone:string;password_hash:string},code:string) {
 // The local digest retains compatibility with outstanding development inbox messages.
 const purpose=channel.kind==='test'?'password-reset':'password-reset-aliyun';
 return createHmac('sha256',process.env.SECRET_MASTER_KEY || user.password_hash)
  .update([purpose,user.id,user.phone,user.password_hash,code].join('\0')).digest('hex');
}

export async function issuePasswordReset(phone:string,ip:string) {
 const channel=smsChannel();
 if(channel.kind==='aliyun')await reserveSmsSend(phone,ip);
 const code=newSmsCode();
 const reserved=await tx(async c=>{
  const {rows:[user]}=await c.query("SELECT id,phone,password_hash FROM users WHERE phone=$1 AND status='active' FOR UPDATE",[phone]);
  if(!user)return;
  const signature=digest(channel,user,code);
  const issued=await c.query(`INSERT INTO phone_password_resets(user_id,phone,digest,issued_at) VALUES($1,$2,$3,now())
   ON CONFLICT(user_id) DO UPDATE SET phone=excluded.phone,digest=excluded.digest,issued_at=now(),attempts=0
   WHERE phone_password_resets.issued_at<=now()-interval '1 minute' OR phone_password_resets.phone<>excluded.phone`,
   [user.id,phone,signature]);
  if(issued.rowCount)return {id:user.id,signature};
 });
 if(reserved){
  try {
   await deliverSms(channel,phone,code,'reset');
  }catch(error){
   if(definiteSmsFailure(error)) await pool.query('DELETE FROM phone_password_resets WHERE user_id=$1 AND digest=$2',[reserved.id,reserved.signature]);
   // Public reset responses must not disclose whether this phone belongs to an account.
   if(channel.kind==='test')throw error;
   console.error(JSON.stringify({event:'password_reset_sms_delivery',outcome:definiteSmsFailure(error)?'rejected':'unknown'}));
  }
 }
 return {message:channel.kind==='test'?'若该手机号已注册，请在本机测试短信收件箱查看验证码，5 分钟内有效':'若该手机号已注册，请查收验证码短信，5 分钟内有效',retryAfterSeconds:60};
}

export async function resetPhonePassword(phone:string,code:string,newPassword:string) {
 const channel=smsChannel();
 const changed=await tx(async c=>{
  const {rows:[user]}=await c.query("SELECT id,phone,password_hash FROM users WHERE phone=$1 AND status='active' FOR UPDATE",[phone]);
  if(!user)return false;
  const {rows:[challenge]}=await c.query(`UPDATE phone_password_resets SET attempts=attempts+1 WHERE user_id=$1 AND phone=$2
   AND attempts<5 AND issued_at>now()-interval '5 minutes' RETURNING digest`,[user.id,phone]);
  if(!challenge || !timingSafeEqual(Buffer.from(challenge.digest),Buffer.from(digest(channel,user,code))))return false;
  await c.query('UPDATE users SET password_hash=$2 WHERE id=$1',[user.id,await passwordHashAsync(newPassword)]);
  await c.query("UPDATE sessions SET revoked_at=now() WHERE subject_type='user' AND subject_id=$1 AND revoked_at IS NULL",[user.id]);
  await c.query('DELETE FROM phone_password_resets WHERE user_id=$1',[user.id]);
  return true;
 });
 if(!changed)fail('RESET_CODE_INVALID',400,'验证码无效或已过期，请重新获取');
 return {changed:true};
}
