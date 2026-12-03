import {overloadCounters} from './queue-capacity.js';
import type {FastifyInstance} from 'fastify';
import {transientUsage} from './jobs.js';
import {fail} from './security.js';
/** Reserve bounded incoming bodies before Fastify's buffer parser runs, including duplicate PUTs. */
export function installUploadCapacity(app:FastifyInstance){
 let active=0,bytes=0;const held=new WeakMap<object,()=>void>();
 const release=(req:object)=>held.get(req)?.();
 app.addHook('onRequest',async(req,reply)=>{
  if(req.method!=='PUT'||!/^\/api\/v1\/(?:jobs\/[^/]+\/inputs\/[^/?]+|gallery\/[^/]+\/restore|workspace\/files\/[^/?]+|collections\/[^/]+\/files\/[^/?]+)(?:\?|$)/.test(req.url))return;
  const raw=req.headers['content-length'];
  if(raw!==undefined&&!/^\d+$/.test(String(raw)))fail('INVALID_REQUEST',400,'图片大小无效');
  const amount=raw===undefined?12*1024*1024:Number(raw);
  if(amount>12*1024*1024)fail('INPUT_CAPACITY',413,'图片超过上传大小上限，请压缩后重试');
  const max=Number(process.env.UPLOAD_CONCURRENCY??8);
  if(!Number.isSafeInteger(max)||max<1||max>256)throw new Error('Invalid UPLOAD_CONCURRENCY');
  const memory=transientUsage();
  if(active>=max||memory.totalBytes+bytes+amount>memory.totalLimit){overloadCounters.uploadRejections++;reply.header('Retry-After','5');fail('UPLOAD_CAPACITY',503,'图片上传通道繁忙，请稍后继续上传，已有任务无需重复创建');}
  active++;bytes+=amount;let released=false;
  const done=()=>{if(released)return;released=true;active--;bytes-=amount;held.delete(req);req.raw.removeListener('aborted',done);reply.raw.removeListener('close',done);};
  held.set(req,done);req.raw.once('aborted',done);reply.raw.once('close',done);
 });
 app.addHook('onResponse',async req=>release(req));
 app.addHook('onError',async req=>release(req));
 app.addHook('onRequestAbort',async req=>release(req));
}
