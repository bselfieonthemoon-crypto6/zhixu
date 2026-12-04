import type {FastifyRequest} from 'fastify';
import {pool, tx, type DB} from '@zhixu/db';
import {z} from 'zod';
import {audit, fail, id, idem} from './security.js';

const amountFen = z.string().regex(/^[1-9]\d{0,17}$/);
const reason = z.string().trim().min(3).max(500);
const reference = z.string().max(200).transform(value=>value.normalize('NFKC').trim().toUpperCase())
  .pipe(z.string().min(4).max(100));
const agent = z.object({id:z.guid()});
const settlement = agent.extend({settlementId:z.guid()});
const create = z.object({amountFen,reason}).strict();
const resolve = z.discriminatedUnion('decision',[
  z.object({decision:z.literal('paid'),amountFen,reference,reason}).strict(),
  z.object({decision:z.literal('cancelled'),reason}).strict(),
]);
const legacyPayout = create.extend({reference}).strict();

type Guards = {
  route:(method:string,path:string,handler:(req:FastifyRequest)=>Promise<unknown>)=>unknown;
  user:(req:FastifyRequest)=>Promise<{subject_id:string}>;
  admin:(req:FastifyRequest,permission:string,recent?:boolean)=>Promise<{subject_id:string}>;
};

async function lockAgent(c:DB, agentId:string) {
  const agent = await c.query('SELECT id FROM affiliate_agents WHERE id=$1 FOR UPDATE',[agentId]);
  if (!agent.rowCount) fail('AFFILIATE_NOT_FOUND',404,'找不到该代理');
}

async function ensurePayoutAvailable(c:DB, agentId:string, amount:string) {
  const pending = await c.query("SELECT 1 FROM affiliate_settlements WHERE agent_id=$1 AND status='pending'",[agentId]);
  if (pending.rowCount) fail('AFFILIATE_SETTLEMENT_PENDING',409,'已有待打款结算单，请先处理该单');
  const {rows:[totals]} = await c.query('SELECT COALESCE(SUM(delta_fen),0)::text AS balance FROM affiliate_entries WHERE agent_id=$1',[agentId]);
  if (BigInt(totals.balance)<BigInt(amount)) fail('AFFILIATE_BALANCE_INSUFFICIENT',409,'本次金额超过当前可结算佣金');
}

async function lockTransfer(c:DB, reference:string) {
  await c.query('SELECT pg_advisory_xact_lock(hashtextextended($1,0))',['affiliate-transfer:'+reference]);
}

async function insertPayout(c:DB, entryId:string, agentId:string, actor:string, body:z.infer<typeof legacyPayout>) {
  await c.query(`INSERT INTO affiliate_entries(id,agent_id,kind,delta_fen,payout_reference,created_by,note)
    VALUES($1,$2,'payout',-$3::bigint,$4,$5,$6)`,[entryId,agentId,body.amountFen,body.reference,actor,body.reason]);
  await audit(c,actor,'billing.adjust',entryId,'affiliate-payout',body.reason);
}

async function recordLegacyPayout(agentId:string, actor:string, key:unknown, body:z.infer<typeof legacyPayout>) {
  return tx(async c=>{
    await lockTransfer(c,body.reference);
    const {rows:[found]} = await c.query('SELECT id,agent_id,delta_fen FROM affiliate_entries WHERE payout_reference=$1',[body.reference]);
    const entryId = found?.id??id();
    const previous = await idem(c,actor,'affiliate-payout',key,{agentId,...body},entryId);
    if (found) {
      if (found.agent_id!==agentId || BigInt(found.delta_fen)!==-BigInt(body.amountFen)) {
        fail('AFFILIATE_REFERENCE_CONFLICT',409,'这个打款流水号已登记，请核对收款代理和金额');
      }
      return {id:found.id};
    }
    if (previous) fail('AFFILIATE_PAYOUT_CONFLICT',409,'登记状态需要核对，请刷新代理流水');
    await lockAgent(c,agentId);
    await ensurePayoutAvailable(c,agentId,body.amountFen);
    await insertPayout(c,entryId,agentId,actor,body);
    return {id:entryId};
  });
}

async function prepareSettlement(agentId:string, actor:string, key:unknown, body:z.infer<typeof create>) {
  return tx(async c=>{
    const settlementId = id();
    const previous = await idem(c,actor,'affiliate-settlement-create',key,{agentId,...body},settlementId);
    if (previous) return {id:previous};
    await lockAgent(c,agentId);
    await ensurePayoutAvailable(c,agentId,body.amountFen);
    await c.query('INSERT INTO affiliate_settlements(id,agent_id,amount_fen,created_by,create_reason) VALUES($1,$2,$3,$4,$5)',
      [settlementId,agentId,body.amountFen,actor,body.reason]);
    await audit(c,actor,'billing.adjust',settlementId,'affiliate-settlement-created',body.reason);
    return {id:settlementId};
  });
}

