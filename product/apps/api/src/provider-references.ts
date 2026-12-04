import {randomBytes} from 'node:crypto';
import {isIP} from 'node:net';
import {MAX_IMAGE,providerReferenceImage,publicIP,validateImage} from '@zhixu/providers-server';

type Reference={bytes:Uint8Array;mime:string};
const entries=new Map<string,{image:Reference;expires:number;attempt:string;timer:NodeJS.Timeout}>();
let retained=0;
export function referenceOrigin(){
 const raw=process.env.PROVIDER_REFERENCE_ORIGIN;
 if(!raw)return;
 const url=new URL(raw),host=url.hostname.replace(/^\[|\]$/g,'');
 if(url.protocol!=='https:'||url.username||url.password||url.search||url.hash||url.pathname!=='/'||url.port||!host.includes('.')||host.endsWith('.localhost')||isIP(host)&&!publicIP(host))
  throw new Error('INVALID_PROVIDER_REFERENCE_ORIGIN');
 return url.origin;
}
type Broker={
 create(image:Reference, deadline:Date, attempt:string):Promise<string>;
 release(attempt:string):void;
};
let broker:Broker|undefined;
export function setReferenceBroker(value:Broker){broker=value;}
export async function temporaryReference(source:Reference,deadline:Date,attempt:string):Promise<string>{
 const image=source.bytes.byteLength>MAX_IMAGE?await providerReferenceImage(source):source;
 if(broker)return broker.create(image,deadline,attempt);
 const origin=referenceOrigin();
 if(!origin||retained+image.bytes.byteLength>128*1024*1024)throw Object.assign(new Error('IMAGE_MODEL_SETTING_UNSUPPORTED'),{code:'IMAGE_MODEL_SETTING_UNSUPPORTED'});
 await validateImage(image.bytes,image.mime);
 if(retained+image.bytes.byteLength>128*1024*1024)throw Object.assign(new Error('IMAGE_MODEL_SETTING_UNSUPPORTED'),{code:'IMAGE_MODEL_SETTING_UNSUPPORTED'});
 const token=randomBytes(32).toString('hex');
 const expires=deadline.getTime();
 const timer=setTimeout(()=>remove(token),Math.max(1,expires-Date.now()));timer.unref();
 entries.set(token,{image,expires,attempt,timer});retained+=image.bytes.byteLength;
 return origin+'/api/v1/provider-references/'+token;
}
function remove(token:string){
 const entry=entries.get(token);if(!entry)return;
 clearTimeout(entry.timer);entries.delete(token);retained-=entry.image.bytes.byteLength;
}
export function releaseReferences(attempt:string){
 if(broker){broker.release(attempt);return;}
 for(const [token,entry] of entries)if(entry.attempt===attempt)remove(token);
}
export function registerProviderReferences(route:any){
 route('GET','/provider-references/:token',async(req:any,reply:any)=>{
  const entry=entries.get(req.params.token);
  reply.header('Cache-Control','private, no-store').header('X-Content-Type-Options','nosniff');
  if(!entry||entry.expires<=Date.now())return reply.code(404).send();
  return reply.type(entry.image.mime).send(Buffer.from(entry.image.bytes.buffer,entry.image.bytes.byteOffset,entry.image.bytes.byteLength));
 });
}
