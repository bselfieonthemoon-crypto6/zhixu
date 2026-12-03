import {createHash} from 'node:crypto';
export type ProviderTrace={kind:'vision'|'image';model:string;endpointPath:'/chat/completions'|'/images/edits';joinedBusinessTextSha256:string;orderedBusinessTextSha256:string[];finalTransmittedTextSha256:string[];orderedImages:{sha256:string;mime:string;bytes:number}[];bodyBytes:number};
export type ProviderObserver=(trace:ProviderTrace)=>void|Promise<void>;
const digest=(value:string|Uint8Array)=>createHash('sha256').update(value).digest('hex');
export function observeRequest(observer:ProviderObserver|undefined,kind:'vision'|'image',model:string,businessText:string,businessParts:string[],finalText:string[],images:{bytes:Uint8Array;mime:string}[],bodyBytes:number){
 if(!observer)return;
 try{
  const trace:ProviderTrace={kind,model:/^[A-Za-z0-9_.-]{1,100}$/.test(model)?model:'redacted',endpointPath:kind==='vision'?'/chat/completions':'/images/edits',joinedBusinessTextSha256:digest(businessText),orderedBusinessTextSha256:businessParts.map(digest),finalTransmittedTextSha256:finalText.map(digest),orderedImages:images.map(i=>({sha256:digest(i.bytes),mime:['image/png','image/jpeg','image/webp'].includes(i.mime)?i.mime:'other',bytes:i.bytes.length})),bodyBytes};
  const result=observer(trace);if(result&&typeof result.then==='function')void result.catch(()=>{});
 }catch{/* Optional diagnostics cannot affect the provider request. */}
}
export function visionTraceParts(messages:any[]):{texts:string[];images:{bytes:Buffer;mime:string}[]}{
 const texts:string[]=[],images:{bytes:Buffer;mime:string}[]=[];
 for(const message of messages){if(typeof message.content==='string')texts.push(message.content);else for(const p of message.content||[]){if(p.type==='text')texts.push(p.text);else if(p.type==='image_url'){const m=/^data:([^;,]+);base64,(.*)$/s.exec(p.image_url.url);if(m)images.push({mime:m[1],bytes:Buffer.from(m[2],'base64')});}}}
 return {texts,images};
}
