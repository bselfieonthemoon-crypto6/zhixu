import type {DB} from '@zhixu/db';
import {fail,id,ledger} from './security.js';
// Alipay yuan fields permit integers and one or two decimal places; never use floats.
export function yuanToFen(value:unknown):string {
 const match=/^(\d{1,12})(?:\.(\d{1,2}))?$/.exec(String(value));
 if(!match)fail('PAYMENT_AMOUNT_INVALID');
 return (BigInt(match[1])*100n+BigInt((match[2]??'').padEnd(2,'0'))).toString();
}

// Only authenticated buyer-cash fields establish the commission basis. Merchant
// receipts and nominal totals cannot establish what the buyer actually paid.
export function paymentCash(channel:string,data:any,total:string):string|null {
 const currencies=channel==='wechat'
  ? [data.amount?.currency,data.amount?.payer_currency]
  : [data.currency,data.trans_currency,data.pay_currency,data.buyer_pay_currency,data.settle_currency];
 if(currencies.some(v=>v!==undefined && v!=='CNY'))fail('PAYMENT_CURRENCY_INVALID');
 const raw=channel==='wechat'?data.amount?.payer_total:data.buyer_pay_amount;
 if(raw===undefined)return null;
 let cash:string;
 if(channel==='wechat'){
  if(!/^\d+$/.test(String(raw)))fail('PAYMENT_AMOUNT_INVALID');
  cash=BigInt(String(raw)).toString();
 }else cash=yuanToFen(raw);
 if(BigInt(cash)>BigInt(total))fail('PAYMENT_AMOUNT_INVALID');
 return cash;
}
export async function snapshotAffiliateOrder(c:DB,orderId:string,userId:string){
 // Admin transfers lock this same buyer. Read the effective parent after that lock is acquired.
 await c.query('SELECT id FROM users WHERE id=$1 FOR SHARE',[userId]);
 await c.query(`UPDATE orders o
  SET affiliate_agent_id=a.id,affiliate_rate_bps=COALESCE(a.rate_bps,s.default_rate_bps)
  FROM affiliate_direct_members r JOIN affiliate_agents a ON a.id=r.agent_id CROSS JOIN affiliate_settings s
  WHERE o.id=$1 AND o.user_id=$2 AND r.user_id=o.user_id AND a.user_id<>o.user_id AND s.singleton`,[orderId,userId]);
}
// The caller holds the order row lock. Persist uncertainty even before late-payment review.
export async function rememberPaymentCash(c:DB,o:any,cash:string|null,explicit=false){
 if(explicit && o.payment_cash_explicit && o.paid_amount_fen!==cash)
  fail('PAYMENT_CASH_CONFLICT',409);
 if(o.payment_cash_explicit)return;
 const uncertain=!explicit && (!!o.affiliate_agent_id || o.payment_cash_uncertain || cash===null);
 const selected=uncertain?null:cash;
 await c.query(`UPDATE orders SET paid_amount_fen=$2,payment_cash_explicit=$3,
  payment_cash_uncertain=$4,affiliate_cash_pending=CASE WHEN $2::bigint IS NULL THEN affiliate_cash_pending ELSE false END WHERE id=$1`,[o.id,selected,explicit,uncertain]);
 o.paid_amount_fen=selected;
 o.payment_cash_explicit=explicit;
 o.payment_cash_uncertain=uncertain;
}

export async function settleVerifiedPayment(c:DB,o:any,transactionId:string,cash:string|null,actor?:string,explicit=false){
 await rememberPaymentCash(c,o,cash,explicit);
 if(['refund_pending','refunded'].includes(o.status))return;
 // Replays must agree with recorded cash, but never repeat settlement.
 if(o.status==='paid' && !o.affiliate_cash_pending)return;
 if(o.status!=='paid')
  await ledger(c,o.user_id,BigInt(o.credit_units),0n,'payment','payment:'+o.id,'支付渠道确认充值',actor);
 const pending=!!o.affiliate_agent_id && o.paid_amount_fen===null;
 if(o.affiliate_agent_id && !pending){
  await c.query('SELECT id FROM affiliate_agents WHERE id=$1 FOR UPDATE',[o.affiliate_agent_id]);
  const commission=(BigInt(o.paid_amount_fen)*BigInt(o.affiliate_rate_bps)+5000n)/10000n;
  await c.query(`INSERT INTO affiliate_entries(id,agent_id,kind,delta_fen,order_id)
   VALUES($1,$2,'earn',$3,$4) ON CONFLICT DO NOTHING`,
   [id(),o.affiliate_agent_id,commission.toString(),o.id]);
 }
 await c.query(`UPDATE orders SET status='paid',channel_transaction_id=$2,
  affiliate_cash_pending=$3 WHERE id=$1`,[o.id,transactionId,pending]);
}

export async function reverseAffiliateCommission(c:DB,o:any,refundId:string){
 if(!o.affiliate_agent_id)return;
 await c.query('SELECT id FROM affiliate_agents WHERE id=$1 FOR UPDATE',[o.affiliate_agent_id]);
 await c.query(`INSERT INTO affiliate_entries(id,agent_id,kind,delta_fen,order_id,refund_id)
  SELECT $1,agent_id,'refund',-delta_fen,order_id,$2 FROM affiliate_entries
  WHERE order_id=$3 AND kind='earn' ON CONFLICT DO NOTHING`,[id(),refundId,o.id]);
 // A refund before cash confirmation has no earnings to reverse and must never accrue later.
 await c.query('UPDATE orders SET affiliate_cash_pending=false WHERE id=$1',[o.id]);
}
