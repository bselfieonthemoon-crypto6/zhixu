import {createHmac,randomInt} from 'node:crypto';
import {pool} from '@zhixu/db';

// Fixed slots bound database growth even when callers submit random addresses.
// Collisions can temporarily share a limit; slots expire on the next attempt.
function bucket(scope:string,value:string):number{
 const key=process.env.SECRET_MASTER_KEY||'local-development-rate-limit-key';
 return createHmac('sha256',key).update('auth-rate-v1\0'+scope+'\0'+value).digest().readUInt32BE(0)%16777216;
}
async function consume(scope:'account'|'ip'|'pair',value:string,seconds:number,limit:number):Promise<number>{
 const result=await pool.query(`INSERT INTO auth_rate_buckets(scope,bucket,window_started,attempts)
 VALUES($1,$2,statement_timestamp(),1)
 ON CONFLICT(scope,bucket) DO UPDATE SET
 window_started=CASE WHEN auth_rate_buckets.window_started<=statement_timestamp()-($3 * interval '1 second') THEN statement_timestamp() ELSE auth_rate_buckets.window_started END,
 attempts=CASE WHEN auth_rate_buckets.window_started<=statement_timestamp()-($3 * interval '1 second') THEN 1 ELSE LEAST(auth_rate_buckets.attempts+1,$4+1) END
 RETURNING attempts,GREATEST(1,CEIL(EXTRACT(EPOCH FROM window_started+($3 * interval '1 second')-statement_timestamp())))::integer AS retry_after`,[scope,bucket(scope,value),seconds,limit]);
 return result.rows[0].attempts>limit?result.rows[0].retry_after:0;
}
/** Count every login before looking up the account, independent of its existence. */
export async function loginRetryAfter(role:'user'|'admin',email:string,ip:string):Promise<number>{
 // Bounded cleanup; SKIP LOCKED keeps concurrent login nodes from waiting on cleanup.
 if(randomInt(128)===0)await pool.query(`DELETE FROM auth_rate_buckets WHERE (scope,bucket) IN (SELECT scope,bucket FROM auth_rate_buckets WHERE window_started<statement_timestamp()-interval '10 minutes' ORDER BY window_started LIMIT 100 FOR UPDATE SKIP LOCKED)`);
 const ipWait=await consume('ip',ip,60,120);
 if(ipWait)return ipWait;
 const pairWait=await consume('pair',role+'\0'+email+'\0'+ip,300,12);
 if(pairWait)return pairWait;
 return consume('account',role+'\0'+email,300,60);
}
