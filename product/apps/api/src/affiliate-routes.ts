import {decidePending,grantAgency,latestApplication,listApplications,lockApplicant,reviewApplication,submitApplication} from './affiliate-applications.js';
import {registerPromotionRoutes} from './promotion-report.js';
import type {FastifyRequest} from 'fastify';
import {z} from 'zod';
import {pool,tx,type DB} from '@zhixu/db';
import {audit,fail,id,idem} from './security.js';
import {affiliateById,affiliateCustomers,affiliateEntries,affiliateForUser,listAffiliates,pendingAffiliateOrders} from './affiliate-views.js';

const reason=z.string().trim().min(3).max(500);
const rate=z.number().int().min(0).max(10000);
const userEmail=z.string().trim().email().max(254).transform(s=>s.toLowerCase());
const agentParams=z.object({id:z.guid()});
const createTerms={rateBps:rate.nullable().default(null),reason};
const agentCreate=z.union([
  z.object({email:userEmail,...createTerms}).strict(),
  z.object({userId:z.guid(),...createTerms}).strict(),
]);
const payout=z.object({
  amountFen:z.string().regex(/^[1-9]\d{0,17}$/),
  reference:z.string().max(200).transform(s=>s.normalize('NFKC').trim().toUpperCase()).pipe(z.string().min(4).max(100)),
  reason,
}).strict();

type Session = {subject_id:string;permissions:string[]};
type Guards = {
  route:(method:string,path:string,handler:(req:FastifyRequest)=>Promise<unknown>)=>unknown;
  user:(req:FastifyRequest)=>Promise<{subject_id:string}>;
  admin:(req:FastifyRequest,permission:string,recent?:boolean)=>Promise<Session>;
};

export async function bindRegistrationAffiliate(c:DB, userId:string, code:string) {
  const result=await c.query(`
    INSERT INTO affiliate_referrals(user_id,agent_id)
    SELECT $1,a.id FROM affiliate_agents a JOIN users owner ON owner.id=a.user_id
    WHERE a.code=$2 AND a.user_id<>$1 AND owner.status='active'`,[userId,code.trim().toUpperCase()]);
  if (!result.rowCount) fail('AFFILIATE_CODE_INVALID',400,'代理 ID 无效，请核对后重填，或留空注册');
}

async function recordPayout(agentId:string,actor:string,key:unknown,b:z.infer<typeof payout>) {
  return tx(async c=>{
    // A bank reference identifies a single real transfer, even across administrators and retries.
    await c.query('SELECT pg_advisory_xact_lock(hashtextextended($1,0))',['affiliate-transfer:'+b.reference]);
    const found=(await c.query('SELECT id,agent_id,delta_fen FROM affiliate_entries WHERE payout_reference=$1',[b.reference])).rows[0];
    const entryId=found?.id??id();
    const previous=await idem(c,actor,'affiliate-payout',key,{agentId,...b},entryId);
    if (found) {
      if (found.agent_id!==agentId || BigInt(found.delta_fen)!==-BigInt(b.amountFen)) {
        fail('AFFILIATE_REFERENCE_CONFLICT',409,'这个打款流水号已登记，请核对收款代理和金额');
      }
      return {id:found.id};
    }
    if (previous) fail('AFFILIATE_PAYOUT_CONFLICT',409,'登记状态需要核对，请刷新代理流水');
    const agent=await c.query('SELECT id FROM affiliate_agents WHERE id=$1 FOR UPDATE',[agentId]);
    if (!agent.rowCount) fail('AFFILIATE_NOT_FOUND',404,'找不到该代理');
    const {rows:[totals]}=await c.query('SELECT COALESCE(SUM(delta_fen),0)::text AS balance FROM affiliate_entries WHERE agent_id=$1',[agentId]);
    if (BigInt(totals.balance)<BigInt(b.amountFen)) fail('AFFILIATE_BALANCE_INSUFFICIENT',409,'本次金额超过当前可结算佣金');
    await c.query(`INSERT INTO affiliate_entries(id,agent_id,kind,delta_fen,payout_reference,created_by,note)
      VALUES($1,$2,'payout',-$3::bigint,$4,$5,$6)`,[entryId,agentId,b.amountFen,b.reference,actor,b.reason]);
    await audit(c,actor,'billing.adjust',entryId,'affiliate-payout',b.reason);
    return {id:entryId};
  });
}

