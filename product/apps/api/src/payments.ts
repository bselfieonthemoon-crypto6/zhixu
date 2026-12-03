import {paymentCash,settleVerifiedPayment,rememberPaymentCash,yuanToFen} from './affiliate-accounting.js';
import {createPrivateKey,createPublicKey,createSign,createVerify,createDecipheriv,randomBytes} from 'node:crypto';import {z} from 'zod';import {pool,tx,type DB} from '@zhixu/db';import {encrypt,decrypt,safeRequest} from '@zhixu/providers-server';import {id,hash,fail,ledger} from './security.js';
const pem=z.string().min(100).max(12000);const common={appId:z.string().min(3).max(100),merchantId:z.string().min(3).max(100),notifyUrl:z.string().url().refine(s=>s.startsWith('https://')),privateKey:pem,enabled:z.boolean()};
// Earlier saved configurations used the JavaScript character count. Keep those
// records readable for order history. New versions follow the merchant portal format.
const storedWechatKey=z.string().length(32);
export const MerchantSchema=z.discriminatedUnion('channel',[z.object({channel:z.literal('wechat'),...common,certificateSerial:z.string().min(10).max(100),platformSerial:z.string().min(10).max(100),platformPublicKey:pem,apiV3Key:storedWechatKey}).strict(),z.object({channel:z.literal('alipay'),...common,alipayPublicKey:pem}).strict()]);export type Merchant=z.infer<typeof MerchantSchema>;
function invalidMerchantKey(field:'privateKey'|'platformPublicKey'|'alipayPublicKey'|'apiV3Key'):never {
 if(field==='apiV3Key')fail('PAYMENT_WECHAT_KEY_INVALID',400,'微信 APIv3 密钥须为 32 位半角数字或英文字母');
 if(field==='privateKey')fail('PAYMENT_SIGNING_KEY_INVALID',400,'请填写有效的 PEM 格式 RSA 商户签名私钥');
 const label=field==='platformPublicKey'?'微信平台':'支付宝';
 fail('PAYMENT_VERIFICATION_KEY_INVALID',400,'请填写'+label+'的 RSA 验签公钥或平台证书');
}

export function parseMerchantInput(input:unknown):Merchant {
 const result=MerchantSchema.safeParse(input);
 if(result.success)return result.data;
 for(const issue of result.error.issues) {
  const field=issue.path[0];
  if(field==='privateKey'||field==='platformPublicKey'||field==='alipayPublicKey'||field==='apiV3Key')invalidMerchantKey(field);
 }
 throw result.error;
}

function checkMerchantKeys(config:Merchant) {
 if(config.channel==='wechat' && (config.apiV3Key.length!==32 || /[^A-Za-z0-9]/.test(config.apiV3Key)))invalidMerchantKey('apiV3Key');
 try {
  const key=createPrivateKey(config.privateKey);
  if(key.asymmetricKeyType!=='rsa')throw Error();
  createSign('RSA-SHA256').update('configuration-check').sign(key);
 } catch {invalidMerchantKey('privateKey');}
 const field=config.channel==='wechat'?'platformPublicKey':'alipayPublicKey';
 const pem=config.channel==='wechat'?config.platformPublicKey:config.alipayPublicKey;
 try {
  // createPublicKey also derives a public key from a private PEM. The verification
  // field must contain only public material supplied by the payment platform.
  if(pem.includes('PRIVATE KEY-----')||createPublicKey(pem).asymmetricKeyType!=='rsa')throw Error();
 } catch {invalidMerchantKey(field);}
}

