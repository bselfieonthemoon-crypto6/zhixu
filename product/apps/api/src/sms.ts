import {createHash, createHmac, randomInt, randomUUID} from 'node:crypto';
import {mkdir, rename, writeFile} from 'node:fs/promises';
import {homedir} from 'node:os';
import path from 'node:path';
import {ApiError} from '@zhixu/contracts';
import {tx} from '@zhixu/db';
import {fail} from './security.js';

type TestSms = {kind:'test'};
type AliyunSms = {kind:'aliyun'; accessKeyId:string; accessKeySecret:string; signName:string; templateCode:string};
export type SmsChannel = TestSms | AliyunSms;

export function smsChannel(): SmsChannel {
 const env = process.env;
 if (!env.SMS_PROVIDER && ['development','test'].includes(env.NODE_ENV ?? '')) return {kind:'test'};
 const id=env.SMS_ACCESS_KEY_ID?.trim(), secret=env.SMS_ACCESS_KEY_SECRET?.trim();
 const sign=env.SMS_SIGN_NAME?.trim(), template=env.SMS_TEMPLATE_CODE?.trim();
 if (env.SMS_PROVIDER==='aliyun' && id && secret && sign && template && env.SECRET_MASTER_KEY) {
  return {kind:'aliyun',accessKeyId:id,accessKeySecret:secret,signName:sign,templateCode:template};
 }
 fail('SMS_NOT_CONFIGURED',503,'短信服务尚未开通，请联系平台客服');
}

export function newSmsCode() { return String(randomInt(1,1_000_000)).padStart(6,'0'); }

export class SmsCooldown extends ApiError {
 constructor(readonly retryAfterSeconds:number) {
  super('SMS_COOLDOWN','请在 '+retryAfterSeconds+' 秒后重新获取验证码',429);
 }
}

// Count all requests to a number across purposes and accounts before looking up its owner.
// Commit the reservation before dispatch so ambiguous network failures cannot trigger a second paid send.
export async function reserveSmsSend(phone:string,ip:string) {
 const buckets: [string,string,number,number][] = [
  ['ip',ip,3600,60], ['day',phone,86400,10], ['minute',phone,60,1],
 ];
 await tx(async c=>{
  await c.query('DELETE FROM sms_send_limits WHERE expires_at<=now() AND bucket IN (SELECT bucket FROM sms_send_limits WHERE expires_at<=now() ORDER BY expires_at LIMIT 100 FOR UPDATE SKIP LOCKED)');
  for (const [scope,value,seconds,limit] of buckets) {
   const bucket=createHmac('sha256',process.env.SECRET_MASTER_KEY!).update(scope+'\0'+value).digest('hex');
   const result=await c.query(`INSERT INTO sms_send_limits(bucket,expires_at,requests) VALUES($1,now()+$2*interval '1 second',1)
    ON CONFLICT(bucket) DO UPDATE SET
      expires_at=CASE WHEN sms_send_limits.expires_at<=now() THEN excluded.expires_at ELSE sms_send_limits.expires_at END,
      requests=CASE WHEN sms_send_limits.expires_at<=now() THEN 1 ELSE sms_send_limits.requests+1 END
    RETURNING requests,LEAST($2,GREATEST(1,CEIL(EXTRACT(epoch FROM expires_at-now()))))::integer AS wait`,[bucket,seconds]);
   if (result.rows[0].requests>limit) throw new SmsCooldown(result.rows[0].wait);
  }
 });
}

export class SmsDeliveryError extends ApiError {
 readonly retryAfterSeconds=60;
 constructor(unknown:boolean) {
  super(unknown?'SMS_DELIVERY_UNKNOWN':'SMS_DELIVERY_FAILED',
   unknown?'短信发送结果待确认。收到的验证码仍可使用，或在 60 秒后重新获取':'短信发送失败，请在 60 秒后重试或联系平台客服',503);
 }
}

const sha256=(text:string)=>createHash('sha256').update(text).digest('hex');
const endpoint='dysmsapi.aliyuncs.com';
const algorithm='ACS3-HMAC-SHA256';
const encode=(value:string)=>encodeURIComponent(value).replace(/[!'()*]/g,c=>'%'+c.charCodeAt(0).toString(16).toUpperCase());

// Alibaba Cloud SendSms, API 2017-05-25, RPC signature V3. Keep secrets and numbers out of logs.
function signedRequest(channel:AliyunSms,phone:string,code:string) {
 const query=Object.entries({PhoneNumbers:phone,SignName:channel.signName,TemplateCode:channel.templateCode,TemplateParam:JSON.stringify({code})})
  .map(([key,value])=>key+'='+encode(value)).join('&');
 const headers: Record<string,string>={
  host:endpoint,'x-acs-action':'SendSms','x-acs-content-sha256':sha256(''),
  'x-acs-date':new Date().toISOString().replace(/\.\d{3}Z$/,'Z'),
  'x-acs-signature-nonce':randomUUID(),'x-acs-version':'2017-05-25',
 };
 const names=Object.keys(headers).sort();
 const canonical=['POST','/',query,names.map(k=>k+':'+headers[k]+'\n').join(''),names.join(';'),sha256('')].join('\n');
 const signature=createHmac('sha256',channel.accessKeySecret).update(algorithm+'\n'+sha256(canonical)).digest('hex');
 headers.authorization=algorithm+' Credential='+channel.accessKeyId+',SignedHeaders='+names.join(';')+',Signature='+signature;
 return {url:'https://'+endpoint+'/?'+query,headers};
}

export async function deliverSms(channel:SmsChannel,phone:string,code:string,purpose:string) {
 if (channel.kind==='test') {
  if (purpose!=='reset') return;
  const inbox=process.env.ZHIXU_TEST_SMS_DIR || path.join(homedir(),'Library','Application Support','zhixu-service','test-sms');
  await mkdir(inbox,{recursive:true,mode:0o700});
  const temporary=path.join(inbox,randomUUID()+'.tmp');
  await writeFile(temporary,'织序密码重置验证码：'+code+'（5 分钟内有效）\n',{mode:0o600,flag:'wx'});
  await rename(temporary,path.join(inbox,phone+'.txt'));
  return;
 }
 const {url,headers}=signedRequest(channel,phone,code);
 let result:Response, body: {Code?:string};
 try {
  result=await fetch(url,{method:'POST',headers,redirect:'error',signal:AbortSignal.timeout(6000)});
  body=await result.json() as typeof body;
 } catch {
  throw new SmsDeliveryError(true);
 }
 if (result.status>=500 || typeof body?.Code!=='string') throw new SmsDeliveryError(true);
 if (!result.ok || body.Code!=='OK') throw new SmsDeliveryError(false);
}

export function definiteSmsFailure(err:unknown) {
 return !(err instanceof ApiError && err.code==='SMS_DELIVERY_UNKNOWN');
}
