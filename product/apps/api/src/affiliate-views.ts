import {z} from 'zod';
import {pool} from '@zhixu/db';
import type {AffiliateAgent, AffiliateCustomer, AffiliateEntry, AffiliatePage, AffiliatePendingOrder} from '@zhixu/contracts';
import {adminUserSearch} from './admin-search.js';
import {fail} from './security.js';

const pageQuery = z.object({
  cursor: z.guid().optional(),
  limit: z.coerce.number().int().min(1).max(100).default(30),
});

function page<T extends {id:string}>(rows:T[], limit:number):AffiliatePage<T> {
  return {items:rows.slice(0,limit), nextCursor:rows.length>limit ? rows[limit-1].id : null};
}

function customerEmail(email:string|null, full:boolean) {
  if (!email) return null;
  if (full) return email;
  const at=email.lastIndexOf('@');
  return at>0 ? email.slice(0,1)+'***'+email.slice(at) : '***';
}

function customerPhone(phone:string|null, full:boolean) {
  return full || !phone ? phone : phone.slice(0,3)+'****'+phone.slice(-4);
}

// Commission entries remain the agent's financial records after a transfer. Buyer details follow current membership.
const directBuyer = 'EXISTS (SELECT 1 FROM affiliate_direct_members m WHERE m.agent_id=o.affiliate_agent_id AND m.user_id=o.user_id)';
// Refunds only reduce net receipts after they succeed. An order's face value is never proof of buyer cash.
const netReceipt = "o.status IN ('paid','refund_pending') AND o.payment_cash_explicit AND NOT o.payment_cash_uncertain AND o.paid_amount_fen > 0";

// Bound the list page before computing per-agent totals. A detail query selects one agent.
async function agentRows(selection:string, values:unknown[], directOnly=false):Promise<AffiliateAgent[]> {
  const {rows}=await pool.query(`
    WITH selected AS MATERIALIZED (
      SELECT a.*,u.email,u.phone,u.name FROM affiliate_agents a JOIN users u ON u.id=a.user_id ${selection}
    )
    SELECT a.id,a.user_id AS "userId",a.code,a.email,a.phone,a.name,a.rate_bps AS "rateBps",
      COALESCE(a.rate_bps,s.default_rate_bps) AS "effectiveRateBps",
      (SELECT count(*)::int FROM affiliate_direct_members WHERE agent_id=a.id) AS "customerCount",
      (SELECT count(*)::int FROM orders o WHERE o.affiliate_agent_id=a.id AND o.affiliate_cash_pending ${directOnly?'AND '+directBuyer:''}) AS "pendingOrderCount",
      ${directOnly ? 'receipts.*,' : ''}
      coalesce(pending.amount_fen,0)::text AS "reservedPayoutFen",
      greatest(totals."balanceFen"::numeric-coalesce(pending.amount_fen,0),0)::text AS "availablePayoutFen",
      totals.*,a.created_at AS "createdAt"
    FROM selected a CROSS JOIN affiliate_settings s
    LEFT JOIN affiliate_settlements pending ON pending.agent_id=a.id AND pending.status='pending'
    ${directOnly ? `CROSS JOIN LATERAL (
      SELECT count(DISTINCT o.user_id)::int AS "payingCustomerCount",
             coalesce(sum(o.paid_amount_fen),0)::text AS "netPaidFen"
      FROM orders o WHERE o.affiliate_agent_id=a.id AND ${directBuyer} AND ${netReceipt}
    ) receipts` : ''}
    CROSS JOIN LATERAL (
      SELECT COALESCE(SUM(delta_fen) FILTER (WHERE kind='earn'),0)::text AS "grossEarnedFen",
        COALESCE(-SUM(delta_fen) FILTER (WHERE kind='refund'),0)::text AS "reversedFen",
        COALESCE(-SUM(delta_fen) FILTER (WHERE kind='payout'),0)::text AS "paidOutFen",
        COALESCE(SUM(delta_fen),0)::text AS "balanceFen"
      FROM affiliate_entries WHERE agent_id=a.id
    ) totals
    ORDER BY a.created_at DESC,a.id DESC`,values);
  return rows.map(row=>({...row,createdAt:row.createdAt.toISOString()}));
}

export async function listAffiliates(params:unknown) {
  const {limit,cursor}=pageQuery.parse(params??{});
  const search=await adminUserSearch({query:params},'a.user_id',['a.code','u.email','u.phone','u.name','a.user_id::text']);
  const predicates=search.where?[search.where]:[];
  const values=[...search.args] as unknown[];
  if (cursor) {
    predicates.push(`(a.created_at,a.id) < (SELECT created_at,id FROM affiliate_agents WHERE id=$${values.push(cursor)})`);
  }
  const where=predicates.length?'WHERE '+predicates.join(' AND '):'';
  const selection=`${where} ORDER BY a.created_at DESC,a.id DESC LIMIT $${values.push(limit+1)}`;
  return page(await agentRows(selection,values),limit);
}

export async function affiliateById(id:string) {
  const [agent]=await agentRows('WHERE a.id=$1',[id]);
  if (!agent) fail('AFFILIATE_NOT_FOUND',404,'找不到该代理');
  return agent;
}

