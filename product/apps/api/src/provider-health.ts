import {randomUUID} from 'node:crypto';
import {setTimeout as delay} from 'node:timers/promises';
import {pool,tx,type DB} from '@zhixu/db';
import {audit,fail} from './security.js';
import {supportsRole,type ProviderAdmission,type ProviderRole} from './provider-routing.js';

// No row means normal admission. A failed version is shared by all API nodes and
// workers, but its image and recognition endpoints can recover independently.
function outage(error:any,role:ProviderRole,source:'request'|'query'):string|undefined {
  if(error?.diagnostic?.stage==='output_download'||error?.networkCode==='REQUEST_ABORTED')return;
  const status=Number(error?.diagnostic?.httpStatus);
  if([401,402,403,408,429].includes(status)||status===404&&source==='request'||(status>=500&&status<=599))return 'HTTP_'+status;
  if(['PROVIDER_TIMEOUT','PROVIDER_UNCERTAIN'].includes(error?.code))return 'CONNECTION_ERROR';
  if(role==='image'&&['PROVIDER_INVALID_RESPONSE','PROVIDER_INVALID_JSON'].includes(error?.code))return 'PROTOCOL_ERROR';
  if(error?.code==='PROVIDER_ASYNC_DEADLINE'&&error.diagnostic?.operationDispatch==='sent')return 'TASK_TIMEOUT';
  if(error?.code==='PROVIDER_ASYNC_FAILED'&&error.diagnostic?.channelUnavailable===true)return 'UPSTREAM_UNAVAILABLE';
}

function cooldownMs(error:any){
  const after=error?.diagnostic?.retryAfter;
  const ms=error?.diagnostic?.retryAfterMs??(Number.isFinite(Number(after))?Number(after)*1000:Date.parse(after)-Date.now());
  return Math.min(3600000,Math.max(60000,Number.isFinite(ms)?ms:0));
}

// Health metadata must never turn a delivered result or a submitted task into
// a new generation when recording telemetry fails.
async function record(action:Promise<unknown>){
  try{await action;}catch{console.warn(JSON.stringify({event:'provider_health_write_failed'}));}
}
export async function noteProviderOutage(id:string,role:ProviderRole,error:unknown,source:'request'|'query'='request'){
  const reason=outage(error,role,source);
  if(!reason)return;
  await record(pool.query(`
    INSERT INTO provider_channel_health(provider_version_id,role,retry_at,last_error)
    VALUES($1,$2,now()+($3 * interval '1 millisecond'),$4)
    ON CONFLICT(provider_version_id,role) DO UPDATE SET
      retry_at=GREATEST(provider_channel_health.retry_at,EXCLUDED.retry_at),
      last_error=EXCLUDED.last_error,failed_at=now(),probe_id=NULL,probe_until=NULL`,[id,role,cooldownMs(error),reason]));
}

