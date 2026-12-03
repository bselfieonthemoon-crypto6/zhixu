import {tx} from '@zhixu/db';
import {audit,fail,id,session} from './security.js';
import {verifyFactor} from './admin-mfa.js';
// Failed attempts must commit before returning an authentication error; throwing inside tx rolls them back.
export async function verifyAdminChallenge(b:{challengeId:string;totp?:string;recoveryCode?:string}){
 const result=await tx(async c=>{
  const lookup=(await c.query('SELECT admin_id FROM challenges WHERE id=$1',[b.challengeId])).rows[0];if(!lookup)return null;
  const a=(await c.query("SELECT * FROM admins WHERE id=$1 AND status='active' FOR UPDATE",[lookup.admin_id])).rows[0];if(!a)return null;
  const challenge=(await c.query('SELECT * FROM challenges WHERE id=$1 AND used=false AND expires_at>now() FOR UPDATE',[b.challengeId])).rows[0];if(!challenge)return null;
  const attempts=(await c.query("SELECT count(*) AS account,count(*) FILTER (WHERE resource_id=$2) AS challenge FROM audit WHERE actor_id=$1 AND action='mfa-failed' AND created_at>now()-interval '15 minutes'",[a.id,challenge.id])).rows[0];
  if(Number(attempts.account)>=10)return {blocked:true} as const;
  try{await verifyFactor(c,a,b);}catch(error:any){
   if(error?.code!=='MFA_FAILED')throw error;
   await audit(c,a.id,'admins.manage',challenge.id,'mfa-failed','管理员双重验证失败');
   if(Number(attempts.challenge)>=4)await c.query('UPDATE challenges SET used=true WHERE id=$1',[challenge.id]);
   return null;
  }
  await c.query('UPDATE challenges SET used=true WHERE id=$1',[challenge.id]);
  const s=await session('admin',a.id,c,id(),true);await audit(c,a.id,'admins.manage',a.id,'login','MFA verified');return {a,s};
 });
 if(result&&'blocked' in result)fail('MFA_LOCKED',429,'验证码尝试过多，请十五分钟后再试');
 if(!result)fail('MFA_FAILED',401,'验证码无效或本次登录验证已过期，请重新登录');
 return result;
}