async function resolveSettlement(agentId:string, settlementId:string, actor:string, key:unknown, body:z.infer<typeof resolve>) {
  return tx(async c=>{
    await idem(c,actor,'affiliate-settlement-resolve',key,{agentId,settlementId,...body},settlementId);
    if (body.decision==='paid') await lockTransfer(c,body.reference);
    await lockAgent(c,agentId);
    const {rows:[current]} = await c.query(`SELECT s.amount_fen::text,s.status,e.payout_reference
      FROM affiliate_settlements s LEFT JOIN affiliate_entries e ON e.id=s.payout_entry_id
      WHERE s.id=$1 AND s.agent_id=$2`,[settlementId,agentId]);
    if (!current) fail('AFFILIATE_SETTLEMENT_NOT_FOUND',404,'找不到该代理的结算单');
    if (body.decision==='paid' && body.amountFen!==current.amount_fen)
      fail('AFFILIATE_SETTLEMENT_AMOUNT_MISMATCH',409,'实际转账金额须与结算单金额一致');
    if (current.status!=='pending') {
      if (current.status===body.decision && (body.decision==='cancelled' || current.payout_reference===body.reference))
        return {id:settlementId,status:current.status};
      fail('AFFILIATE_SETTLEMENT_RESOLVED',409,'结算单已处理，请刷新查看最新结果');
    }
    let payoutEntryId = null;
    if (body.decision==='paid') {
      const used = await c.query('SELECT 1 FROM affiliate_entries WHERE payout_reference=$1',[body.reference]);
      if (used.rowCount) fail('AFFILIATE_REFERENCE_CONFLICT',409,'此转账流水号已登记，请核对原记录');
      payoutEntryId = id();
      // A refund can reduce the balance after the transfer. Record the completed transfer against its reservation.
      await insertPayout(c,payoutEntryId,agentId,actor,body);
    }
    await c.query(`UPDATE affiliate_settlements SET status=$2,resolved_by=$3,resolve_reason=$4,resolved_at=now(),payout_entry_id=$5
      WHERE id=$1`,[settlementId,body.decision,actor,body.reason,payoutEntryId]);
    await audit(c,actor,'billing.adjust',settlementId,'affiliate-settlement-'+body.decision,body.reason);
    return {id:settlementId,status:body.decision};
  });
}

async function listSettlements(agentId:string, query:unknown, adminView:boolean) {
  const {cursor,limit} = z.object({cursor:z.guid().optional(),limit:z.coerce.number().int().min(1).max(100).default(30)}).parse(query??{});
  const {rows} = await pool.query(`
    SELECT s.id,s.status,s.amount_fen::text AS "amountFen",s.created_at AS "createdAt",
      s.resolved_at AS "resolvedAt",e.payout_reference AS reference
      ${adminView ? `,a.email AS "createdByEmail",s.create_reason AS "createReason",s.resolve_reason AS "resolveReason",
        CASE WHEN s.status='pending' THEN
          (SELECT coalesce(sum(delta_fen),0)::text FROM affiliate_entries WHERE agent_id=s.agent_id)
        END AS "currentBalanceFen"` : ''}
    FROM affiliate_settlements s LEFT JOIN affiliate_entries e ON e.id=s.payout_entry_id
    ${adminView ? 'JOIN admins a ON a.id=s.created_by' : ''}
    WHERE s.agent_id=$1 AND ($2::uuid IS NULL OR (s.created_at,s.id) <
      (SELECT created_at,id FROM affiliate_settlements WHERE agent_id=$1 AND id=$2))
    ORDER BY s.created_at DESC,s.id DESC LIMIT $3`,[agentId,cursor??null,limit+1]);
  const items = rows.slice(0,limit);
  return {items,nextCursor:rows.length>limit ? items.at(-1)?.id : null};
}

export function registerAffiliateSettlements({route,user,admin}:Guards) {
  route('GET','/affiliate/me/settlements',async req=>{
    const actor = await user(req);
    const {rows:[own]} = await pool.query('SELECT id FROM affiliate_agents WHERE user_id=$1',[actor.subject_id]);
    if (!own) fail('AFFILIATE_REQUIRED',403,'此账号尚未开通代理');
    return listSettlements(own.id,req.query,false);
  });
  const path = '/admin/affiliates/:id/settlements';
  route('GET',path,async req=>{
    await admin(req,'billing.read');
    const {id} = agent.parse(req.params);
    const exists = await pool.query('SELECT 1 FROM affiliate_agents WHERE id=$1',[id]);
    if (!exists.rowCount) fail('AFFILIATE_NOT_FOUND',404,'找不到该代理');
    return listSettlements(id,req.query,true);
  });
  route('POST',path,async req=>{
    const actor = await admin(req,'billing.adjust',true);
    return prepareSettlement(agent.parse(req.params).id,actor.subject_id,req.headers['idempotency-key'],create.parse(req.body));
  });
  route('POST',path+'/:settlementId/resolve',async req=>{
    const actor = await admin(req,'billing.adjust',true);
    const {id,settlementId} = settlement.parse(req.params);
    return resolveSettlement(id,settlementId,actor.subject_id,req.headers['idempotency-key'],resolve.parse(req.body));
  });
  route('POST','/admin/affiliates/:id/payouts',async req=>{
    const actor = await admin(req,'billing.adjust',true);
    return recordLegacyPayout(agent.parse(req.params).id,actor.subject_id,req.headers['idempotency-key'],legacyPayout.parse(req.body));
  });
}