export async function withProviderHealth<T>(id:string,role:ProviderRole,call:()=>Promise<T>,admission:ProviderAdmission={}):Promise<T>{
  const params=[id,role];
  const deadline=Date.now()+600000;
  let probe:string|undefined,heartbeat:ReturnType<typeof setInterval>|undefined;
  while(true){
    if(admission.signal?.aborted)throw new Error('CANCELLED');
    const {rows:[state]}=await pool.query(`
      SELECT p.role IS NOT NULL AS paused,h.role IS NOT NULL AS tracked,
        h.retry_at>now() AS cooling,h.probe_until>now() AS probing
      FROM (VALUES($1::uuid,$2::text)) k(id,role)
      LEFT JOIN provider_channel_health h ON (h.provider_version_id,h.role)=(k.id,k.role)
      LEFT JOIN provider_channel_pauses p ON (p.provider_version_id,p.role)=(k.id,k.role)`,params);
    if(state.paused)throw Object.assign(new Error('渠道已暂停接单'),{code:'PROVIDER_CHANNEL_PAUSED'});
    if(!state.tracked)break;
    if(state.cooling)throw Object.assign(new Error('该渠道正在冷却，请稍后再试'),{code:'PROVIDER_CHANNEL_COOLDOWN'});
    const token=randomUUID();
    const claimed=!state.probing&&await pool.query(`
      UPDATE provider_channel_health SET probe_id=$3,probe_until=now()+interval '90 seconds'
      WHERE provider_version_id=$1 AND role=$2 AND retry_at<=now()
        AND (probe_until IS NULL OR probe_until<=now()) RETURNING probe_id`,[...params,token]);
    if(claimed&&claimed.rowCount){probe=token;break;}
    // Only the last usable route waits. Other channels can serve the request
    // immediately while the shared lease prevents duplicate recovery probes.
    if(!admission.waitForProbe||Date.now()>=deadline)
      throw Object.assign(new Error('该渠道正在恢复，请稍后再试'),{code:'PROVIDER_CHANNEL_COOLDOWN',probeInProgress:true});
    await delay(500,undefined,{signal:admission.signal});
  }
  if(probe){
    heartbeat=setInterval(()=>void record(pool.query(`
      UPDATE provider_channel_health SET probe_until=now()+interval '90 seconds'
      WHERE provider_version_id=$1 AND role=$2 AND probe_id=$3 AND probe_until>now()`,[...params,probe])),30000);
    heartbeat.unref();
  }
  try{
    if(admission.signal?.aborted)throw new Error('CANCELLED');
    const result=await call();
    if(probe)await record(pool.query('DELETE FROM provider_channel_health WHERE provider_version_id=$1 AND role=$2 AND probe_id=$3',[...params,probe]));
    return result;
  }catch(error){
    await noteProviderOutage(id,role,error);
    if(probe)await record(pool.query('UPDATE provider_channel_health SET probe_id=NULL,probe_until=NULL WHERE provider_version_id=$1 AND role=$2 AND probe_id=$3',[...params,probe]));
    throw error;
  }finally{if(heartbeat)clearInterval(heartbeat);}
}

export async function providerHealthView(ids?:string[],connection:Pick<DB,'query'>=pool){
  const {rows}=await connection.query(`SELECT k.provider_version_id AS id,k.role,h.retry_at,h.last_error,
    CASE WHEN pause.role IS NOT NULL THEN 'paused' WHEN h.retry_at>now() THEN 'cooldown'
      WHEN h.probe_until>now() THEN 'probing' ELSE 'ready_to_probe' END AS status
    FROM (SELECT provider_version_id,role FROM provider_channel_health UNION SELECT provider_version_id,role FROM provider_channel_pauses) k
    JOIN providers p ON p.id=k.provider_version_id LEFT JOIN provider_channel_health h USING(provider_version_id,role)
    LEFT JOIN provider_channel_pauses pause USING(provider_version_id,role) WHERE p.status='published'
    AND ($1::uuid[] IS NULL OR k.provider_version_id=ANY($1))`,[ids??null]);
  return rows.map(r=>({id:r.id,role:r.role,status:r.status,retryAt:r.retry_at?.toISOString()??null,reason:r.last_error??''}));
}

export async function setChannelPaused(id:string,role:ProviderRole,paused:boolean,actor:string,reason:string){
  return tx(async c=>{
    const {rows:[p]}=await c.query('SELECT * FROM providers WHERE id=$1 FOR UPDATE',[id]);
    if(!supportsRole(p,role))fail('INVALID_PROVIDER_ROUTING',409,'该版本未发布或不支持这个用途');
    const changed=paused?await c.query('INSERT INTO provider_channel_pauses VALUES($1,$2) ON CONFLICT DO NOTHING',[id,role]):
      await c.query('DELETE FROM provider_channel_pauses WHERE provider_version_id=$1 AND role=$2',[id,role]);
    if(changed.rowCount)await audit(c,actor,'providers.manage',id,paused?'provider-pause':'provider-resume',role+' · '+reason);
    return {paused};
  });
}