export function registerAffiliateRoutes({route,user,admin}:Guards) {
  registerPromotionRoutes({route,admin});
  route('GET','/affiliate/me',async req=>{
    const s=await user(req);
    const [agent,application,settings]=await Promise.all([
      affiliateForUser(s.subject_id),latestApplication(s.subject_id),
      pool.query('SELECT public_site_url FROM affiliate_settings WHERE singleton'),
    ]);
    return {agent,application,publicSiteUrl:settings.rows[0]?.public_site_url??null};
  });
  route('POST','/affiliate/applications',async req=>{
    const s=await user(req);
    const {note}=z.object({note:z.string().trim().min(3).max(500)}).strict().parse(req.body);
    return submitApplication(s.subject_id,note);
  });
  route('GET','/admin/affiliates/applications',async req=>{
    await admin(req,'billing.read');
    return listApplications(req.query);
  });
  route('POST','/admin/affiliates/applications/:id/review',async req=>{
    const s=await admin(req,'billing.adjust',true);
    const {id:applicationId}=agentParams.parse(req.params);
    const body=z.object({decision:z.enum(['approve','reject']),reason}).strict().parse(req.body);
    return reviewApplication(applicationId,s.subject_id,req.headers['idempotency-key'],body);
  });
  for (const part of ['customers','entries','pending-orders'] as const) {
    const details=(agentId:string,params:unknown,fullEmail:boolean,isAdmin:boolean)=>{
      if (part==='customers') return affiliateCustomers(agentId,params,fullEmail);
      if (part==='pending-orders') return pendingAffiliateOrders(agentId,params,isAdmin);
      return affiliateEntries(agentId,params,fullEmail,isAdmin);
    };
    route('GET','/affiliate/me/'+part,async req=>{
      const s=await user(req);
      const {rows:[a]}=await pool.query('SELECT id FROM affiliate_agents WHERE user_id=$1',[s.subject_id]);
      if (!a) fail('AFFILIATE_REQUIRED',403,'此账号尚未开通代理');
      return details(a.id,req.query,false,false);
    });
    route('GET','/admin/affiliates/:id/'+part,async req=>{
      const s=await admin(req,'billing.read');
      const {id:agentId}=agentParams.parse(req.params);
      const exists=await pool.query('SELECT id FROM affiliate_agents WHERE id=$1',[agentId]);
      if (!exists.rowCount) fail('AFFILIATE_NOT_FOUND',404,'找不到该代理');
      return details(agentId,req.query,s.permissions.includes('users.read'),true);
    });
  }

  route('GET','/admin/affiliates/settings',async req=>{
    await admin(req,'billing.read');
    const {rows:[s]}=await pool.query('SELECT default_rate_bps FROM affiliate_settings WHERE singleton');
    return {defaultRateBps:s.default_rate_bps};
  });
  route('POST','/admin/affiliates/settings',async req=>{
    const s=await admin(req,'prices.publish',true);
    const b=z.object({defaultRateBps:rate,expectedRateBps:rate.optional(),reason}).strict().parse(req.body);
    return tx(async c=>{
      const {rows:[current]}=await c.query('SELECT default_rate_bps FROM affiliate_settings WHERE singleton FOR UPDATE');
      if (current.default_rate_bps!==b.defaultRateBps) {
        if (b.expectedRateBps!==undefined && b.expectedRateBps!==current.default_rate_bps) {
          fail('AFFILIATE_RATE_CHANGED',409,'默认比例已被调整，请刷新后重新确认');
        }
        await c.query('UPDATE affiliate_settings SET default_rate_bps=$1 WHERE singleton',[b.defaultRateBps]);
        await audit(c,s.subject_id,'prices.publish','affiliate-default','affiliate-default-rate',
          `${current.default_rate_bps/100}% → ${b.defaultRateBps/100}% · ${b.reason}`);
      }
      return {defaultRateBps:b.defaultRateBps};
    });
  });
  route('GET','/admin/affiliates',async req=>{
    await admin(req,'billing.read');
    return listAffiliates(req.query);
  });
  route('GET','/admin/affiliates/:id',async req=>{
    await admin(req,'billing.read');
    return affiliateById(agentParams.parse(req.params).id);
  });
  route('POST','/admin/affiliates',async req=>{
    const s=await admin(req,'billing.adjust',true);
    const b=agentCreate.parse(req.body);
    if (b.rateBps!==null && !s.permissions.includes('prices.publish')) fail('FORBIDDEN',403,'单独设置佣金比例需要定价权限');
    const agentId=await tx(async c=>{
      const aid=id();
      const existing=await idem(c,s.subject_id,'affiliate-create',req.headers['idempotency-key'],b,aid);
      if (existing) return existing;
      const owner=await lockApplicant(c,b);
      await grantAgency(c,owner,aid,s.subject_id,b.rateBps,b.reason);
      await decidePending(c,owner.id,s.subject_id,'approve','管理员已直接开通代理',b.reason);
      return aid;
    });
    return affiliateById(agentId);
  });
  route('POST','/admin/affiliates/:id/rate',async req=>{
    const s=await admin(req,'prices.publish',true);
    const {id:aid}=agentParams.parse(req.params);
    const b=z.object({rateBps:rate.nullable(),expectedRateBps:rate.nullable().optional(),reason}).strict().parse(req.body);
    await tx(async c=>{
      const {rows:[current]}=await c.query('SELECT rate_bps FROM affiliate_agents WHERE id=$1 FOR UPDATE',[aid]);
      if (!current) fail('AFFILIATE_NOT_FOUND',404,'找不到该代理');
      if (current.rate_bps===b.rateBps) return;
      if (b.expectedRateBps!==undefined && b.expectedRateBps!==current.rate_bps) {
        fail('AFFILIATE_RATE_CHANGED',409,'该代理的比例已被调整，请刷新后重新确认');
      }
      await c.query('UPDATE affiliate_agents SET rate_bps=$2 WHERE id=$1',[aid,b.rateBps]);
      const label=(v:number|null)=>v===null?'跟随默认比例':`${v/100}%`;
      await audit(c,s.subject_id,'prices.publish',aid,'affiliate-rate',`${label(current.rate_bps)} → ${label(b.rateBps)} · ${b.reason}`);
    });
    return affiliateById(aid);
  });
  route('POST','/admin/affiliates/:id/payouts',async req=>{
    const s=await admin(req,'billing.adjust',true);
    const {id:agentId}=agentParams.parse(req.params);
    return recordPayout(agentId,s.subject_id,req.headers['idempotency-key'],payout.parse(req.body));
  });
}
