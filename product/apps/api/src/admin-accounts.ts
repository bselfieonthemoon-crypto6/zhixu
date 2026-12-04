import {Secret} from 'otpauth';
import {z} from 'zod';
import type {FastifyRequest,FastifyReply} from 'fastify';
import {pool,tx,type DB} from '@zhixu/db';
import {encrypt,decrypt} from '@zhixu/providers-server';
import {adminSearch} from './admin-search.js';
import {recoveryCodes,recoveryHashes,verifyFactor} from './admin-mfa.js';
import {audit,fail,hash,id,passwordHashAsync,token} from './security.js';

export const adminPermission=z.enum(['users.read','users.sessions.revoke','billing.read','billing.adjust',
  'prices.publish','providers.manage','support.manage','admins.manage','audit.read','prompts.read','prompts.publish']);
const grants=z.array(adminPermission).min(1).max(adminPermission.options.length).transform(v=>[...new Set(v)].sort());
const reason=z.string().trim().min(3).max(500);
const identifier=z.object({id:z.guid()});
const invitation=z.object({invitation:z.string().regex(/^[A-Za-z0-9_-]{43}$/)});
const fields='id,email,permissions,status,access_revision AS revision,created_at AS "createdAt",invite_expires_at AS "inviteExpiresAt"';

type Guards={
  route:(method:string,path:string,handler:(req:FastifyRequest,reply:FastifyReply)=>Promise<unknown>)=>unknown;
  admin:(req:FastifyRequest,permission:string,recent?:boolean)=>Promise<{subject_id:string}>;
};

// Serialize access changes, including a second check of the editor's current authority.
async function editorGrants(c:DB,actor:string) {
  await c.query('SELECT pg_advisory_xact_lock(418018)');
  const {rows:[editor]}=await c.query("SELECT permissions FROM admins WHERE id=$1 AND status='active' FOR UPDATE",[actor]);
  if (!editor?.permissions.includes('admins.manage')) fail('FORBIDDEN',403);
  return new Set<string>([...editor.permissions,'support.manage']);
}

function checkGrants(held:Set<string>,requested:string[]) {
  if (requested.some(p=>!held.has(p))) fail('FORBIDDEN',403,'只能管理自己有权授予的权限');
}

async function issueInvitation(c:DB,adminId:string) {
  const invitation=token();
  const secret=new Secret({size:20});
  const {rows:[entry]}=await c.query(`UPDATE admins SET invite_hash=$2,invite_expires_at=now()+interval '24 hours',
    mfa_cipher=$3,access_revision=$4 WHERE id=$1 RETURNING invite_expires_at AS "expiresAt"`,
    [adminId,hash(invitation),encrypt(secret.base32,adminId),id()]);
  return {invitation,expiresAt:entry.expiresAt};
}

async function invited(c:DB,credential:string) {
  const {rows:[record]}=await c.query(`SELECT * FROM admins WHERE invite_hash=$1
    AND status='invited' AND invite_expires_at>now() FOR UPDATE`,[hash(credential)]);
  if (!record) fail('INVITATION_INVALID',400,'邀请码已失效，请联系管理员重新邀请');
  return record;
}

