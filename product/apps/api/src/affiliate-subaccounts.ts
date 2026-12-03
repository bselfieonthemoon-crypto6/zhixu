import {pool, tx, type DB} from '@zhixu/db';
import {z} from 'zod';
import type {FastifyRequest} from 'fastify';
import {audit, fail, id} from './security.js';
import {lockApplicant} from './affiliate-applications.js';

const target = z.object({id:z.guid()});
const edit = z.object({
  expectedRevision:z.guid().nullable(),
  assignment:z.object({
    code:z.string().trim().min(1).max(64).transform(s=>s.toUpperCase()),
  }).strict().nullable(),
  reason:z.string().trim().min(3).max(500),
}).strict();

type Guards = {
  route:(method:string,path:string,handler:(req:FastifyRequest)=>Promise<unknown>)=>unknown;
  admin:(req:FastifyRequest,permission:string,recent?:boolean)=>Promise<{subject_id:string;permissions:string[]}>;
};

async function readAssignment(db:DB|typeof pool,userId:string) {
  const {rows:[row]}=await db.query(`SELECT designated.code AS override_code,s.revision,s.assigned_at,
    inviter.code AS registered_code,parent.code AS effective_code
    FROM users u
    LEFT JOIN affiliate_subaccounts s ON s.user_id=u.id LEFT JOIN affiliate_agents designated ON designated.id=s.agent_id
    LEFT JOIN affiliate_referrals r ON r.user_id=u.id LEFT JOIN affiliate_agents inviter ON inviter.id=r.agent_id
    LEFT JOIN affiliate_direct_members m ON m.user_id=u.id LEFT JOIN affiliate_agents parent ON parent.id=m.agent_id
    WHERE u.id=$1`,[userId]);
  if (!row) fail('NOT_FOUND',404,'找不到该用户');
  const assignment=row.revision?{code:row.override_code,revision:row.revision,active:row.assigned_at!==null}:null;
  return {assignment,registeredCode:row.registered_code,effectiveCode:row.effective_code};
}

export function registerSubaccountSettings({route,admin}:Guards) {
  const path='/admin/users/:id/affiliate-subaccount';
  async function manager(req:FastifyRequest,recent=false) {
    const actor=await admin(req,'billing.adjust',recent);
    if (!actor.permissions.includes('users.read')) fail('FORBIDDEN',403);
    return actor;
  }
  route('GET',path,async req=>{
    await manager(req);
    return readAssignment(pool,target.parse(req.params).id);
  });
  route('PUT',path,async req=>{
    const actor=await manager(req,true);
    const userId=target.parse(req.params).id;
    const b=edit.parse(req.body);
    return tx(async c=>{
      // Reciprocal assignments may target different users. Serialize hierarchy edits before checking ancestry.
      await c.query("SELECT pg_advisory_xact_lock(hashtextextended('affiliate-downline-hierarchy',0))");
      const user=await lockApplicant(c,{userId});
      const {assignment:old,effectiveCode,registeredCode}=await readAssignment(c,userId);
      if ((old?.revision??null)!==b.expectedRevision)
        fail('SUBACCOUNT_CHANGED',409,'归属已变更，请重新打开下线归属设置');
      if (!old && !b.assignment) return {saved:true};
      if (b.assignment) {
        const {code}=b.assignment;
        if (old?.code===code && old.active) return {saved:true};
        const {rows:[agent]}=await c.query(`SELECT a.id,a.user_id FROM affiliate_agents a
          JOIN users owner ON owner.id=a.user_id WHERE a.code=$1 AND owner.status='active'`,[code]);
        if (!agent) fail('AFFILIATE_NOT_FOUND',400,'找不到已启用的代理，请核对代理 ID');
        if (user.status!=='active' || agent.user_id===userId)
          fail('SUBACCOUNT_INVALID',400,'请选择已启用的用户，所属代理须为其他账号');
        await c.query(`INSERT INTO affiliate_subaccounts(user_id,agent_id,revision,assigned_at) VALUES($1,$2,$3,now())
          ON CONFLICT(user_id) DO UPDATE SET agent_id=excluded.agent_id,revision=excluded.revision,assigned_at=now()`,
          [userId,agent.id,id()]);
      } else {
        await c.query('DELETE FROM affiliate_subaccounts WHERE user_id=$1',[userId]);
      }
      // Clearing an assignment can also restore a registration referrer. Check the resulting relation.
      const loop=await c.query(`WITH RECURSIVE ancestors(user_id) AS (
        SELECT a.user_id FROM affiliate_direct_members m JOIN affiliate_agents a ON a.id=m.agent_id WHERE m.user_id=$1
        UNION
        SELECT a.user_id FROM ancestors p JOIN affiliate_direct_members m ON m.user_id=p.user_id
          JOIN affiliate_agents a ON a.id=m.agent_id
      ) SELECT 1 FROM ancestors WHERE user_id=$1`,[userId]);
      if (loop.rowCount) fail('AFFILIATE_CYCLE',409,'此设置会让上下线归属形成循环，请选择其他上级代理');
      await audit(c,actor.subject_id,'billing.adjust',userId,'affiliate-subaccount',
        (effectiveCode??'无')+' → '+(b.assignment?.code??registeredCode??'无')+' · '+b.reason);
      return {saved:true};
    });
  });
}