export async function merchant(channel:string,configId?:string){const row=(await pool.query('SELECT * FROM merchant_configs WHERE '+(configId?'id=$1':'channel=$1 AND enabled=true ORDER BY created_at DESC,id DESC LIMIT 1'),[configId??channel])).rows[0];return row?{id:row.id,config:MerchantSchema.parse(JSON.parse(decrypt(row.secret_cipher,row.id)))}:null;}
export async function saveMerchant(config:Merchant){checkMerchantKeys(config);const mid=id();await pool.query('INSERT INTO merchant_configs VALUES($1,$2,$3,$4,$5,$6,$7,now())',[mid,config.channel,config.appId,config.merchantId,config.notifyUrl,config.enabled,encrypt(JSON.stringify(config),mid)]);return mid;}
export async function paymentChannels(){return await Promise.all(['wechat','alipay'].map(async channel=>({id:channel,name:channel==='wechat'?'微信支付':'支付宝',configured:!!await merchant(channel)})));}
function sign(text:string,key:string){return createSign('RSA-SHA256').update(text).sign(key,'base64');}
function verify(text:string,signature:string,key:string){try{return createVerify('RSA-SHA256').update(text).verify(key,signature,'base64');}catch{return false;}}
function money(fen:string){const v=BigInt(fen);return `${v/100n}.${(v%100n).toString().padStart(2,'0')}`;}
function fen(yuan:string){return yuanToFen(yuan);}
export function alipaySigningString(p:Record<string,string>){return Object.keys(p).filter(k=>!['sign','sign_type'].includes(k)&&p[k]!=='').sort().map(k=>k+'='+p[k]).join('&');}
function alipayRequestString(p:Record<string,string>){return Object.keys(p).filter(k=>k!=='sign'&&p[k]!=='').sort().map(k=>k+'='+p[k]).join('&');}
function verifyWechat(c:Extract<Merchant,{channel:'wechat'}>,headers:Record<string,any>,raw:string){const timestamp=String(headers['wechatpay-timestamp']??''),nonce=String(headers['wechatpay-nonce']??''),signature=String(headers['wechatpay-signature']??'');if(!/^\d{10}$/.test(timestamp)||Math.abs(Date.now()/1000-Number(timestamp))>300||headers['wechatpay-serial']!==c.platformSerial||!nonce||!verify(`${timestamp}\n${nonce}\n${raw}\n`,signature,c.platformPublicKey))fail('PAYMENT_SIGNATURE_INVALID',401);}
async function dispatchCheckout(order:any){const m=await merchant(order.channel);if(!m)return null;const locked=await pool.query("UPDATE orders SET checkout_started=true,checkout_state='creating',payment_next_query_at=now()+interval '30 seconds',merchant_config_id=$2 WHERE id=$1 AND checkout_started=false AND status='pending' AND expires_at>now() RETURNING id",[order.id,m.id]);if(!locked.rowCount)return null;const c=m.config;let checkoutUrl:string;if(c.channel==='wechat'){const path='/v3/pay/transactions/native',timestamp=String(Math.floor(Date.now()/1000)),nonce=randomBytes(16).toString('hex');const body=JSON.stringify({appid:c.appId,mchid:c.merchantId,description:'织序创作积分',out_trade_no:order.id.replaceAll('-',''),notify_url:c.notifyUrl,time_expire:new Date(order.expires_at).toISOString(),amount:{total:Number(order.amount_fen),currency:'CNY'}});const signature=sign(`POST\n${path}\n${timestamp}\n${nonce}\n${body}\n`,c.privateKey);const r=await safeRequest('https://api.mch.weixin.qq.com'+path,{payment:'wechat',method:'POST',headers:{Authorization:`WECHATPAY2-SHA256-RSA2048 mchid="${c.merchantId}",nonce_str="${nonce}",timestamp="${timestamp}",serial_no="${c.certificateSerial}",signature="${signature}"`,'Content-Type':'application/json',Accept:'application/json'},body:Buffer.from(body),limit:65536,deadlineMs:15000});verifyWechat(c,r.headers,r.bytes.toString());checkoutUrl=JSON.parse(r.bytes.toString()).code_url;}else{const p:Record<string,string>={app_id:c.appId,method:'alipay.trade.precreate',format:'JSON',charset:'utf-8',sign_type:'RSA2',timestamp:new Date(Date.now()+8*3600000).toISOString().slice(0,19).replace('T',' '),version:'1.0',notify_url:c.notifyUrl,biz_content:JSON.stringify({out_trade_no:order.id.replaceAll('-',''),total_amount:money(order.amount_fen),subject:'织序创作积分',timeout_express:'15m'})};p.sign=sign(alipayRequestString(p),c.privateKey);const r=await safeRequest('https://openapi.alipay.com/gateway.do',{payment:'alipay',method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded;charset=utf-8'},body:Buffer.from(new URLSearchParams(p).toString()),limit:65536,deadlineMs:15000});checkoutUrl=verifiedAlipayResponse(r.bytes.toString(),'alipay_trade_precreate_response',c.alipayPublicKey).qr_code;}
if(typeof checkoutUrl!=='string'||checkoutUrl.length>4096||!(/^(https:\/\/|weixin:\/\/)/.test(checkoutUrl)))fail('PAYMENT_RESPONSE_INVALID',502);await pool.query("UPDATE orders SET merchant_config_id=$2,checkout_url=$3,checkout_state='ready' WHERE id=$1",[order.id,m.id,checkoutUrl]);return checkoutUrl;}
export async function createCheckout(order:any){try{return await dispatchCheckout(order);}catch(error){await pool.query("UPDATE orders SET checkout_state='uncertain',payment_last_error_code='PAYMENT_CREATE_UNCERTAIN' WHERE id=$1 AND checkout_started=true AND checkout_url IS NULL",[order.id]);throw error;}}
export type VerifiedPayment={eventId:string;orderId:string;transactionId:string;amountFen:string;paidAmountFen:string|null;cashExplicit:boolean;currency:string;appId:string;merchantId:string};
export function verifyNotification(config:Merchant,headers:Record<string,any>,raw:string):VerifiedPayment{if(config.channel==='wechat'){verifyWechat(config,headers,raw);const body=JSON.parse(raw);if(body.event_type!=='TRANSACTION.SUCCESS'||body.resource?.algorithm!=='AEAD_AES_256_GCM')fail('PAYMENT_EVENT_INVALID');const r=body.resource,b=Buffer.from(r.ciphertext,'base64'),d=createDecipheriv('aes-256-gcm',Buffer.from(config.apiV3Key),Buffer.from(r.nonce));d.setAAD(Buffer.from(r.associated_data??''));d.setAuthTag(b.subarray(-16));const data=JSON.parse(Buffer.concat([d.update(b.subarray(0,-16)),d.final()]).toString());if(data.trade_state!=='SUCCESS')fail('PAYMENT_EVENT_INVALID');return {eventId:body.id,orderId:data.out_trade_no,transactionId:data.transaction_id,amountFen:String(data.amount.total),paidAmountFen:paymentCash('wechat',data,String(data.amount.total)),cashExplicit:data.amount.payer_total!==undefined,currency:data.amount.currency,appId:data.appid,merchantId:data.mchid};}const p:Record<string,string>={};for(const [k,v]of new URLSearchParams(raw)){if(k in p)fail('PAYMENT_EVENT_INVALID');p[k]=v;}if(p.sign_type!=='RSA2'||!verify(alipaySigningString(p),p.sign,config.alipayPublicKey)||!['TRADE_SUCCESS','TRADE_FINISHED'].includes(p.trade_status))fail('PAYMENT_SIGNATURE_INVALID',401);const time=Date.parse(p.notify_time.replace(' ','T')+'+08:00');if(!Number.isFinite(time)||Math.abs(Date.now()-time)>24*3600000)fail('PAYMENT_NOTIFICATION_EXPIRED');return {eventId:p.notify_id,orderId:p.out_trade_no,transactionId:p.trade_no,amountFen:fen(p.total_amount),paidAmountFen:paymentCash('alipay',p,fen(p.total_amount)),cashExplicit:p.buyer_pay_amount!==undefined,currency:'CNY',appId:p.app_id,merchantId:p.seller_id};}
function notificationOrderId(channel:string,raw:string){let candidate:unknown;if(channel==='wechat'){// The encrypted resource cannot identify its order before authentication: try bound configurations only.
 return null;}const values=new URLSearchParams(raw).getAll('out_trade_no');if(values.length!==1)fail('PAYMENT_EVENT_INVALID');candidate=values[0];return normalizeOrderId(candidate);}
export function normalizeOrderId(value:unknown){if(typeof value!=='string'||!/^([a-f0-9]{32}|[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12})$/.test(value))fail('PAYMENT_IDENTITY_INVALID',400);return value.length===32?value.replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/,'$1-$2-$3-$4-$5'):value;}
export async function fulfill(channel:string,raw:string,headers:Record<string,any>){
 const candidate=notificationOrderId(channel,raw);
 const configs=candidate?(await pool.query('SELECT merchant_config_id AS id FROM orders WHERE id=$1 AND channel=$2',[candidate,channel])).rows:(await pool.query("SELECT DISTINCT m.id FROM merchant_configs m JOIN orders o ON o.merchant_config_id=m.id WHERE m.channel=$1",[channel])).rows;
 let verified:VerifiedPayment|undefined,matched:any;
 for(const row of configs){if(!row.id)continue;const m=await merchant(channel,row.id);if(!m)continue;try{const v=verifyNotification(m.config,headers,raw),oid=normalizeOrderId(v.orderId);const bound=(await pool.query('SELECT merchant_config_id FROM orders WHERE id=$1 AND channel=$2',[oid,channel])).rows[0];if(bound?.merchant_config_id!==m.id)continue;verified=v;matched=m;break;}catch{}}
 if(!verified)fail('PAYMENT_SIGNATURE_INVALID',401);const v=verified;if(v.appId!==matched.config.appId||v.merchantId!==matched.config.merchantId||v.currency!=='CNY'||!v.eventId||!v.transactionId)fail('PAYMENT_IDENTITY_INVALID',400);const oid=normalizeOrderId(v.orderId);
 await tx(async c=>{await c.query('SELECT pg_advisory_xact_lock(hashtextextended($1,0))',[channel+':'+v.eventId]);const existing=(await c.query('SELECT * FROM payment_events WHERE channel=$1 AND event_id=$2',[channel,v.eventId])).rows[0];if(existing){if(existing.body_digest!==hash(raw))fail('PAYMENT_EVENT_CONFLICT',409);return;}
 const o=(await c.query('SELECT * FROM orders WHERE id=$1 FOR UPDATE',[oid])).rows[0];if(!o||o.channel!==channel||o.amount_fen!==v.amountFen||o.merchant_config_id!==matched.id)fail('PAYMENT_ORDER_MISMATCH',409);
 if(o.channel_transaction_id&&o.channel_transaction_id!==v.transactionId)fail('PAYMENT_TRANSACTION_CONFLICT',409);
 if(['refund_pending','refunded'].includes(o.status)){if(o.channel_transaction_id!==v.transactionId)fail('PAYMENT_TRANSACTION_CONFLICT',409);await rememberPaymentCash(c,o,v.paidAmountFen,v.cashExplicit);}
 else if(['expired','reconciliation_required'].includes(o.status)||(o.status==='pending'&&o.expires_at<new Date())){await rememberPaymentCash(c,o,v.paidAmountFen,v.cashExplicit);await c.query("INSERT INTO payment_reconciliations(id,channel,event_id,order_id,transaction_id,amount_fen,currency,merchant_config_id,state,reason,body_digest) VALUES($1,$2,$3,$4,$5,$6,$7,$8,'pending','verified late payment',$9)",[id(),channel,v.eventId,o.id,v.transactionId,v.amountFen,v.currency,matched.id,hash(raw)]);await c.query('UPDATE payment_reconciliations SET paid_amount_fen=$3,cash_explicit=$4 WHERE channel=$1 AND event_id=$2',[channel,v.eventId,v.paidAmountFen,v.cashExplicit]);await c.query("UPDATE orders SET status='reconciliation_required',channel_transaction_id=$2,payment_next_query_at=now() WHERE id=$1",[o.id,v.transactionId]);}
 else{if(!['pending','paid'].includes(o.status))fail('PAYMENT_ORDER_MISMATCH',409);await settleVerifiedPayment(c,o,v.transactionId,v.paidAmountFen,undefined,v.cashExplicit);}
 await c.query('INSERT INTO payment_events VALUES($1,$2,$3,$4,now())',[channel,v.eventId,hash(raw),o.id]);});
}
export function verifiedAlipayResponse(text:string,name:string,key:string){
 if(!/^[a-z_]+_response$/.test(name))fail('PAYMENT_RESPONSE_INVALID',502);
 const parsed=JSON.parse(text),matches=[...text.matchAll(new RegExp('"'+name+'"\\s*:','g'))];
 if(matches.length!==1||[...text.matchAll(/"sign"\s*:/g)].length!==1)fail('PAYMENT_RESPONSE_INVALID',502);
 let from=matches[0].index!+matches[0][0].length;while(/\s/.test(text[from]))from++;
 let depth=0,quoted=false,escaped=false,end=from;
 for(;end<text.length;end++){const ch=text[end];if(quoted){if(escaped)escaped=false;else if(ch==='\\')escaped=true;else if(ch==='"')quoted=false;}else if(ch==='"')quoted=true;else if(ch==='{')depth++;else if(ch==='}'&&--depth===0){end++;break;}}
 const signed=text.slice(from,end);if(!verify(signed,parsed.sign,key)||JSON.stringify(JSON.parse(signed))!==JSON.stringify(parsed[name])||parsed[name]?.code!=='10000')fail('PAYMENT_RESPONSE_INVALID',502);return parsed[name];
}
export async function gateway(config:Merchant,method:string,payload?:Record<string,unknown>,httpMethod='POST'){if(config.channel==='wechat'){const body=payload?JSON.stringify(payload):'',timestamp=String(Math.floor(Date.now()/1000)),nonce=randomBytes(16).toString('hex');const signature=sign(`${httpMethod}\n${method}\n${timestamp}\n${nonce}\n${body}\n`,config.privateKey);const r=await safeRequest('https://api.mch.weixin.qq.com'+method,{payment:'wechat',method:httpMethod,headers:{Authorization:`WECHATPAY2-SHA256-RSA2048 mchid="${config.merchantId}",nonce_str="${nonce}",timestamp="${timestamp}",serial_no="${config.certificateSerial}",signature="${signature}"`,'Content-Type':'application/json',Accept:'application/json'},body:body?Buffer.from(body):undefined,limit:65536,deadlineMs:15000});verifyWechat(config,r.headers,r.bytes.toString());return JSON.parse(r.bytes.toString());}const p:Record<string,string>={app_id:config.appId,method,format:'JSON',charset:'utf-8',sign_type:'RSA2',timestamp:new Date(Date.now()+8*3600000).toISOString().slice(0,19).replace('T',' '),version:'1.0',biz_content:JSON.stringify(payload??{})};p.sign=sign(alipayRequestString(p),config.privateKey);const r=await safeRequest('https://openapi.alipay.com/gateway.do',{payment:'alipay',method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded;charset=utf-8'},body:Buffer.from(new URLSearchParams(p).toString()),limit:65536,deadlineMs:15000});return verifiedAlipayResponse(r.bytes.toString(),method.replaceAll('.','_')+'_response',config.alipayPublicKey);}
type Reconciliation = {
 id:string; order_id:string; transaction_id:string; channel:string; currency:string;
 amount_fen:string; merchant_config_id:string; state:string; paid_amount_fen:string|null; cash_explicit:boolean;
};

async function closeRelatedReconciliations(c:DB,r:Reconciliation,actor:string,reason:string) {
 const {rows}=await c.query(`UPDATE payment_reconciliations SET state='resolved'
  WHERE order_id=$1 AND transaction_id=$2 AND channel=$3 AND currency=$4
    AND amount_fen=$5 AND merchant_config_id=$6 AND state='pending' RETURNING id`,
  [r.order_id,r.transaction_id,r.channel,r.currency,r.amount_fen,r.merchant_config_id]);
 if(rows.length)await c.query(`INSERT INTO audit(id,actor_id,permission,resource_id,action,reason)
  SELECT gen_random_uuid(),$1,'billing.adjust',record_id::text,'payment-reconciliation',$3
  FROM unnest($2::uuid[]) AS records(record_id)`,[actor,rows.map(row=>row.id),reason]);
}

export async function reconcilePayment(reconciliationId:string,actor:string,reason:string) {
 const {rows:[rec]}=await pool.query<Reconciliation>('SELECT * FROM payment_reconciliations WHERE id=$1',[reconciliationId]);
 if(!rec)fail('NOT_FOUND',404);
 const resolved={id:rec.id,status:'resolved'};
 if(rec.state==='resolved')return resolved;
 // Earlier versions resolved one event at a time. A matching settled event is durable
 // evidence for the same transaction even after a refund changes its gateway state.
 const prior=await pool.query(`SELECT 1 FROM payment_reconciliations
  WHERE order_id=$1 AND transaction_id=$2 AND channel=$3 AND currency=$4
    AND amount_fen=$5 AND merchant_config_id=$6 AND state='resolved' LIMIT 1`,
  [rec.order_id,rec.transaction_id,rec.channel,rec.currency,rec.amount_fen,rec.merchant_config_id]);
 if(prior.rowCount) {
  await tx(async c=>{
   await c.query('SELECT id FROM orders WHERE id=$1 FOR UPDATE',[rec.order_id]);
   await closeRelatedReconciliations(c,rec,actor,reason);
  });
  return resolved;
 }
 const o=(await pool.query('SELECT * FROM orders WHERE id=$1',[rec.order_id])).rows[0];
 const m=await merchant(rec.channel,rec.merchant_config_id);
 if(!m)fail('PAYMENT_UNCONFIGURED',503);
 const {verifiedQueryPayment}=await import('./payments-recovery.js');
 const result=await verifiedQueryPayment(o,m.config);
 if(!result || result.transactionId!==rec.transaction_id)fail('PAYMENT_QUERY_UNCONFIRMED',409);
 await resolveVerifiedReconciliation(rec.id,actor,reason,
  result.cashExplicit?result.paidAmountFen:rec.cash_explicit?rec.paid_amount_fen:result.paidAmountFen,
  result.cashExplicit||rec.cash_explicit);
 return resolved;
}

export async function resolveVerifiedReconciliation(reconciliationId:string,actor:string,reason:string,cash?:string|null,cashExplicit=false) {
 await tx(async c=>{
  const snapshot=(await c.query('SELECT order_id FROM payment_reconciliations WHERE id=$1',[reconciliationId])).rows[0];
  if(!snapshot)fail('NOT_FOUND',404);
  const o=(await c.query('SELECT * FROM orders WHERE id=$1 FOR UPDATE',[snapshot.order_id])).rows[0];
  const {rows:[r]}=await c.query<Reconciliation>('SELECT * FROM payment_reconciliations WHERE id=$1 FOR UPDATE',[reconciliationId]);
  if(r.state==='resolved')return;
  if(!['reconciliation_required','paid'].includes(o.status)||o.amount_fen!==r.amount_fen||o.merchant_config_id!==r.merchant_config_id||o.channel!==r.channel||r.currency!=='CNY')fail('PAYMENT_ORDER_MISMATCH',409);
  if(o.channel_transaction_id && o.channel_transaction_id!==r.transaction_id)fail('PAYMENT_TRANSACTION_CONFLICT',409);
  await settleVerifiedPayment(c,o,r.transaction_id,cash===undefined?r.paid_amount_fen:cash,actor,cash===undefined?r.cash_explicit:cashExplicit);
  await closeRelatedReconciliations(c,r,actor,reason);
 });
}