export function registerAdminAccounts({route,admin}:Guards) {
  route('GET','/admin/operators',async (req,reply)=>{
    reply.header('Cache-Control','private, no-store');
    await admin(req,'admins.manage');
    const {cursor,limit}=z.object({cursor:z.guid().optional(),limit:z.coerce.number().int().min(1).max(100).default(30)}).parse(req.query);
    const filter=adminSearch(req,['email'],{statusColumn:'status'});
    const clauses=filter.where?[filter.where]:[];
    const args=[...filter.args] as unknown[];
    if (cursor) clauses.push(`(created_at,id)<(SELECT created_at,id FROM admins WHERE id=$${args.push(cursor)})`);
    const {rows}=await pool.query(`SELECT ${fields} FROM admins ${clauses.length?'WHERE '+clauses.join(' AND '):''}
      ORDER BY created_at DESC,id DESC LIMIT $${args.push(limit+1)}`,args);
    return {items:rows.slice(0,limit),nextCursor:rows.length>limit?rows[limit-1].id:null};
  });
  route('POST','/admin/operators',async (req,reply)=>{
    reply.header('Cache-Control','private, no-store');
    const actor=await admin(req,'admins.manage',true);
    const b=z.object({email:z.string().trim().email().max(254).transform(v=>v.toLowerCase()),permissions:grants,reason}).strict().parse(req.body);
    return tx(async c=>{
      checkGrants(await editorGrants(c,actor.subject_id),b.permissions);
      const aid=id();
      const inserted=await c.query(`INSERT INTO admins(id,email,status,password_hash,mfa_cipher,permissions)
        VALUES($1,$2,'invited','','',$3) ON CONFLICT(email) DO NOTHING`,[aid,b.email,JSON.stringify(b.permissions)]);
      if (!inserted.rowCount) fail('ADMIN_EXISTS',409,'该管理员邮箱已存在，请在列表中管理');
      await audit(c,actor.subject_id,'admins.manage',aid,'admin-invite',b.permissions.join(', ')+' · '+b.reason);
      return issueInvitation(c,aid);
    });
  });
  route('POST','/admin/operators/:id',async (req,reply)=>{
    reply.header('Cache-Control','private, no-store');
    const actor=await admin(req,'admins.manage',true),aid=identifier.parse(req.params).id;
    if (aid===actor.subject_id) fail('ADMIN_SELF_EDIT',409,'请由其他有权限的管理员修改此账号');
    const base={expectedRevision:z.guid(),reason};
    const b=z.discriminatedUnion('action',[
      z.object({...base,action:z.literal('permissions'),permissions:grants}).strict(),
      z.object({...base,action:z.enum(['enable','disable','reinvite'])}).strict(),
    ]).parse(req.body);
    return tx(async c=>{
      const held=await editorGrants(c,actor.subject_id);
      const {rows:[account]}=await c.query('SELECT * FROM admins WHERE id=$1 FOR UPDATE',[aid]);
      if (!account) fail('ADMIN_NOT_FOUND',404,'找不到管理员');
      checkGrants(held,account.permissions);
      if (account.access_revision!==b.expectedRevision) fail('ADMIN_CHANGED',409,'账号已变更，请刷新后重试');
      if (b.action==='reinvite') {
        if (account.status!=='invited') fail('ADMIN_STATUS',409,'仅待激活账号可重新邀请');
        await audit(c,actor.subject_id,'admins.manage',aid,'admin-reinvite',b.reason);
        return issueInvitation(c,aid);
      }
      let newInvitation;
      if (b.action==='permissions') {
        checkGrants(held,b.permissions);
        await c.query('UPDATE admins SET permissions=$2,access_revision=$3 WHERE id=$1',[aid,JSON.stringify(b.permissions),id()]);
      } else {
        if (b.action==='enable' && account.status!=='disabled' || b.action==='disable' && account.status==='disabled')
          fail('ADMIN_STATUS',409,'当前状态不支持此操作');
        // An unactivated account must complete enrollment, even after being re-enabled.
        const status=b.action==='disable'?'disabled':account.password_hash?'active':'invited';
        await c.query('UPDATE admins SET status=$2,invite_hash=NULL,invite_expires_at=NULL,access_revision=$3 WHERE id=$1',[aid,status,id()]);
        if (status==='invited') newInvitation=await issueInvitation(c,aid);
      }
      await c.query("UPDATE sessions SET revoked_at=now() WHERE subject_type='admin' AND subject_id=$1 AND revoked_at IS NULL",[aid]);
      await c.query('UPDATE challenges SET used=true WHERE admin_id=$1 AND NOT used',[aid]);
      await audit(c,actor.subject_id,'admins.manage',aid,'admin-'+b.action,
        b.action==='permissions'?account.permissions.join(', ')+' → '+b.permissions.join(', ')+' · '+b.reason:b.reason);
      return {saved:true,...newInvitation};
    });
  });
  route('POST','/admin/auth/invitation',async (req,reply)=>{
    reply.header('Cache-Control','private, no-store');
    const b=invitation.strict().parse(req.body);
    return tx(async c=>{
      const a=await invited(c,b.invitation);
      const secret=decrypt(a.mfa_cipher,a.id);
      return {email:a.email,secret};
    });
  });
  route('POST','/admin/auth/invitation/activate',async (req,reply)=>{
    reply.header('Cache-Control','private, no-store');
    const b=invitation.extend({password:z.string().min(14).max(200),totp:z.string().regex(/^\d{6}$/)}).strict().parse(req.body);
    return tx(async c=>{
      const a=await invited(c,b.invitation);
      await verifyFactor(c,a,b);
      const codes=recoveryCodes();
      await c.query(`UPDATE admins SET status='active',password_hash=$2,recovery_hashes=$3,
        invite_hash=NULL,invite_expires_at=NULL,access_revision=$4 WHERE id=$1`,[a.id,await passwordHashAsync(b.password),JSON.stringify(recoveryHashes(codes)),id()]);
      await audit(c,a.id,'admins.manage',a.id,'admin-activate','管理员已绑定验证器');
      return {recoveryCodes:codes};
    });
  });
}
