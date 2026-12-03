import {paymentCash,settleVerifiedPayment,rememberPaymentCash,yuanToFen} from './affiliate-accounting.js';
import {pool,tx} from '@zhixu/db';
import {gateway,merchant,type Merchant} from './payments.js';
import {fail,id,ledger,hash} from './security.js';

// A query is a signed, read-only request against the immutable merchant version bound at dispatch.
export async function verifiedQueryPayment(order:any,config:Merchant):Promise<{transactionId:string;paidAmountFen:string|null;cashExplicit:boolean}|null>{
 const out=order.id.replaceAll('-','');
 if(config.channel!==order.channel)fail('PAYMENT_QUERY_IDENTITY_MISMATCH',409);
 if(config.channel==='wechat'){
  const r=await gateway(config,'/v3/pay/transactions/out-trade-no/'+out+'?mchid='+encodeURIComponent(config.merchantId),undefined,'GET');
  if(r.out_trade_no!==out||r.appid!==config.appId||r.mchid!==config.merchantId)fail('PAYMENT_QUERY_IDENTITY_MISMATCH',409);
  if(r.trade_state!=='SUCCESS')return null;
  if(String(r.amount?.total)!==order.amount_fen||r.amount?.currency!=='CNY'||typeof r.transaction_id!=='string'||!r.transaction_id)fail('PAYMENT_QUERY_AMOUNT_MISMATCH',409);
  return {transactionId:r.transaction_id,paidAmountFen:paymentCash('wechat',r,order.amount_fen),cashExplicit:r.amount?.payer_total!==undefined};
 }
 const r=await gateway(config,'alipay.trade.query',{out_trade_no:out});
 if(r.out_trade_no!==out||((r.seller_user_id??r.seller_id)!==undefined&&(r.seller_user_id??r.seller_id)!==config.merchantId)||(r.app_id!==undefined&&r.app_id!==config.appId))fail('PAYMENT_QUERY_IDENTITY_MISMATCH',409);
 if(!['TRADE_SUCCESS','TRADE_FINISHED'].includes(r.trade_status))return null;
 if(yuanToFen(r.total_amount)!==order.amount_fen||typeof r.trade_no!=='string'||!r.trade_no)fail('PAYMENT_QUERY_AMOUNT_MISMATCH',409);
 if(r.trans_currency!==undefined&&r.trans_currency!=='CNY')fail('PAYMENT_QUERY_AMOUNT_MISMATCH',409);
 return {transactionId:r.trade_no,paidAmountFen:paymentCash('alipay',r,order.amount_fen),cashExplicit:r.buyer_pay_amount!==undefined};
}
function queryable(staff=false) {
 const cash=staff?"(affiliate_cash_pending OR (affiliate_agent_id IS NULL AND NOT payment_cash_explicit))":"affiliate_cash_pending";
 return `checkout_started=true AND merchant_config_id IS NOT NULL AND (status IN ('pending','expired') OR (status='paid' AND ${cash}))`;
}
export async function queryPayment(orderId:string,options:{force?:boolean}={}):Promise<{queried:boolean;confirmed?:boolean;errorCode?:string}>{
 const token=id();const claimed=(await pool.query(`UPDATE orders SET payment_query_token=$2,payment_query_lease_until=now()+interval '45 seconds' WHERE id=$1 AND ${queryable(options.force)} AND (payment_query_lease_until IS NULL OR payment_query_lease_until<now()) AND ($3 OR (payment_next_query_at<=now() AND (created_at>now()-interval '7 days' OR affiliate_cash_pending))) RETURNING *`,[orderId,token,!!options.force])).rows[0];
 if(!claimed)return {queried:false};
 let errorCode:string|null=null,confirmed=false;
 try{
  const m=await merchant(claimed.channel,claimed.merchant_config_id);if(!m)fail('PAYMENT_UNCONFIGURED',503);
  const evidence=await verifiedQueryPayment(claimed,m.config);
  if(evidence)await tx(async c=>{
   const o=(await c.query('SELECT * FROM orders WHERE id=$1 FOR UPDATE',[orderId])).rows[0];
   if(o.payment_query_token!==token)return;
   if(o.channel_transaction_id&&o.channel_transaction_id!==evidence.transactionId)fail('PAYMENT_TRANSACTION_CONFLICT',409);
   if(['refund_pending','refunded'].includes(o.status)){if(o.channel_transaction_id!==evidence.transactionId)fail('PAYMENT_TRANSACTION_CONFLICT',409);await rememberPaymentCash(c,o,evidence.paidAmountFen,evidence.cashExplicit);return;}
   if(!['pending','expired','reconciliation_required','paid'].includes(o.status)||o.merchant_config_id!==claimed.merchant_config_id||o.amount_fen!==claimed.amount_fen)fail('PAYMENT_ORDER_MISMATCH',409);
   if(o.status!=='paid'&&(o.status!=='pending'||o.expires_at<new Date())){
    await rememberPaymentCash(c,o,evidence.paidAmountFen,evidence.cashExplicit);
    const event='query:'+evidence.transactionId;
    await c.query("INSERT INTO payment_reconciliations(id,channel,event_id,order_id,transaction_id,amount_fen,currency,merchant_config_id,state,reason,body_digest) VALUES($1,$2,$3,$4,$5,$6,'CNY',$7,'pending','verified late payment recovered by signed gateway query',$8) ON CONFLICT(channel,event_id) DO NOTHING",[id(),o.channel,event,o.id,evidence.transactionId,o.amount_fen,o.merchant_config_id,hash(JSON.stringify({orderId:o.id,transactionId:evidence.transactionId,amount:o.amount_fen}))]);
    await c.query('UPDATE payment_reconciliations SET paid_amount_fen=$3,cash_explicit=$4 WHERE channel=$1 AND event_id=$2 AND NOT cash_explicit',[o.channel,event,evidence.paidAmountFen,evidence.cashExplicit]);
    await c.query("UPDATE orders SET status='reconciliation_required',channel_transaction_id=$2 WHERE id=$1",[o.id,evidence.transactionId]);return;
   }
   await settleVerifiedPayment(c,o,evidence.transactionId,evidence.paidAmountFen,undefined,evidence.cashExplicit);
   if(o.status!=='paid'){
    await c.query("INSERT INTO audit(id,permission,resource_id,action,reason) VALUES($1,'billing.adjust',$2,'payment-auto-recovery','Signed gateway query verified order, merchant, amount and transaction')",[id(),o.id]);
   }
   await c.query("UPDATE payment_reconciliations SET state='resolved' WHERE order_id=$1 AND state='pending' AND transaction_id=$2",[o.id,evidence.transactionId]);confirmed=true;
  });
 }catch(error){const code=(error as any)?.code;errorCode=typeof code==='string'&&/^PAYMENT_[A-Z_]+$/.test(code)?code:'PAYMENT_QUERY_UNAVAILABLE';}
 const seconds=Math.min(3600,30*2**Math.min(claimed.payment_query_attempts,7));
 await pool.query("UPDATE orders SET payment_query_attempts=payment_query_attempts+1,payment_last_checked_at=now(),payment_last_error_code=$3,payment_next_query_at=now()+($4*interval '1 second'),payment_query_token=NULL,payment_query_lease_until=NULL,checkout_state=CASE WHEN checkout_state='creating' THEN 'uncertain' ELSE checkout_state END WHERE id=$1 AND payment_query_token=$2",[orderId,token,errorCode,seconds]);
 return {queried:true,confirmed,...(errorCode?{errorCode}:{})};
}
export async function recoverPayments(options:{limit?:number}={}){
 const limit=Math.max(1,Math.min(10,options.limit??5));
 const due=(await pool.query(`SELECT id FROM orders WHERE ${queryable()} AND (created_at>now()-interval '7 days' OR affiliate_cash_pending) AND payment_next_query_at<=now() AND (payment_query_lease_until IS NULL OR payment_query_lease_until<now()) ORDER BY payment_next_query_at,id LIMIT $1`,[limit])).rows;
 // Bounded concurrency keeps an unavailable gateway from occupying database connections or the executor loop.
 return await Promise.all(due.map(o=>queryPayment(o.id)));
}
