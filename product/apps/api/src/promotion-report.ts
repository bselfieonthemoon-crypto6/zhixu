import {isIP} from 'node:net';
import {z} from 'zod';
import type {FastifyRequest} from 'fastify';
import {pool,tx} from '@zhixu/db';
import {publicIP} from '@zhixu/providers-server';
import {audit,fail} from './security.js';

export const promotionSource=z.enum(['direct','douyin','xiaohongshu','wechat','bilibili','weibo','other']);

type Routes = {
  route:(method:string,path:string,handler:(req:FastifyRequest)=>Promise<unknown>)=>unknown;
  admin:(req:FastifyRequest,permission:string,recent?:boolean)=>Promise<{subject_id:string}>;
};

// This address is only used to compose a share link. The service never fetches it.
function publicSite(input:string|null):string|null {
  if (!input?.trim()) return null;
  const invalid=()=>fail('PROMOTION_SITE_INVALID',400,'请输入正式用户前端的公网 HTTPS 地址，不含账号、查询参数或页面锚点');
  let url:URL;
  try {url=new URL(input.trim());} catch {return invalid();}
  const host=url.hostname.replace(/^\[|\]$/g,'').replace(/\.$/,'').toLowerCase();
  const internal=['localhost','local','internal','lan','home','test','invalid'].some(s=>host===s||host.endsWith('.'+s));
  if (url.protocol!=='https:'||url.username||url.password||url.search||url.hash||internal||
    (isIP(host)?!publicIP(host):!host.includes('.'))) return invalid();
  return url.href;
}

export function registerPromotionRoutes({route,admin}:Routes) {
  route('GET','/admin/affiliates/promotion',async req=>{
    await admin(req,'billing.read');
    const {days}=z.object({days:z.coerce.number().pipe(z.union([z.literal(0),z.literal(7),z.literal(30),z.literal(90)])).default(30)}).parse(req.query??{});
    // Both counts and receipts use the registration cohort. Pre-aggregation prevents
    // repeat purchases or multiple refund events from counting a customer twice.
    const [summary,channels]=await Promise.all([
      pool.query(`SELECT public_site_url AS "publicSiteUrl",default_rate_bps AS "defaultRateBps",
          coalesce(b.outstanding,0)::text AS "outstandingFen",coalesce(b.paid_out,0)::text AS "paidOutFen",
          coalesce(b.reserved,0)::text AS "reservedPayoutFen",
          (SELECT count(*)::int FROM affiliate_agents) AS agents,
          (SELECT count(*)::int FROM affiliate_applications WHERE status='pending') AS "pendingApplications"
        FROM affiliate_settings CROSS JOIN (
          SELECT sum(greatest(balance-coalesce(pending.amount_fen,0),0)) AS outstanding,
                 sum(paid) AS paid_out,sum(pending.amount_fen) AS reserved
          FROM (SELECT agent_id,sum(delta_fen) AS balance,-sum(delta_fen) FILTER (WHERE kind='payout') AS paid
                FROM affiliate_entries GROUP BY agent_id) by_agent
          LEFT JOIN affiliate_settlements pending ON pending.agent_id=by_agent.agent_id AND pending.status='pending'
        ) b WHERE singleton`),
      pool.query(`WITH customers AS (
        SELECT u.id,coalesce(u.promotion_source,'untracked') AS source,
          CASE WHEN r.agent_id IS NOT NULL THEN 'agent' WHEN u.promotion_source IS NOT NULL THEN 'owner' ELSE 'organic' END AS origin
        FROM users u LEFT JOIN affiliate_referrals r ON r.user_id=u.id
        WHERE $1::int=0 OR u.created_at>=now()-make_interval(days=>$1)
      ), per_user AS (
        SELECT c.id,c.source,c.origin,
          bool_or(o.paid_amount_fen>0 AND o.payment_cash_explicit AND NOT o.payment_cash_uncertain) AS paid,
          coalesce(sum(o.paid_amount_fen) FILTER (WHERE o.status<>'refunded' AND o.payment_cash_explicit AND NOT o.payment_cash_uncertain),0) AS net,
          count(o.id) FILTER (WHERE o.status<>'refunded' AND (o.paid_amount_fen IS NULL OR NOT o.payment_cash_explicit OR o.payment_cash_uncertain)) AS unconfirmed
        FROM customers c LEFT JOIN orders o ON o.user_id=c.id AND o.status IN ('paid','refund_pending','refunded')
        GROUP BY c.id,c.source,c.origin
      )
      SELECT source,origin,count(*)::int AS registrations,count(*) FILTER (WHERE paid)::int AS "payingUsers",
        sum(net)::text AS "netPaidFen",sum(unconfirmed)::int AS "unconfirmedOrders" FROM per_user GROUP BY origin,source
      ORDER BY count(*) DESC,origin,source`,[days]),
    ]);
    return {...summary.rows[0],days,channels:channels.rows};
  });

  route('POST','/admin/affiliates/promotion-site',async req=>{
    const actor=await admin(req,'admins.manage',true);
    const b=z.object({publicSiteUrl:z.string().max(2048).nullable(),expectedPublicSiteUrl:z.string().max(2048).nullable(),reason:z.string().trim().min(3).max(500)}).strict().parse(req.body);
    const site=publicSite(b.publicSiteUrl);
    return tx(async c=>{
      const {rows:[current]}=await c.query('SELECT public_site_url FROM affiliate_settings WHERE singleton FOR UPDATE');
      if (current.public_site_url===site) return {publicSiteUrl:site};
      if (current.public_site_url!==b.expectedPublicSiteUrl) fail('PROMOTION_SITE_CHANGED',409,'推广官网已变更，请刷新后核对');
      await c.query('UPDATE affiliate_settings SET public_site_url=$1 WHERE singleton',[site]);
      await audit(c,actor.subject_id,'admins.manage','affiliate-site','promotion-site',b.reason);
      return {publicSiteUrl:site};
    });
  });
}
