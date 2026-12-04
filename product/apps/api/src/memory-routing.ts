import {createHmac,randomUUID,timingSafeEqual,createHash} from 'node:crypto';
import {finishDelivery,beginDelivery} from './delivery.js';
import {Readable,Transform} from 'node:stream';
import {pool} from '@zhixu/db';
import {fail} from './security.js';
// Only operator-configured internal origins may receive authenticated transient image traffic.
// No URL, image bytes or external image link is stored in task metadata.
export function internalOrigin(){return normalized(process.env.API_INTERNAL_ORIGIN??`http://127.0.0.1:${process.env.API_PORT??4180}`);}
function normalized(value:string){const u=new URL(value);if(!['http:','https:'].includes(u.protocol)||u.username||u.password||u.pathname!=='/'||u.search||u.hash)throw new Error('Invalid API internal origin');return u.origin;}
export function allowedInternalOrigins(){return new Set([internalOrigin(),...(process.env.API_INTERNAL_PEERS??'').split(',').map(v=>v.trim()).filter(Boolean).map(normalized)]);}
function proof(method:string,path:string,auth:string,time:string,nonce:string){const key=process.env.SECRET_MASTER_KEY;if(!key)throw new Error('Relay master key is required');return createHmac('sha256',key).update([method,path,auth,time,nonce].join('\n')).digest('hex');}
export function trustedRelay(req:any){const time=String(req.headers['x-zhixu-relay-time']??''),nonce=String(req.headers['x-zhixu-relay-nonce']??''),signature=String(req.headers['x-zhixu-relay-proof']??'');if(!/^\d{13}$/.test(time)||Math.abs(Date.now()-Number(time))>60000||!/^[-a-f0-9]{36}$/.test(nonce)||!/^([a-f0-9]{64})$/.test(signature)||!process.env.SECRET_MASTER_KEY)return false;return timingSafeEqual(Buffer.from(signature,'hex'),Buffer.from(proof(req.method,req.url,String(req.headers.authorization??''),time,nonce),'hex'));}
let activeRelays=0;
export async function relayMemoryRequest(req:any,reply:any,jobId:string,userId:string,node:string):Promise<boolean>{
 const row=(await pool.query('SELECT j.durable_queue,j.execution_node,n.endpoint,n.expires_at FROM jobs j LEFT JOIN executor_nodes n ON n.id=j.execution_node WHERE j.id=$1 AND j.user_id=$2',[jobId,userId])).rows[0];
 if(!row)fail('NOT_FOUND',404);
 if(row.durable_queue||!row.execution_node||row.execution_node===node)return false;
 // Lost unsent uploads can be uploaded again to the current API. Queued work is resolved by sweep.
 if(!row.endpoint||!row.expires_at||new Date(row.expires_at)<=new Date()){
  if(req.method==='PUT')return false;
  fail('INPUT_NODE_UNAVAILABLE',409,'临时图片连接已中断；未执行项目将释放预留，请重新提交本地图片');
 }
 if(!allowedInternalOrigins().has(row.endpoint)||row.endpoint===internalOrigin())fail('INPUT_NODE_UNAVAILABLE',409,'图片执行节点暂不可达，请稍后刷新；请勿重复提交');
 const hops=Number(req.headers['x-zhixu-relay-hop']??0);if(!Number.isInteger(hops)||hops<0||hops>=2)fail('MEMORY_ROUTE_LOOP',409);
 const headers:Record<string,string>={'Authorization':String(req.headers.authorization??''),'X-Zhixu-Relay-Hop':String(hops+1)};
 for(const name of ['content-type','x-upload-grant','idempotency-key'])if(req.headers[name])headers[name]=String(req.headers[name]);
 const maxRelays=Number(process.env.MEMORY_RELAY_CONCURRENCY??32);if(!Number.isInteger(maxRelays)||maxRelays<1||maxRelays>256)throw new Error('Invalid MEMORY_RELAY_CONCURRENCY');
 if(activeRelays>=maxRelays){reply.header('Retry-After','2');fail('MEMORY_RELAY_BUSY',503,'图片传输繁忙，请稍后自动重试');}
 activeRelays++;let released=false;const release=()=>{if(!released){released=true;activeRelays--;}};
 const controller=new AbortController(),timer=setTimeout(()=>controller.abort(),30000);timer.unref();
 const close=()=>{controller.abort();clearTimeout(timer);release();};reply.raw.once('close',close);
 const relayTime=String(Date.now()),relayNonce=randomUUID();headers['X-Zhixu-Relay-Time']=relayTime;headers['X-Zhixu-Relay-Nonce']=relayNonce;headers['X-Zhixu-Relay-Proof']=proof(req.method,req.url,headers.Authorization,relayTime,relayNonce);
 let response:Response;
 try{response=await fetch(row.endpoint+req.url,{method:req.method,headers,...(!['GET','HEAD'].includes(req.method)?{body:Buffer.isBuffer(req.body)?req.body:JSON.stringify(req.body??{})}:{}),signal:controller.signal,redirect:'error'});}
 catch{close();fail('INPUT_NODE_UNAVAILABLE',503,'图片执行节点连接中断，请稍后刷新');}
 const limit=12*1024*1024,declared=Number(response.headers.get('content-length')??0);
 if(declared>limit){close();fail('MEMORY_RELAY_TOO_LARGE',502,'图片传输超过允许大小');}
 reply.code(response.status);
 for(const name of ['content-type','cache-control','x-delivery-nonce','x-content-sha256','content-length','retry-after']){const value=response.headers.get(name);if(value)reply.header(name,value);}
 // Backpressure keeps a slow downloader from buffering a whole image on each relay node.
 let count=0;const digest=createHash('sha256');let computedDigest:string|undefined;const bounded=new Transform({transform(chunk,_encoding,callback){count+=chunk.length;digest.update(chunk);callback(count>limit?new Error('MEMORY_RELAY_TOO_LARGE'):null,chunk);},flush(callback){computedDigest=digest.digest('hex');callback();}});
 const itemId=typeof req.params?.itemId==='string'?req.params.itemId:undefined;
 if(req.method==='GET'&&response.status===200&&itemId&&!trustedRelay(req)){
  const item=(await pool.query('SELECT i.output_digest,i.output_bytes,i.nonce_hash FROM job_items i JOIN jobs j ON j.id=i.job_id WHERE i.id=$1 AND j.id=$2 AND j.user_id=$3',[itemId,jobId,userId])).rows[0];
  const nonce=response.headers.get('x-delivery-nonce')??'';
  if(!item||item.output_digest!==response.headers.get('x-content-sha256')||item.nonce_hash!==createHash('sha256').update(nonce).digest('hex')){close();fail('DELIVERY_UNCONFIRMED',502,'中转交付校验未完成');}
  await beginDelivery(jobId,itemId,userId);
  reply.raw.once('finish',()=>{if(count===item.output_bytes&&computedDigest===item.output_digest)void finishDelivery(jobId,itemId).catch(()=>console.error(JSON.stringify({event:'relay_delivery_evidence_failed',jobId,itemId:itemId})));});
 }

 bounded.once('error',()=>controller.abort());bounded.once('end',()=>{clearTimeout(timer);release();});
 if(!response.body){clearTimeout(timer);release();reply.send();return true;}
 const source=Readable.fromWeb(response.body as any);source.once('error',error=>bounded.destroy(error));reply.raw.once('close',()=>source.destroy());source.pipe(bounded);reply.send(bounded);return true;
}
