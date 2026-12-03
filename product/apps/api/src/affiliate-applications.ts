import {randomBytes} from 'node:crypto';
import {pool, tx, type DB} from '@zhixu/db';
import {z} from 'zod';
import {audit, fail, id, idem} from './security.js';

const queueParams = z.object({
  status: z.enum(['pending','approved','rejected']).default('pending'),
  cursor: z.guid().optional(),
  limit: z.coerce.number().int().min(1).max(100).default(30),
});
const applicationColumns = `a.id, a.user_id AS "userId", a.status, a.note,
  a.review_note AS "reviewNote", a.created_at AS "createdAt", a.reviewed_at AS "reviewedAt"`;

export async function latestApplication(userId: string) {
  const {rows} = await pool.query(`SELECT ${applicationColumns} FROM affiliate_applications a
    WHERE a.user_id=$1 ORDER BY a.created_at DESC, a.id DESC LIMIT 1`, [userId]);
  return rows[0] ?? null;
}

export async function listApplications(query: unknown) {
  const {status,cursor,limit} = queueParams.parse(query ?? {});
  const {rows} = await pool.query(`SELECT ${applicationColumns}, u.email, u.name
    FROM affiliate_applications a JOIN users u ON u.id=a.user_id
    WHERE a.status=$1 AND ($2::uuid IS NULL OR (a.created_at,a.id) <
      (SELECT created_at,id FROM affiliate_applications WHERE id=$2))
    ORDER BY a.created_at DESC,a.id DESC LIMIT $3`, [status,cursor ?? null,limit+1]);
  const items = rows.slice(0,limit);
  return {items,nextCursor:rows.length>limit ? items[limit-1].id : null};
}

// Application submission, direct promotion and review all lock the owning user first.
export async function lockApplicant(c: DB, selector: {userId?: string; email?: string}) {
  const result = selector.userId
    ? await c.query('SELECT id,status FROM users WHERE id=$1 FOR UPDATE',[selector.userId])
    : await c.query('SELECT id,status FROM users WHERE email=$1 FOR UPDATE',[selector.email]);
  const owner = result.rows[0];
  if (!owner) fail('AFFILIATE_USER_UNAVAILABLE',400,'找不到该用户账户');
  return owner;
}

function requireActive(status: string) {
  if (status!=='active') fail('AFFILIATE_USER_UNAVAILABLE',400,'该账户尚未启用，无法开通代理');
}

async function requireNonAgent(c: DB, userId: string) {
  if ((await c.query('SELECT 1 FROM affiliate_agents WHERE user_id=$1',[userId])).rowCount) {
    fail('AFFILIATE_ALREADY_EXISTS',409,'该账户已开通代理');
  }
}

export async function submitApplication(userId: string, note: string) {
  return tx(async c => {
    const owner = await lockApplicant(c,{userId});
    requireActive(owner.status);
    await requireNonAgent(c,userId);
    const pending = await c.query(`SELECT ${applicationColumns} FROM affiliate_applications a
      WHERE user_id=$1 AND status='pending'`,[userId]);
    if (pending.rowCount) {
      if (pending.rows[0].note===note) return pending.rows[0];
      fail('AFFILIATE_APPLICATION_PENDING',409,'已有待审核申请，请刷新查看进度');
    }
    const {rows} = await c.query(`INSERT INTO affiliate_applications AS a(id,user_id,note)
      VALUES($1,$2,$3) RETURNING ${applicationColumns}`,[id(),userId,note]);
    return rows[0];
  });
}

function newCode() {
  const alphabet='23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  return 'ZX-'+Array.from(randomBytes(10),byte=>alphabet[byte&31]).join('');
}

export async function grantAgency(c: DB, owner: {id:string;status:string}, agentId:string,
  actor:string, rateBps:number|null, reason:string) {
  requireActive(owner.status);
  await requireNonAgent(c,owner.id);
  for (let attempt=0;attempt<3;attempt++) {
    const result=await c.query(`INSERT INTO affiliate_agents(id,user_id,code,rate_bps)
      VALUES($1,$2,$3,$4) ON CONFLICT(code) DO NOTHING`,[agentId,owner.id,newCode(),rateBps]);
    if (result.rowCount) {
      const rateLabel=rateBps===null ? '跟随默认比例' : `${rateBps/100}%`;
      await audit(c,actor,'billing.adjust',agentId,'affiliate-create',`${rateLabel} · ${reason}`);
      return;
    }
  }
  fail('AFFILIATE_CODE_UNAVAILABLE',503,'暂时无法分配代理 ID，请重试');
}

export async function decidePending(c:DB,userId:string,actor:string,decision:'approve'|'reject',
  reviewNote:string,auditReason:string) {
  const {rows} = await c.query(`UPDATE affiliate_applications AS a
    SET status=$2,review_note=$3,reviewed_by=$4,reviewed_at=now()
    WHERE user_id=$1 AND status='pending' RETURNING ${applicationColumns}`,
    [userId,decision==='approve'?'approved':'rejected',reviewNote,actor]);
  if (rows[0]) await audit(c,actor,'billing.adjust',rows[0].id,'affiliate-application-'+decision,auditReason);
  return rows[0];
}

export async function reviewApplication(applicationId:string,actor:string,key:unknown,
  body:{decision:'approve'|'reject';reason:string}) {
  return tx(async c => {
    const replay = await idem(c,actor,'affiliate-application-review',key,{applicationId,...body},applicationId);
    const {rows:[application]} = await c.query(`SELECT ${applicationColumns}
      FROM affiliate_applications a WHERE id=$1`,[applicationId]);
    if (!application) fail('AFFILIATE_APPLICATION_NOT_FOUND',404,'找不到该申请');
    if (replay) return application;
    const owner = await lockApplicant(c,{userId:application.userId});
    const {rows:[current]} = await c.query('SELECT status FROM affiliate_applications WHERE id=$1 FOR UPDATE',[applicationId]);
    if (current.status!=='pending') fail('AFFILIATE_APPLICATION_REVIEWED',409,'该申请已处理，请刷新状态');
    if (body.decision==='approve') await grantAgency(c,owner,id(),actor,null,body.reason);
    return decidePending(c,owner.id,actor,body.decision,body.reason,body.reason);
  });
}
