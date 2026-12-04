import {safeRequest,ProviderTransportError,ProviderOperationError,publicIP} from '@zhixu/providers-server';
import {isIP} from 'node:net';
import {fail} from './security.js';

/** A bare origin means the standard /v1 API; transport pins public DNS addresses. */
export function normalizeProviderBaseUrl(value:string):string {
 let url:URL;
 try{url=new URL(value.trim());}catch{fail('INVALID_PROVIDER_URL',400,'服务地址格式无效，请填写完整的 HTTPS 接口地址');}
 if(url.protocol!=='https:'||url.username||url.password||url.hash||url.search||(url.port&&url.port!=='443'))
  fail('INVALID_PROVIDER_URL',400,'服务地址须使用 HTTPS，不能包含账号、密码、查询参数、片段或非标准端口');
 if(url.hostname==='localhost'||url.hostname.endsWith('.localhost')||(isIP(url.hostname.replace(/^\[|\]$/g,''))&&!publicIP(url.hostname.replace(/^\[|\]$/g,''))))fail('EGRESS_DENIED',400,'服务地址必须指向公网 HTTPS 接口');
 if(url.pathname==='/')url.pathname='/v1';
 return url.toString().replace(/\/+$/,'');
}

/** Free protocol discovery only. Never sends generation or image requests. */
async function readProviderModels(baseUrl:string,apiKey:string){
 const normalized=normalizeProviderBaseUrl(baseUrl);
 let response;
 try{response=await safeRequest(normalized+'/models',{provider:true,headers:{Authorization:`Bearer ${apiKey}`},deadlineMs:15000,limit:1024*1024});}
 catch(error){
  if(['EGRESS_DENIED','PROVIDER_EGRESS_DENIED'].includes((error as Error)?.message))fail('EGRESS_DENIED',400,'服务地址必须指向公网 HTTPS 接口');
  if(error instanceof ProviderOperationError){const status=Number(error.diagnostic.httpStatus);
   if(status===401||status===403)fail('PROVIDER_KEY_REJECTED',422,'服务商拒绝了 API 密钥，请检查密钥及模型读取权限');
   if(status===404)fail('PROVIDER_MODELS_NOT_FOUND',422,'找不到模型列表接口，请检查服务地址是否包含正确的 API 路径');
   if(status>=300&&status<400)fail('PROVIDER_REDIRECT_DENIED',422,'模型接口返回跳转，请填写最终 HTTPS 接口地址');
   fail('PROVIDER_CONNECTION_FAILED',502,'模型列表读取失败，请检查服务状态后重试');
  }
  if(error instanceof ProviderTransportError){
   if(error.code==='PROVIDER_TIMEOUT')fail('PROVIDER_CONNECTION_TIMEOUT',504,'连接服务商超时，请检查服务地址后重试');
   if(error.networkCode==='RESPONSE_TOO_LARGE')fail('PROVIDER_MODELS_INVALID',422,'模型列表过大，请检查服务地址');
  }
  fail('PROVIDER_CONNECTION_FAILED',502,'无法安全连接服务商，请检查域名、证书和服务状态');
 }
 let body:any;try{body=JSON.parse(response.bytes.toString());}catch{fail('PROVIDER_MODELS_INVALID',422,'模型接口未返回有效 JSON，请检查服务地址');}
 if(!body||!Array.isArray(body.data))fail('PROVIDER_MODELS_INVALID',422,'模型接口格式无效，需要标准 data 模型列表');
 const ids=[...new Set<string>(body.data.map((item:any)=>item?.id).filter((value:unknown):value is string=>typeof value==='string'&&value.length<=200&&value.trim().length>0&&!/[\u0000-\u001f\u007f-\u009f]/u.test(value)&&!value.includes(apiKey)))];
 if(!ids.length)fail('PROVIDER_MODELS_EMPTY',422,'未读取到可用模型，请检查密钥的模型权限');
 if(ids.length>10000)fail('PROVIDER_MODELS_INVALID',422,'模型数量超过 10000，请使用范围更小的模型接口');
 return {baseUrl:normalized,models:ids.map(id=>({id})),connectionVerified:true as const};
}

const discoveryActivity=new Map<string,{active:number;started:number;count:number}>();
let activeDiscoveries=0;
/** Shared by discovery and verified create; bounded independent of paid attempt budgets. */
export async function discoverProviderModels(baseUrl:string,apiKey:string,actor:string){
 const now=Date.now();
 for(const [key,value]of discoveryActivity)if(!value.active&&now-value.started>=60000)discoveryActivity.delete(key);
 let entry=discoveryActivity.get(actor);if(!entry){entry={active:0,started:now,count:0};discoveryActivity.set(actor,entry);}
 if(now-entry.started>=60000){entry.started=now;entry.count=0;}
 if(entry.active>=2||activeDiscoveries>=8)fail('PROVIDER_CONNECTION_BUSY',429,'连接测试繁忙，请稍后重试');
 if(entry.count>=30)fail('PROVIDER_CONNECTION_RATE_LIMIT',429,'连接测试过于频繁，请一分钟后重试');
 entry.active++;entry.count++;activeDiscoveries++;
 try{return await readProviderModels(baseUrl,apiKey);}finally{entry.active--;activeDiscoveries--;}
}