export async function affiliateForUser(userId:string) {
  const [agent]=await agentRows('WHERE a.user_id=$1',[userId],true);
  return agent??null;
}

export async function affiliateCustomers(agentId:string, params:unknown, fullEmail:boolean, adminView:boolean) {
  const {limit,cursor}=pageQuery.parse(params??{});
  const {rows}=await pool.query(`
    WITH members AS MATERIALIZED (
      SELECT user_id,agent_id,created_at FROM affiliate_direct_members
      WHERE agent_id=$1 AND ($2::uuid IS NULL OR (created_at,user_id) <
        (SELECT created_at,user_id FROM affiliate_direct_members WHERE agent_id=$1 AND user_id=$2))
      ORDER BY created_at DESC,user_id DESC LIMIT $3
    )
    SELECT r.user_id AS id,u.user_number::text,u.email,u.phone,u.promotion_source,r.created_at,orders.*,
      (SELECT coalesce(sum(e.delta_fen),0)::text FROM affiliate_entries e JOIN orders o ON o.id=e.order_id
        WHERE e.agent_id=r.agent_id AND o.user_id=r.user_id) AS commission_fen
    FROM members r JOIN users u ON u.id=r.user_id
    CROSS JOIN LATERAL (
      SELECT count(*)::int AS paid_orders,
             coalesce(sum(o.paid_amount_fen) FILTER (WHERE ${netReceipt}),0)::text AS net_paid_fen
      FROM orders o WHERE o.user_id=r.user_id AND o.affiliate_agent_id=r.agent_id
        AND o.status IN ('paid','refund_pending','refunded')
    ) orders
    ORDER BY r.created_at DESC,r.user_id DESC`,[agentId,cursor??null,limit+1]);
  return page<AffiliateCustomer>(rows.map(r=>({
    ...(!adminView && {userNumber:r.user_number,netPaidFen:r.net_paid_fen}),
    id:r.id,paidOrderCount:r.paid_orders,netCommissionFen:r.commission_fen,phone:customerPhone(r.phone,fullEmail),email:customerEmail(r.email,fullEmail),promotionSource:r.promotion_source,createdAt:r.created_at.toISOString(),
  })),limit);
}

export async function affiliateEntries(agentId:string, params:unknown, fullEmail:boolean, adminView:boolean) {
  const {limit,cursor}=pageQuery.parse(params??{});
  const {rows}=await pool.query(`
    SELECT e.id,e.kind,e.delta_fen,o.id AS order_id,e.payout_reference,e.note,e.created_at,
      o.topup_rule_id,
      ${adminView ? 'o.paid_amount_fen' : 'CASE WHEN o.payment_cash_explicit AND NOT o.payment_cash_uncertain THEN o.paid_amount_fen END'} AS paid_amount_fen,
      o.affiliate_rate_bps,u.email,u.phone,u.user_number::text
    FROM affiliate_entries e LEFT JOIN orders o ON o.id=e.order_id AND ($4::boolean OR ${directBuyer}) LEFT JOIN users u ON u.id=o.user_id
    WHERE e.agent_id=$1 AND ($2::uuid IS NULL OR (e.created_at,e.id) <
      (SELECT created_at,id FROM affiliate_entries WHERE agent_id=$1 AND id=$2))
    ORDER BY e.created_at DESC,e.id DESC LIMIT $3`,[agentId,cursor??null,limit+1,adminView]);
  return page<AffiliateEntry>(rows.map(r=>({
    ...(!adminView && {customerNumber:r.user_number}),
    id:r.id,kind:r.kind,deltaFen:r.delta_fen,orderId:r.order_id,
    orderKind:r.order_id?(r.topup_rule_id?'topup':'package'):null,
    customerPhone:customerPhone(r.phone,fullEmail),customerEmail:r.email?customerEmail(r.email,fullEmail):null,
    paidAmountFen:r.paid_amount_fen,rateBps:r.affiliate_rate_bps,
    reference:r.payout_reference,note:adminView?r.note:'',createdAt:r.created_at.toISOString(),
  })),limit);
}

export async function pendingAffiliateOrders(agentId:string,params:unknown,adminView:boolean) {
  const {limit,cursor}=pageQuery.parse(params??{});
  const {rows}=await pool.query(`
    SELECT o.id,o.topup_rule_id,o.amount_fen,o.affiliate_rate_bps,o.created_at
      ${adminView ? '' : ',(SELECT user_number::text FROM users WHERE id=o.user_id) AS customer_number'} FROM orders o
    WHERE affiliate_agent_id=$1 AND affiliate_cash_pending AND ($4::boolean OR ${directBuyer}) AND ($2::uuid IS NULL OR (created_at,id) <
      (SELECT created_at,id FROM orders WHERE affiliate_agent_id=$1 AND id=$2))
    ORDER BY created_at DESC,id DESC LIMIT $3`,[agentId,cursor??null,limit+1,adminView]);
  return page<AffiliatePendingOrder>(rows.map(r=>({
    ...(!adminView && {customerNumber:r.customer_number}),
    id:r.id,orderKind:r.topup_rule_id?'topup':'package',amountFen:r.amount_fen,rateBps:r.affiliate_rate_bps,createdAt:r.created_at.toISOString(),
  })),limit);
}
