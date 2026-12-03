import {createHmac, timingSafeEqual} from 'node:crypto';
import {z} from 'zod';
import {pool,type DB} from '@zhixu/db';
import {fail} from './security.js';
import {definiteSmsFailure, deliverSms, newSmsCode, reserveSmsSend, smsChannel, SmsCooldown, type SmsChannel} from './sms.js';

export const phoneNumber = z.string().trim().transform(value=>value.replace(/^\+86/, '')).pipe(
 z.string().regex(/^1[3-9]\d{9}$/, '请填写有效的手机号码'),
);
export const registrationCode = z.string().trim().regex(/^\d{6}$/);
export const phoneCodePurpose=z.enum(['register','bind','old','new']);
type Purpose=z.infer<typeof phoneCodePurpose>;
type Verification={phone:string;purpose:Purpose;code:string};

function digest(channel:SmsChannel,owner:string,{phone,purpose,code}:Verification) {
 return createHmac('sha256',process.env.SECRET_MASTER_KEY || 'development-phone-code')
  .update(['phone-verification-v1',channel.kind,owner,purpose,phone,code].join('\0')).digest('hex');
}

export async function issuePhoneCode(phone:string,purpose:Purpose,owner:string,ip:string) {
 const channel=smsChannel();
 if(channel.kind==='aliyun')await reserveSmsSend(phone,ip);
 const code=channel.kind==='test'?'000000':newSmsCode();
 const signature=digest(channel,owner,{phone,purpose,code});
 await pool.query("DELETE FROM phone_verifications WHERE issued_at < now()-interval '5 minutes'");
 const result=await pool.query(`INSERT INTO phone_verifications(owner_key,purpose,phone,digest,issued_at)
  VALUES($1,$2,$3,$4,now()) ON CONFLICT(owner_key,purpose,phone) DO UPDATE SET issued_at=now(),used=false,attempts=0,digest=excluded.digest
  WHERE phone_verifications.issued_at <= now()-interval '1 minute' RETURNING issued_at`,[owner,purpose,phone,signature]);
 if(!result.rowCount)throw new SmsCooldown(60);
 try {
  await deliverSms(channel,phone,code,purpose);
 } catch (error) {
  if(definiteSmsFailure(error)) await pool.query('UPDATE phone_verifications SET used=true WHERE owner_key=$1 AND purpose=$2 AND phone=$3 AND digest=$4',[owner,purpose,phone,signature]);
  throw error;
 }
 return {retryAfterSeconds:60,expiresInSeconds:300,...(channel.kind==='test'?{
  testCode:code,...(purpose==='register'?{message:'测试注册可直接填写验证码 000000'}:{})
 }:{message:'验证码已发送，5 分钟内有效'})};
}

// Return validation failures so callers can commit wrong attempts without consuming a matching sibling code.
export async function consumePhoneCodes(c:DB,owner:string,checks:Verification[]):Promise<boolean> {
 const channel=smsChannel();
 if(channel.kind==='test' && checks.length===1 && checks[0].purpose==='register')return checks[0].code==='000000';
 for(const check of checks) {
  const key=[owner,check.purpose,check.phone];
  const {rows:[row]}=await c.query(`SELECT digest FROM phone_verifications WHERE owner_key=$1 AND purpose=$2 AND phone=$3
   AND NOT used AND attempts<5 AND issued_at>now()-interval '5 minutes' FOR UPDATE`,key);
  if(!row)return false;
  // Outstanding pre-migration binding codes were issued by the development channel.
  const expected=row.digest ?? (channel.kind==='test'?digest(channel,owner,{...check,code:'000000'}):'');
  const candidate=digest(channel,owner,check);
  if(expected.length!==candidate.length || !timingSafeEqual(Buffer.from(expected),Buffer.from(candidate))) {
   await c.query('UPDATE phone_verifications SET attempts=attempts+1 WHERE owner_key=$1 AND purpose=$2 AND phone=$3',key);
   return false;
  }
 }
 for(const check of checks)await c.query('UPDATE phone_verifications SET used=true WHERE owner_key=$1 AND purpose=$2 AND phone=$3',[owner,check.purpose,check.phone]);
 return true;
}

export function invalidPhoneCode():never {
 fail('PHONE_CODE_INVALID',400,'手机号验证码错误或已过期，请重新获取');
}
