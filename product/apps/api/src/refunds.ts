import {reverseAffiliateCommission,settleVerifiedPayment} from './affiliate-accounting.js';
import {pool,tx} from '@zhixu/db';import {id,fail,ledger,idem,audit} from './security.js';import {merchant,gateway} from './payments.js';
export async function reserveRefund(orderId:string,actor:string,key:string,reason:string){const rid=id();return await tx(async c=>{const old=await idem(c,actor,'order-refund',key,{orderId,reason},rid);if(old)return old;const order=(await c.query('SELECT * FROM orders WHERE id=$1 FOR UPDATE',[orderId])).rows[0];if(!order||order.status!=='paid'||!order.merchant_config_id)fail('REFUND_ORDER_INVALID',409);if((await c.query("SELECT id FROM refunds WHERE order_id=$1 AND state<>'closed'",[order.id])).rowCount)fail('REFUND_ALREADY_EXISTS',409);await ledger(c,order.user_id,-BigInt(order.credit_units),BigInt(order.credit_units),'refund_reserve','refund-reserve:'+rid,'退款前锁定未使用积分',actor);await c.query("INSERT INTO refunds VALUES($1,$2,'reserved',$3,$4,$5,now())",[rid,order.id,order.amount_fen,order.credit_units,reason]);await c.query("UPDATE orders SET status='refund_pending' WHERE id=$1",[order.id]);await audit(c,actor,'billing.adjust',order.id,'refund-reserve',reason);return rid;});}
export async function applyRefundState(rid:string,state:'succeeded'|'processing'|'uncertain'|'closed',actor:string){
 await tx(async c=>{
  const {rows:[r]}=await c.query('SELECT * FROM refunds WHERE id=$1 FOR UPDATE',[rid]);
  if(!r)fail('NOT_FOUND',404);
  if(r.state==='succeeded'||r.state==='closed')return;
  const {rows:[o]}=await c.query('SELECT * FROM orders WHERE id=$1 FOR UPDATE',[r.order_id]);
  // Match the payment lock order: order, buyer wallet, then affiliate.
  if(state==='succeeded'){
   await ledger(c,o.user_id,0n,-BigInt(r.credit_units),'refund_reversal','refund-reversal:'+r.id,'支付渠道确认退款，扣回锁定积分',actor);
   await reverseAffiliateCommission(c,o,r.id);
   await c.query("UPDATE orders SET status='refunded' WHERE id=$1",[o.id]);
  }else if(state==='closed'){
   await ledger(c,o.user_id,BigInt(r.credit_units),-BigInt(r.credit_units),'refund_release','refund-release:'+r.id,'渠道确认退款关闭，释放锁定积分',actor);
   await c.query("UPDATE orders SET status='paid' WHERE id=$1",[o.id]);
   // Cash can arrive while the payment is locked for a refund. Apply it once the refund closes.
   await settleVerifiedPayment(c,{...o,status:'paid',affiliate_cash_pending:!!o.affiliate_agent_id},
      o.channel_transaction_id,o.paid_amount_fen,actor,o.payment_cash_explicit);
  }
  await c.query('UPDATE refunds SET state=$2 WHERE id=$1',[rid,state]);
  await audit(c,actor,'billing.adjust',rid,'refund-'+state,r.reason);
 });
}
export async function processRefund(rid:string,actor:string,queryOnly=false){const r=(await pool.query('SELECT * FROM refunds WHERE id=$1',[rid])).rows[0];if(!r)fail('NOT_FOUND',404);if(['succeeded','closed'].includes(r.state))return r;if(!queryOnly){const dispatched=await pool.query("UPDATE refunds SET state='dispatching' WHERE id=$1 AND state='reserved' RETURNING id",[rid]);if(!dispatched.rowCount)return r;}const o=(await pool.query('SELECT * FROM orders WHERE id=$1',[r.order_id])).rows[0];const m=await merchant(o.channel,o.merchant_config_id);if(!m)fail('PAYMENT_UNCONFIGURED',503);try{let state:'succeeded'|'processing'|'uncertain'|'closed'='uncertain';if(m.config.channel==='wechat'){const path='/v3/refund/domestic/refunds'+(queryOnly?'/'+rid.replaceAll('-',''):'');const result=await gateway(m.config,path,queryOnly?undefined:{transaction_id:o.channel_transaction_id,out_refund_no:rid.replaceAll('-',''),reason:r.reason,amount:{refund:Number(r.amount_fen),total:Number(o.amount_fen),currency:'CNY'}},queryOnly?'GET':'POST');if(result.out_refund_no!==rid.replaceAll('-','')||result.transaction_id!==o.channel_transaction_id||String(result.amount?.refund)!==r.amount_fen||String(result.amount?.total)!==o.amount_fen||result.amount?.currency!=='CNY')fail('REFUND_RESPONSE_MISMATCH',502);state=result.status==='SUCCESS'?'succeeded':result.status==='CLOSED'?'closed':['PROCESSING','ABNORMAL'].includes(result.status)?'processing':'uncertain';}else{const result=await gateway(m.config,queryOnly?'alipay.trade.fastpay.refund.query':'alipay.trade.refund',{trade_no:o.channel_transaction_id,out_request_no:rid.replaceAll('-',''),...(queryOnly?{}:{refund_amount:`${BigInt(r.amount_fen)/100n}.${(BigInt(r.amount_fen)%100n).toString().padStart(2,'0')}`,refund_reason:r.reason})});if(result.trade_no!==o.channel_transaction_id)fail('REFUND_RESPONSE_MISMATCH',502);if(queryOnly&&result.out_request_no!==rid.replaceAll('-',''))fail('REFUND_RESPONSE_MISMATCH',502);const confirmedAmount=result.refund_fee??result.refund_amount;if((queryOnly?result.refund_status==='REFUND_SUCCESS':result.fund_change==='Y')&&confirmedAmount!==`${BigInt(r.amount_fen)/100n}.${(BigInt(r.amount_fen)%100n).toString().padStart(2,'0')}`)fail('REFUND_RESPONSE_MISMATCH',502);state=queryOnly?result.refund_status==='REFUND_SUCCESS'?'succeeded':'processing':result.fund_change==='Y'?'succeeded':'processing';}await applyRefundState(rid,state,actor);}catch{await applyRefundState(rid,'uncertain',actor);}return (await pool.query('SELECT * FROM refunds WHERE id=$1',[rid])).rows[0];}
