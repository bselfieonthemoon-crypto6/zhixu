import {referenceOrigin,registerProviderReferences} from './provider-references.js';
import {imageTransport} from '@zhixu/providers-server';
import {readToolCover} from './tool-covers.js';
import {registerStyleReviews} from './style-reviews.js';
import {jobActions,requireJobFollowUp,retryWorkflowVersion,followUpPriceReason} from './job-actions.js';
import {issuePasswordReset,resetPhonePassword} from './phone-password-reset.js';
import {effectiveRules} from './effective-rules.js';
import {SmsCooldown,SmsDeliveryError} from './sms.js';
import {phoneNumber,registrationCode,phoneCodePurpose,issuePhoneCode,consumePhoneCodes,invalidPhoneCode} from './phone-registration.js';
import {directoryEntries,directoryEntry,publishedDirectory,readDirectory} from './tool-directory.js';
import {autoCanvasHint,generationQuantity,quotedImageCanvas} from '@zhixu/workflows-server';
import {readFile} from 'node:fs/promises';
import {BODY_SHAPE_PREVIEWS, STUDIO_TOOL_PAGES} from '@zhixu/contracts';
import {modelLibrary,readModelPortrait} from './model-library.js';
import {libraryPose,listLibraryPoses,poseImage,poseSummary} from '@zhixu/workflows-server';
import {resolutionMultiplier} from '@zhixu/contracts';
import {packageView,packageDraft,packagePriceChange,replacePackagePrice} from './package-pricing.js';
import {customerPriceRules,resolveToolPrice} from './tool-pricing.js';
import {registerTaskCenter} from './task-center.js';
import {registerCollectionRoutes} from './collections.js';
import {registerProductionDocuments} from './production-documents.js';
import {registerWorkspaceRoutes} from './workspace.js';
import {libraryPolicy,LIBRARY_POLICY_VERSION,registerGalleryRoutes,requireGallerySource} from './gallery.js';
import {installUploadCapacity} from './upload-capacity.js';
import {admitJob,capacitySnapshot,lockAdmission} from './queue-capacity.js';
import {recoverAsyncImages} from './async-images.js';
import {normalizeProviderBaseUrl,discoverProviderModels} from './provider-config.js';
import {providerHealthView,setChannelPaused} from './provider-health.js';
import {routing,lockRouting,saveRouting,registerProvider,archiveProvider,providerKind,supportsRole,routingSchema} from './provider-routing.js';
import {cancelElementsEnrichment,drop,transientUsage} from './jobs.js';
import {passwordOnlyTestAdmin,assertNoProductionTestAdmin} from './test-admin.js';
import {loginRetryAfter} from './auth-rate-limit.js';
import {acquireDownload} from './download-capacity.js';
import {verifyAdminChallenge} from './admin-challenge.js';
import {stopDisabledUserJobs} from './disable-user-jobs.js';
import {relayMemoryRequest,trustedRelay} from './memory-routing.js';
import {initialHoldDeadline,persistQueuedInput,queuedInputIds,queueDeadline,reserveQueueStorage} from './durable-queue.js';
import {startExecutor} from './executor.js';
import {ExecutionLimitsSchema,executionLimits,requirePlanCapacity} from './execution-settings.js';
import {adminSearch,adminUserSearch} from './admin-search.js';
import {rotationCredentials} from './security.js';
import {registerAccountMailRoutes} from './account-mail.js';
import {promotionSource} from './promotion-report.js';
import {registerAdminAccounts} from './admin-accounts.js';
import {registerSubaccountSettings} from './affiliate-subaccounts.js';
import {bindRegistrationAffiliate,registerAffiliateRoutes} from './affiliate-routes.js';
import {snapshotAffiliateOrder} from './affiliate-accounting.js';
import {createRegionMask,REGION_MASK_CAPABILITY} from '@zhixu/providers-server';
import {resolutionEligibility,refreshJobStatusLocked,terminalJobStates} from './worker-state.js';
import {executionSettingsWithUsage,reserveProviderProbe} from './budget.js';
import {RechargeSchema,rechargeView,currentRecharge,topupUnits} from './recharge.js';
import {inputPolicy} from './input-policy.js';
import {Factor,verifyFactor,reauthenticate,newEnrollment,confirmEnrollment,recoveryCodes,recoveryHashes} from './admin-mfa.js';
import {reserveRefund,processRefund} from './refunds.js';
import {recoverPayments,queryPayment} from './payments-recovery.js';
import {reviewEvidence,heldUnits,beginDelivery,finishDelivery,awaitDeliveryFinish,settleItem,DELIVERY_POLICY_VERSION} from './delivery.js';
import {isIP} from 'node:net';
import {getToolVisibility,requireVisibleTool,registerToolCatalog,catalogNames,orderedExecutionIds,publicToolPrices} from './tool-catalog.js';
import {registerSupportRoutes} from './support.js';
import {Transform} from 'node:stream';import {parseMerchantInput,saveMerchant,paymentChannels,createCheckout,fulfill,reconcilePayment} from './payments.js';import {operationRegistry} from '@zhixu/workflows-server';
import Fastify from 'fastify';import cookie from '@fastify/cookie';import cors from '@fastify/cors';import rateLimit from '@fastify/rate-limit';import {z} from 'zod';import {TOTP,Secret} from 'otpauth';import {pool,tx,migrate,assertSchemaReady} from '@zhixu/db';import {TaskSpecSchema,ApiError,TOOL_IDS} from '@zhixu/contracts';import {encrypt,decrypt,services,validateImage,isAsyncImageProvider,supportsQuotedSize,type ProviderConfig} from '@zhixu/providers-server';import {id,token,hash,passwordHashAsync,passwordVerifyAsync,fail,session,canonical,ledger,idem,audit,uploadGrant} from './security.js';import {policy,arena,put,putRecognition,MAX_RECOGNITION_CHARS,removeInput,removeOutput,jobView,jobViews,run,release,refreshStatus,sweep,validateAndPlan,abortExecution} from './jobs.js';
// Equalize password hashing work for missing and disabled accounts.
const DUMMY_PASSWORD_HASH='0c95143330a8e204f0e1888239ed6b42:87cdc5adc385324acabcb07e958608c37533a7333fc829d33721f9422921df67d1dccb572f70a0958adbaf8e646d280c69a993b5c8e81aedcb66dcb19ba141f0';
const list=(items:any[])=>({items,nextCursor:null});
async function paged(req:any,table:string,where:string,args:any[],map:(row:any)=>any,batchMap?:(rows:any[])=>Promise<any[]>){const q=z.object({cursor:z.guid().optional(),limit:z.coerce.number().int().min(1).max(100).default(50)}).parse(req.query??{});const values=[...args];let filter=where;if(q.cursor){values.push(q.cursor);filter+=(filter?' AND ':'')+`(created_at,id)<(SELECT created_at,id FROM ${table} WHERE id=$${values.length})`;}values.push(q.limit+1);const rows=(await pool.query(`SELECT * FROM ${table}${filter?' WHERE '+filter:''} ORDER BY created_at DESC,id DESC LIMIT $${values.length}`,values)).rows;const selected=rows.slice(0,q.limit);return {items:batchMap?await batchMap(selected):await Promise.all(selected.map(map)),nextCursor:rows.length>q.limit?selected.at(-1)?.id??null:null};}
const email=z.string().email().max(254).transform(x=>x.toLowerCase());const credentials=z.object({email,password:z.string().min(10).max(200),deviceLabel:z.string().max(100).optional(),name:z.string().max(100).optional()}).strict();const reason=z.object({reason:z.string().min(3).max(500)}).strict();const origins=(process.env.APP_ORIGINS??'http://localhost:4181,http://localhost:4182,http://127.0.0.1:4181,http://127.0.0.1:4182').split(',');const userView=(u:any)=>({id:u.id,userNumber:String(u.user_number),phone:u.phone??null,email:u.email,name:u.name,status:u.status,createdAt:u.created_at.toISOString(),emailVerified:!!u.email_verified_at});
const adminOrigins=(process.env.ADMIN_ORIGINS??'http://localhost:4182,http://127.0.0.1:4182').split(',');
function trustedProxies(){const values=(process.env.TRUST_PROXY_CIDRS??'').split(',').map(v=>v.trim()).filter(Boolean);for(const value of values){const [ip,prefix]=value.split('/'),version=isIP(ip),bits=prefix===undefined?(version===4?32:128):Number(prefix);if(!version||!Number.isInteger(bits)||bits<=0||bits>(version===4?32:128))throw new Error('Invalid explicit trusted proxy CIDR');}return values.length?values:false;}
export async function build({migrateSchema=true}:{migrateSchema?:boolean}={}){assertNoProductionTestAdmin();if(migrateSchema)await migrate();else await assertSchemaReady();const executor=process.env.ZHIXU_TEST_SCHEMA_READY==='1'?undefined:await startExecutor();const executionNode=executor?.node??id();let draining=false;const app=Fastify({logger:false,trustProxy:trustedProxies(),bodyLimit:12*1024*1024,requestTimeout:30000});installUploadCapacity(app);await app.register(cookie);await app.register(cors,{origin:origins,credentials:true,methods:['GET','HEAD','POST','PUT','PATCH','DELETE'],exposedHeaders:['X-Delivery-Nonce','X-Content-SHA256','Content-Length']});await app.register(rateLimit,{max:async(_req,key)=>key.startsWith('subject:')?600:300,timeWindow:'1 minute',keyGenerator:async(req)=>{const bearer=String(req.headers.authorization??'');const access=bearer.startsWith('Bearer ')?bearer.slice(7):(req.cookies as any)?.zhixu_admin;if(access){const s=(await pool.query("SELECT s.* FROM sessions s LEFT JOIN users u ON u.id=s.subject_id AND s.subject_type='user' LEFT JOIN admins a ON a.id=s.subject_id AND s.subject_type='admin' WHERE s.access_hash=$1 AND s.revoked_at IS NULL AND s.expires_at>now() AND (u.status='active' OR a.status='active')",[hash(access)])).rows[0];if(s){(req as any).authenticatedSession=s;return 'subject:'+s.subject_type+':'+s.subject_id;}}return 'anonymous:'+req.ip;}});const ipRequests=new Map<string,{start:number;count:number}>();app.addHook('preHandler',async(req)=>{if((req as any).authenticatedSession)return;const now=Date.now();let entry=ipRequests.get(req.ip);if(!entry||now-entry.start>=60000){entry={start:now,count:0};if(ipRequests.size>5000)for(const [key,value]of ipRequests)if(now-value.start>=60000)ipRequests.delete(key);ipRequests.set(req.ip,entry);}if(++entry.count>3000)fail('IP_RATE_LIMIT',429,'请求过于频繁，请稍后重试');});app.addHook('onRequest',async(req)=>{if(req.url.startsWith('/api/v1/admin')&&req.headers.origin&&!adminOrigins.includes(String(req.headers.origin)))fail('ADMIN_ORIGIN_FORBIDDEN',403);});app.addContentTypeParser(['image/png','image/jpeg','image/webp'],{parseAs:'buffer'},(_r,b,done)=>done(null,b));app.setErrorHandler((err:any,req,reply)=>{const status=err instanceof ApiError?err.status:err instanceof z.ZodError?400:err.statusCode??500;if(status>=500&&!['QUEUE_CAPACITY','UPLOAD_CAPACITY','MEMORY_CAPACITY','EXECUTOR_DRAINING','MEMORY_RELAY_BUSY'].includes(err.code))console.error(JSON.stringify({event:'api_error',requestId:req.id,route:req.routeOptions.url,method:req.method,code:/^[A-Z0-9_]{1,60}$/.test(String(err.code))?err.code:'INTERNAL_ERROR',name:err.name==='TypeError'?'TypeError':err.name==='ReferenceError'?'ReferenceError':'Error',location:String(err.stack??'').split('\n')[1]?.replace(/[^a-zA-Z0-9_./:@() -]/g,'').slice(0,220)}));const smsRetry=err instanceof SmsCooldown||err instanceof SmsDeliveryError;if(smsRetry)reply.header('Retry-After',String(err.retryAfterSeconds));if(['QUEUE_CAPACITY','MEMORY_CAPACITY'].includes(err.code))reply.header('Retry-After','5');reply.status(status).send({error:{code:err instanceof ApiError?err.code:status===400?'INVALID_REQUEST':'SERVICE_ERROR',message:err instanceof ApiError?err.message:status===400?'请求参数无效':'服务暂时不可用',requestId:req.id,retryable:status>=500,...(smsRetry?{retryAfterSeconds:err.retryAfterSeconds}:{})}});});
app.addHook('onRequest',async(req,reply)=>{if(draining&&(req.method==='PUT'&&/^\/api\/v1\/jobs\/[^/]+\/inputs\//.test(req.url)||req.method==='POST'&&/^\/api\/v1\/jobs(?:\?|$|\/[^/]+\/start(?:\?|$))/.test(req.url))){reply.header('Retry-After','2');fail('EXECUTOR_DRAINING',503,'服务正在切换，请稍后继续提交；已有结果仍可保存');}});
app.addHook('preValidation',async(req)=>{const params=req.params as any;if(params)for(const key of ['jobId','itemId'])if(params[key]!==undefined){if(typeof params[key]!=='string'||!/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(params[key]))fail('INVALID_REQUEST',400,'任务或图片编号无效');params[key]=params[key].toLowerCase();}});
app.addHook('preParsing',async(req,reply,payload)=>{if(!req.url.startsWith('/api/v1/payments/'))return payload;const chunks:Buffer[]=[];let size=0;const capture=new Transform({transform(chunk,encoding,cb){size+=chunk.length;if(size>65536){cb(new Error('PAYMENT_BODY_LIMIT'));return;}chunks.push(Buffer.from(chunk));cb(null,chunk);},flush(cb){(req as any).paymentRaw=Buffer.concat(chunks).toString();cb();}});return payload.pipe(capture);});app.addContentTypeParser('application/x-www-form-urlencoded',{parseAs:'string'},(_req,body,done)=>done(null,Object.fromEntries(new URLSearchParams(String(body)))));
const route=(method:any,path:string,handler:any)=>app.route({method,url:'/api/v1'+path,...((path==='/auth/login'||path==='/auth/register'||path==='/auth/phone-code'||path==='/me/change-phone'||path==='/me/bind-phone'||path.startsWith('/auth/password-reset/')||path.startsWith('/auth/email-verification/')||path.startsWith('/admin/auth/')&&method==='POST')?{config:{rateLimit:{max:20,timeWindow:'1 minute',groupId:'authentication',keyGenerator:(req:any)=>'authentication:'+req.ip}}}:{}),handler});
async function user(req:any){if(req.authenticatedSession?.subject_type==='user')return req.authenticatedSession;const auth=String(req.headers.authorization??'');const s=(await pool.query("SELECT s.* FROM sessions s JOIN users u ON u.id=s.subject_id WHERE access_hash=$1 AND subject_type='user' AND revoked_at IS NULL AND expires_at>now() AND u.status='active'",[hash(auth.startsWith('Bearer ')?auth.slice(7):'')])).rows[0];if(!s)fail('UNAUTHORIZED',401,'请登录');return s;}
async function admin(req:any,permission?:string,recent=false){const s=(await pool.query("SELECT s.*,a.email,a.permissions FROM sessions s JOIN admins a ON a.id=s.subject_id WHERE access_hash=$1 AND subject_type='admin' AND revoked_at IS NULL AND expires_at>now() AND a.status='active'",[hash(req.cookies.zhixu_admin??'')])).rows[0];if(!s)fail('ADMIN_UNAUTHORIZED',401,'请登录管理后台');if(process.env.NODE_ENV==='production'&&!s.mfa_at)fail('MFA_REQUIRED',403,'请重新登录并完成身份验证');let adminOrigin=String(req.headers.origin??'');if(!adminOrigin&&req.headers.referer){try{adminOrigin=new URL(req.headers.referer).origin;}catch{}}if(!adminOrigins.includes(adminOrigin))fail('ADMIN_ORIGIN_FORBIDDEN',403);if(permission&&!s.permissions.includes(permission))fail('FORBIDDEN',403);if(req.method!=='GET'){if(!adminOrigins.includes(String(req.headers.origin))||hash(String(req.headers['x-csrf-token']??''))!==s.csrf_hash)fail('CSRF',403);}if(recent&&!passwordOnlyTestAdmin(s.subject_id)&&Date.now()-new Date(s.mfa_at).getTime()>600000)fail('MFA_REQUIRED',403,'请重新登录以确认身份');return s;}
async function guardLogin(role:'user'|'admin',identifier:string,req:any,reply:any){const wait=await loginRetryAfter(role,identifier,req.ip);if(wait){reply.header('Retry-After',String(wait));fail('AUTH_RATE_LIMIT',429,'尝试次数过多，请稍后再试');}}
function browserCookie(reply:any,r:string){reply.setCookie('zhixu_refresh',r,{httpOnly:true,secure:process.env.NODE_ENV==='production',sameSite:'strict',path:'/api/v1/auth',maxAge:2592000});}
await registerAccountMailRoutes({route,user,admin,userView});
registerAffiliateRoutes({route,user,admin});
registerSubaccountSettings({route,admin});
registerAdminAccounts({route,admin});
registerSupportRoutes({route,user,admin});
route('PATCH','/me',async(req:any)=>{const s=await user(req),b=z.object({name:z.string().trim().min(1).max(100)}).strict().parse(req.body);return userView((await pool.query('UPDATE users SET name=$2 WHERE id=$1 RETURNING *',[s.subject_id,b.name])).rows[0]);});
route('POST','/auth/phone-code',async(req:any)=>{
 const {phone,purpose}=z.object({phone:phoneNumber,purpose:z.union([phoneCodePurpose,z.literal('reset')])}).strict().parse(req.body);
 if(purpose==='reset')return issuePasswordReset(phone,req.ip);
 if(purpose==='register')return issuePhoneCode(phone,purpose,'',req.ip);
 const session=await user(req);
 const {rows:[account]}=await pool.query('SELECT phone FROM users WHERE id=$1',[session.subject_id]);
 if(purpose==='bind'&&account.phone)fail('PHONE_ALREADY_BOUND',409,'此账号已绑定手机号');
 if(purpose==='old'&&account.phone!==phone)fail('PHONE_CHANGED',409,'当前手机号已变更，请刷新个人设置');
 if(purpose==='new'&&(!account.phone||account.phone===phone))fail('PHONE_INVALID',400,'请填写与原号码不同的新手机号');
 return issuePhoneCode(phone,purpose,session.subject_id,req.ip);
});
const bindPhoneBody = z.object({phone:phoneNumber,code:registrationCode,currentPassword:z.string().min(1).max(200)}).strict();
async function bindPhone(b:z.infer<typeof bindPhoneBody>, userId:string,oldCode?:string) {
 try {
  const updated=await tx(async c=>{
   const {rows:[u]}=await c.query("SELECT id,phone,password_hash FROM users WHERE status='active' AND id=$1 FOR UPDATE",[userId]);
   if(!u || !await passwordVerifyAsync(b.currentPassword,u.password_hash))fail('PASSWORD_INVALID',403,'当前密码无效');
   if(oldCode!==undefined){
    if(!u.phone||u.phone===b.phone)fail('PHONE_INVALID',400,'请填写与原号码不同的新手机号');
    if(!await consumePhoneCodes(c,u.id,[{phone:u.phone,purpose:'old',code:oldCode},{phone:b.phone,purpose:'new',code:b.code}])) return null;
   } else {
    if(u.phone)fail('PHONE_ALREADY_BOUND',409,'此账号已绑定手机号');
    if(!await consumePhoneCodes(c,u.id,[{phone:b.phone,purpose:'bind',code:b.code}])) return null;
   }
   await c.query('DELETE FROM phone_password_resets WHERE user_id=$1',[u.id]);
   return userView((await c.query('UPDATE users SET phone=$2 WHERE id=$1 RETURNING *',[u.id,b.phone])).rows[0]);
  });
  return updated ?? invalidPhoneCode();
 } catch(error:any) {
  if(error?.code==='23505'&&error.constraint==='users_phone_key')fail('PHONE_ALREADY_REGISTERED',409,'手机号已注册');
  throw error;
 }
}
route('POST','/me/bind-phone',async(req:any)=>{
 const s=await user(req);
 return bindPhone(bindPhoneBody.parse(req.body),s.subject_id);
});
route('POST','/me/change-phone',async(req:any)=>{
 const s=await user(req),b=bindPhoneBody.extend({oldCode:registrationCode}).parse(req.body);
 return bindPhone(b,s.subject_id,b.oldCode);
});
route('POST','/auth/password-reset/phone',async(req:any)=>{
 const b=z.object({phone:phoneNumber,code:registrationCode,newPassword:z.string().min(10).max(200)}).strict().parse(req.body);
 return resetPhonePassword(b.phone,b.code,b.newPassword);
});
route('POST','/auth/change-password',async(req:any)=>{const s=await user(req),b=z.object({currentPassword:z.string().max(200),newPassword:z.string().min(10).max(200)}).strict().parse(req.body);await tx(async c=>{const u=(await c.query('SELECT * FROM users WHERE id=$1 FOR UPDATE',[s.subject_id])).rows[0];if(!await passwordVerifyAsync(b.currentPassword,u.password_hash))fail('PASSWORD_INVALID',403,'当前密码无效');await c.query('UPDATE users SET password_hash=$2 WHERE id=$1',[u.id,await passwordHashAsync(b.newPassword)]);await c.query("UPDATE sessions SET revoked_at=now() WHERE subject_type='user' AND subject_id=$1 AND id<>$2 AND revoked_at IS NULL",[u.id,s.id]);});return {changed:true};});
route('GET','/auth/sessions',async(req:any)=>{
 const s=await user(req);
 const {limit,cursor}=z.object({
   limit:z.coerce.number().int().min(1).max(100).default(100),
   cursor:z.guid().optional()
 }).parse(req.query);
 const result=await pool.query(`SELECT id,created_at,refresh_expires_at,device_label FROM sessions
   WHERE subject_id=$1 AND subject_type='user' AND revoked_at IS NULL AND refresh_expires_at>now()
     AND ($2::uuid IS NULL OR (created_at,id)<(SELECT created_at,id FROM sessions WHERE subject_id=$1 AND subject_type='user' AND id=$2))
   ORDER BY created_at DESC,id DESC LIMIT $3`,[s.subject_id,cursor??null,limit+1]);
 const items=result.rows.slice(0,limit).map(r=>({id:r.id,createdAt:r.created_at.toISOString(),expiresAt:r.refresh_expires_at.toISOString(),current:r.id===s.id,deviceLabel:r.device_label||'已登录设备'}));
 return {items,nextCursor:result.rows.length>limit?items.at(-1)!.id:null};
});
route('DELETE','/auth/sessions/:id',async(req:any,reply:any)=>{const s=await user(req);await tx(async c=>{await c.query('SELECT id FROM users WHERE id=$1 FOR UPDATE',[s.subject_id]);const found=(await c.query("SELECT family_id FROM sessions WHERE id=$1 AND subject_id=$2 AND subject_type='user'",[req.params.id,s.subject_id])).rows[0];if(!found)fail('NOT_FOUND',404);await c.query('UPDATE sessions SET revoked_at=now() WHERE family_id=$1',[found.family_id]);});reply.code(204);});
route('POST','/admin/users/:id/status',async(req:any)=>{const a=await admin(req,'users.sessions.revoke',true),b=z.object({status:z.enum(['active','disabled']),reason:z.string().min(3).max(500)}).strict().parse(req.body);await tx(async c=>{const changed=await c.query('UPDATE users SET status=$2 WHERE id=$1 RETURNING id',[req.params.id,b.status]);if(!changed.rowCount)fail('NOT_FOUND',404);if(b.status==='disabled'){await c.query("UPDATE sessions SET revoked_at=now() WHERE subject_type='user' AND subject_id=$1",[req.params.id]);await stopDisabledUserJobs(c,req.params.id);}await audit(c,a.subject_id,'users.sessions.revoke',req.params.id,'status-'+b.status,b.reason);});return {updated:true};});
route('GET','/health',async()=>({status:'ok'}));
const phoneLogin=z.object({phone:phoneNumber,password:z.string().min(10).max(200),deviceLabel:z.string().max(100).optional()}).strict();
const registration=phoneLogin.extend({code:registrationCode,name:z.string().trim().max(100).optional(),agentId:z.string().trim().max(64).optional(),promotionSource:promotionSource.optional()});
route('POST','/auth/register',async(req:any,reply:any)=>{
 const b=registration.parse(req.body),uid=id();
 try {
  const account=await tx(async c=>{
   if(!await consumePhoneCodes(c,'',[{phone:b.phone,purpose:'register',code:b.code}])) return null;
   const passwordHash=await passwordHashAsync(b.password);
   const {rows:[u]}=await c.query('INSERT INTO users(id,phone,password_hash,name,promotion_source) VALUES($1,$2,$3,$4,$5) RETURNING *',[uid,b.phone,passwordHash,b.name??'',b.promotionSource??null]);
   if (b.agentId) await bindRegistrationAffiliate(c,uid,b.agentId);
   await c.query('INSERT INTO wallets(user_id) VALUES($1)',[uid]);
   return userView(u);
  });
  if(!account)invalidPhoneCode();
  reply.code(201);
  return account;
 } catch (error:any) {
  if (error?.code==='23505' && error.constraint==='users_phone_key') fail('PHONE_ALREADY_REGISTERED',409,'手机号已注册');
  throw error;
 }
});
// Email-only accounts created before phone registration can sign in to bind their first phone.
const userLogin=z.union([phoneLogin,phoneLogin.omit({phone:true}).extend({email})]);
route('POST','/auth/login',async(req:any,reply:any)=>{
 const b=userLogin.parse(req.body);
 const identifier='phone' in b?b.phone:b.email;
 await guardLogin('user',identifier,req,reply);
 const result=await tx(async c=>{
 const predicate='phone' in b?'phone=$1':'email=$1 AND phone IS NULL';
 const u=(await c.query(`SELECT * FROM users WHERE ${predicate} AND status='active' FOR UPDATE`,[identifier])).rows[0];const passwordValid=await passwordVerifyAsync(b.password,u?.password_hash??DUMMY_PASSWORD_HASH);if(!u||!passwordValid)fail('LOGIN_FAILED',401,'账号或密码错误');const s=await session('user',u.id,c as any,id(),false,b.deviceLabel??'网页客户端');return {...s,user:userView(u)};});browserCookie(reply,result.refreshToken);return result;});
route('POST','/auth/refresh',async(req:any,reply:any)=>{const b=z.object({refreshToken:z.string().optional()}).strict().parse(req.body??{});if(!b.refreshToken&&!origins.includes(String(req.headers.origin)))fail('CSRF',403);const refresh=b.refreshToken??req.cookies.zhixu_refresh??'';const result=await tx(async c=>{const candidate=(await c.query("SELECT subject_id FROM sessions WHERE refresh_hash=$1 AND subject_type='user'",[hash(refresh)])).rows[0];if(!candidate)return null;const u=(await c.query("SELECT * FROM users WHERE id=$1 AND status='active' FOR UPDATE",[candidate.subject_id])).rows[0];if(!u)return null;const s=(await c.query("SELECT * FROM sessions WHERE refresh_hash=$1 AND subject_type='user' FOR UPDATE",[hash(refresh)])).rows[0];if(!s)return null;const issued=rotationCredentials(refresh,s.id);if(s.revoked_at){
  // Duplicate requests within the grace window receive the same child credentials.
  const elapsed=Date.now()-new Date(s.revoked_at).getTime();
  if(elapsed>=0&&elapsed<=5000&&s.refresh_expires_at>new Date()){
   const child=(await c.query("SELECT * FROM sessions WHERE refresh_hash=$1 AND subject_type='user' AND subject_id=$2 AND family_id=$3",[hash(issued.refreshToken),s.subject_id,s.family_id])).rows[0];
   if(child&&child.access_hash===hash(issued.accessToken))return child.revoked_at||child.refresh_expires_at<=new Date()?null:{...issued,expiresAt:child.expires_at.toISOString(),user:userView(u)};
  }
  await c.query('UPDATE sessions SET revoked_at=now() WHERE family_id=$1',[s.family_id]);return null;
 }if(s.refresh_expires_at<new Date())return null;await c.query('UPDATE sessions SET revoked_at=now() WHERE id=$1',[s.id]);const next=await session('user',s.subject_id,c,s.family_id,false,s.device_label,issued);return {...next,user:userView(u)};});if(!result)fail('REFRESH_REVOKED',401,'请重新登录');browserCookie(reply,result.refreshToken);return result;});
route('POST','/auth/logout',async(req:any,reply:any)=>{const s=await user(req);await tx(async c=>{await c.query('SELECT id FROM users WHERE id=$1 FOR UPDATE',[s.subject_id]);await c.query('UPDATE sessions SET revoked_at=now() WHERE family_id=$1',[s.family_id]);});reply.clearCookie('zhixu_refresh',{path:'/api/v1/auth'}).code(204);});route('GET','/me',async(req:any)=>{const s=await user(req);return userView((await pool.query('SELECT * FROM users WHERE id=$1',[s.subject_id])).rows[0]);});
const priceView=(p:any)=>({id:p.id,status:p.status,rules:p.rules,createdAt:p.created_at.toISOString(),publishedAt:p.published_at?.toISOString()});const providerView=(p:any)=>({id:p.id,providerId:p.provider_id,version:p.version,...p.config,kind:providerKind(p.config),model:providerKind(p.config)==='combined'?'':p.config[providerKind(p.config)==='vision'?'visionModel':'imageModel'],protocol:'openai-compatible',secretStatus:'configured',keyMask:p.key_mask,status:p.status,createdAt:p.created_at.toISOString()});
registerToolCatalog({route,admin,priceView});
route('GET','/admin/effective-rules',async(req:any,reply:any)=>{
 const actor=await admin(req);
 const {q}=z.object({q:z.string().max(160).default('')}).parse(req.query);
 reply.header('Cache-Control','private, no-store');
 return effectiveRules(actor.permissions,q);
});
route('GET','/catalog/body-shapes/:id/image',async(req:any,reply:any)=>{
 const id = req.params.id;
 if (!Object.values(BODY_SHAPE_PREVIEWS).includes(id)) throw new ApiError('BODY_SHAPE_NOT_FOUND','找不到该体型示意图',404);
 const bytes = await readFile(new URL('../assets/body-shapes/'+id+'.webp',import.meta.url));
 return reply.header('Cache-Control','public, max-age=3600').type('image/webp').send(bytes);
});
route('GET','/catalog/tool-covers/:hash',async(req:any,reply:any)=>{const bytes=await readToolCover(req.params.hash);return reply.header('Cache-Control','public, max-age=31536000, immutable').type('image/webp').send(bytes);});
route('GET','/catalog/models',async()=>({items:modelLibrary}));
route('GET','/catalog/models/:id/image',async(req:any,reply:any)=>{
 const bytes=await readModelPortrait(req.params.id);
 return reply.header('Cache-Control','public, max-age=3600').type('image/webp').send(bytes);
});
route('GET','/catalog/poses',async(req:any)=>{
 const query=z.object({q:z.string().max(120).default(''),category:z.string().max(120).default(''),angle:z.string().max(120).default(''),series:z.string().max(120).default(''),page:z.coerce.number().int().min(1).max(100000).default(1)}).parse(req.query);
 return listLibraryPoses(query.q,query.category,query.angle,query.series,query.page);
});
route('GET','/catalog/poses/:id',async(req:any)=>poseSummary(libraryPose(req.params.id)));
route('GET','/catalog/poses/:id/:size',async(req:any,reply:any)=>{
 const size=z.enum(['preview','original']).parse(req.params.size);
 const image=await poseImage(libraryPose(req.params.id),size==='preview');
 return reply.header('Cache-Control','public, max-age=86400').type(image.mime).send(image.bytes);
});
route('GET','/catalog',async(_req:any,reply:any)=>{reply.header('Cache-Control','no-store');const [directory,published,routes,visibility,briefs]=await Promise.all([readDirectory(),pool.query("SELECT * FROM prices WHERE status='published' ORDER BY published_at DESC LIMIT 1"),routing(),getToolVisibility(),pool.query('SELECT name,fields FROM design_brief_presets ORDER BY display_order,id')]);const p=published.rows[0];
 const entries=directoryEntries(directory.categories);
 const names=catalogNames(directory);
 return {directory:publishedDirectory(directory,visibility),
 studioTools:STUDIO_TOOL_PAGES.map(({instruction,...page})=>{
  const entry=directoryEntry(entries,page.id);
  const presentation=entry?{...page,name:entry.name,summary:entry.summary,description:entry.description,category:entry.category}:page;
  return page.id==='series-design'?{...presentation,briefPresets:Object.fromEntries(briefs.rows.map(r=>[r.name,r.fields]))}:presentation;
 }),hiddenToolIds:TOOL_IDS.filter(x=>!visibility.has(x)),tools:orderedExecutionIds(directory).filter(x=>visibility.has(x)).map(x=>({id:x,name:names[x],operations:operationRegistry[x],available:['color-adjust','palette-extract'].includes(x)||!!(x==='reverse-prompt'?routes.vision.length:routes.image.length||routes.vision.length&&['revision','knit','swatch','sketch','elements','production'].includes(x))})),prices:p?{
  ...priceView(p),rules:customerPriceRules(p.rules),
  tools:publicToolPrices(p.rules,visibility,names),
 }:null,packages:(await pool.query("SELECT * FROM packages WHERE status='published' ORDER BY amount_fen,id")).rows.map(packageView),paymentChannels:await paymentChannels(),rechargePolicy:await currentRecharge().then(r=>r?rechargeView(r):null),deliveryPolicy:policy};});
route('GET','/wallet',async(req:any)=>{const s=await user(req);const w=(await pool.query('SELECT * FROM wallets WHERE user_id=$1',[s.subject_id])).rows[0];return {availableUnits:w.available_units,reservedUnits:w.reserved_units,revision:w.revision};});const ledgerView=(r:any)=>({id:r.id,deltaAvailable:r.delta_available,deltaReserved:r.delta_reserved,kind:r.kind,reason:r.reason,createdAt:r.created_at.toISOString(),jobId:r.job_id??undefined,orderId:r.order_id??undefined});route('GET','/wallet/ledger',async(req:any)=>{const s=await user(req);return paged(req,'ledger','user_id=$1',[s.subject_id],ledgerView);});
registerGalleryRoutes(route,user);registerTaskCenter(route,user);
registerWorkspaceRoutes(route,user);
registerProductionDocuments(route,user);registerProviderReferences(route);
registerCollectionRoutes(route,user);registerStyleReviews(route,user);
const createQuote=(cloud:boolean)=>async(req:any)=>{const s=await user(req);const spec=TaskSpecSchema.parse(req.body);await requireGallerySource(s.subject_id,spec);await requireVisibleTool(spec);inputPolicy(spec);const plan=validateAndPlan(spec,await retryWorkflowVersion(s.subject_id,spec));
 if(spec.operation==='generate'&&['series-design','detail-page','batch-tryon'].includes(spec.toolId)&&plan.items.length!==plan.maxOutputCount){
  const message=spec.toolId==='series-design'?'报价须包含全部已选系列单品':spec.toolId==='batch-tryon'?'报价须包含所有已勾选的试穿配对':'报价须包含工具页所设的全部详情页分屏';
  fail('INVALID_WORKFLOW',400,message);
 }
 const followUp=await requireJobFollowUp(s.subject_id,plan.spec);requirePlanCapacity(plan,await executionLimits());const price=(await pool.query("SELECT * FROM prices WHERE status='published' ORDER BY published_at DESC LIMIT 1")).rows[0];const snapshot=await tx(async c=>{await lockRouting(c);const routes=await routing(c);if(!plan.capabilities.length)return {...routes,vision:[],image:[]};const ids=[...new Set([...routes.vision,...routes.image])];const rows=ids.length?(await c.query('SELECT * FROM providers WHERE id=ANY($1::uuid[])',[ids])).rows:[];const health=await providerHealthView(ids,c);
 for(const cap of plan.capabilities){
  const role=cap==='vision'?'vision':'image';
  let capable=routes[role].filter(pid=>supportsRole(rows.find((p:any)=>p.id===pid),role));
  if(role==='image'&&routes.asyncImageOnly&&plan.spec.inputs.length&&!referenceOrigin())
   capable=capable.filter(pid=>imageTransport(rows.find((p:any)=>p.id===pid).config)!=='br-async');
  if(role==='image')routes.image=capable;
  if(!capable.length)fail('CAPABILITY_UNAVAILABLE',409,'服务商不支持所需功能');
  const settings=role==='image'?quotedImageCanvas(plan.spec):undefined;
  if(settings){
   capable=capable.filter(pid=>supportsQuotedSize(rows.find((p:any)=>p.id===pid).config,settings));
   if(!capable.length)fail('IMAGE_MODEL_SETTING_UNSUPPORTED',409,'当前生图渠道不支持所选清晰度或画幅，请调整出图设置后重新报价');
   routes.image=capable;
  }
  if(capable.every(pid=>health.some(h=>h.id===pid&&h.role===role&&h.status!=='ready_to_probe')))
   fail('PROVIDER_CHANNEL_UNAVAILABLE',503,role==='image'?'生图渠道暂时无法接单，请稍后再试。':'识别渠道暂时无法接单，请稍后再试。');
 }
 return {...routes,imageTransports:Object.fromEntries(routes.image.map(pid=>[pid,imageTransport(rows.find((p:any)=>p.id===pid).config)]))};});const providerId=plan.capabilities.includes('image-edit')?snapshot.image[0]:snapshot.vision[0];if(!price||plan.capabilities.length&&!providerId)fail('CONFIGURATION_REQUIRED',503,'服务尚未配置');if(followUp){const reason=followUpPriceReason(spec.toolId,spec.mode,followUp.link.action,price.rules);if(reason)fail('PRICE_UNAVAILABLE',409,reason);}plan.providerRouting=snapshot;const items=plan.items.map((item:any)=>{const {rule}=resolveToolPrice(spec.toolId,item.operation,price.rules);if(!rule||!rule.enabled)fail('PRICE_UNAVAILABLE',409,'此功能暂未定价');return {...item,itemId:id(),units:item.kind==='image'?(BigInt(rule.unitPrice)*BigInt(resolutionMultiplier[plan.spec.outputSettings?.resolution??'1K'])).toString():'0'};});const maximum=items.reduce((n:bigint,i:any)=>n+BigInt(i.units),0n),qid=id(),expiresAt=new Date(Date.now()+300000),digest=hash(canonical(plan.spec));await pool.query('INSERT INTO quotes(id,user_id,spec_digest,price_id,provider_id,plan,items,maximum_units,expires_at,consumed_job_id,delivery_policy_version) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,NULL,$10)',[qid,s.subject_id,digest,price.id,providerId,{...plan,...(followUp&&!spec.followUp?{inferredFollowUp:followUp.link}:{}),...(followUp?.lookbookMaster?{lookbookMaster:followUp.lookbookMaster}:{})},JSON.stringify(items),maximum.toString(),expiresAt,cloud?LIBRARY_POLICY_VERSION:DELIVERY_POLICY_VERSION]);return {id:qid,outputQuantity:generationQuantity(plan),autoCanvas:autoCanvasHint(plan.spec),...(plan.maxOutputCount?{maxOutputCount:plan.maxOutputCount}:{}),expiresAt:expiresAt.toISOString(),specDigest:digest,priceVersionId:price.id,workflowVersion:plan.version,items,maximumUnits:maximum.toString(),deliveryPolicy:cloud?libraryPolicy:policy};};
route('POST','/quotes',createQuote(false));
route('POST','/gallery/quotes',createQuote(true));
route('GET','/execution/capacity',async(req:any,reply:any)=>{const s=await user(req);reply.header('Cache-Control','no-store');return capacitySnapshot(executionNode,pool,undefined,s.subject_id);});
route('POST','/jobs',async(req:any)=>{const s=await user(req),b=z.object({quoteId:z.guid(),spec:TaskSpecSchema}).strict().parse(req.body),jid=id(),grant=uploadGrant(jid,s.subject_id);inputPolicy(b.spec);const result=await tx(async c=>{
 const quoted=(await c.query('SELECT delivery_policy_version FROM quotes WHERE id=$1 AND user_id=$2',[b.quoteId,s.subject_id])).rows[0];
 const durable=quoted?.delivery_policy_version===LIBRARY_POLICY_VERSION;
 if(!durable)await lockAdmission(c);
 const activeUser=(await c.query('SELECT status FROM users WHERE id=$1 FOR UPDATE',[s.subject_id])).rows[0];if(activeUser?.status!=='active')fail('UNAUTHORIZED',401,'账号已停用');const prior=await idem(c,s.subject_id,'job',req.headers['idempotency-key'],b,jid);if(prior)return prior;await requireGallerySource(s.subject_id,b.spec,c);await requireVisibleTool(b.spec,c);const q=(await c.query('SELECT * FROM quotes WHERE id=$1 AND user_id=$2 FOR UPDATE',[b.quoteId,s.subject_id])).rows[0];if(!q||q.expires_at<new Date()||q.consumed_job_id)fail('QUOTE_INVALID',409);if(![DELIVERY_POLICY_VERSION,LIBRARY_POLICY_VERSION].includes(q.delivery_policy_version))fail('QUOTE_POLICY_CHANGED',409,'计费政策已更新，请重新获取报价');if(typeof q.plan?.version!=='string'||!q.plan.version)fail('QUOTE_INVALID',409,'工作流报价版本缺失，请重新获取报价');const plan=validateAndPlan(b.spec,q.plan.version);if(q.plan.providerRouting)plan.providerRouting=q.plan.providerRouting;const {inferredFollowUp,lookbookMaster,...quotedPlan}=q.plan;if(hash(canonical(plan.spec))!==q.spec_digest||hash(canonical(plan))!==hash(canonical(quotedPlan)))fail('QUOTE_MISMATCH',409);
 const followUp=await requireJobFollowUp(s.subject_id,plan.spec,c,inferredFollowUp);
 if(lookbookMaster&&canonical(lookbookMaster)!==canonical(followUp?.lookbookMaster))fail('LOOKBOOK_MASTER_UNAVAILABLE',409,'套图母图已变化，请重新核对报价');
 const sourceBindings={...(followUp&&!plan.spec.followUp&&!inferredFollowUp?{inferredFollowUp:followUp.link}:{}),...(!lookbookMaster&&followUp?.lookbookMaster?{lookbookMaster:followUp.lookbookMaster}:{})};
 if(Object.keys(sourceBindings).length)await c.query('UPDATE quotes SET plan=plan||$2::jsonb WHERE id=$1',[q.id,JSON.stringify(sourceBindings)]);
 await c.query('SELECT user_id FROM wallets WHERE user_id=$1 FOR UPDATE',[s.subject_id]);const unresolved=(await c.query("SELECT count(*) FROM jobs WHERE user_id=$1 AND status IN ('awaiting_upload','ready','queued','running','delivering','reconciliation_required')",[s.subject_id])).rows[0];const limits=await executionLimits(c);requirePlanCapacity(plan,limits);if(Number(unresolved.count)>=limits.perUserQueued+limits.perUserConcurrency)fail('UNRESOLVED_JOB_LIMIT',409,'当前未完成任务已达上限，请先完成或取消已有任务');const needsInputs=plan.spec.inputs.length>0;
 let storedBytes=0;
 if(durable)storedBytes=await reserveQueueStorage(c,plan.spec.inputs,Math.floor(transientUsage().jobLimit/2));
 else await admitJob(c,executionNode,plan.spec.inputs,undefined,s.subject_id);
 if(BigInt(q.maximum_units)>0n)await ledger(c,s.subject_id,-BigInt(q.maximum_units),BigInt(q.maximum_units),'reserve','reserve:'+jid,'任务预留',undefined,jid);
 const deadline=durable?queueDeadline(!needsInputs):null;
 const status=needsInputs?'awaiting_upload':durable?'queued':'ready';
 await c.query("INSERT INTO jobs(id,user_id,work_instance_id,tool_id,operation,quote_id,status,upload_hash,execution_node,durable_queue,queue_input_bytes,queue_expires_at,queued_at) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,CASE WHEN $7='queued' THEN now() END)",
  [jid,s.subject_id,b.spec.workInstanceId,b.spec.toolId,b.spec.operation,q.id,status,hash(grant),durable?null:executionNode,durable,storedBytes,deadline]);
 for(const item of q.items)await c.query("INSERT INTO job_items(id,job_id,item_key,label,kind,quoted_units,hold_deadline) VALUES($1,$2,$3,$4,$5,$6,coalesce($7,now()+interval '24 hours'))",
  [item.itemId,jid,item.key,item.label,item.kind,item.units,deadline&&initialHoldDeadline(deadline)]);
 await c.query('UPDATE quotes SET consumed_job_id=$2 WHERE id=$1',[q.id,jid]);return jid;
 });
 const job=await jobView(result,s.subject_id);if(job.status==='queued')executor?.wake();
 return {...job,uploadGrant:uploadGrant(result,s.subject_id)};
});
route('GET','/jobs',async(req:any)=>{const s=await user(req);return paged(req,'jobs','user_id=$1',[s.subject_id],r=>r,rows=>jobViews(rows,s.subject_id));});route('GET','/jobs/:jobId',async(req:any)=>{const s=await user(req);return jobView(req.params.jobId,s.subject_id);});
route('GET','/jobs/:jobId/submission',async(req:any,reply:any)=>{const s=await user(req);const j=(await pool.query('SELECT j.status,j.durable_queue,q.plan FROM jobs j JOIN quotes q ON q.id=j.quote_id WHERE j.id=$1 AND j.user_id=$2',[req.params.jobId,s.subject_id])).rows[0];if(!j)fail('NOT_FOUND',404);if(!['awaiting_upload','ready'].includes(j.status))fail('JOB_STATE',409,'任务已开始或结束，请刷新状态');reply.header('Cache-Control','no-store');return {spec:j.plan.spec,uploadGrant:uploadGrant(req.params.jobId,s.subject_id),...(j.durable_queue?{uploadedInputIds:[...await queuedInputIds(pool,req.params.jobId)]}:{})};});
route('PUT','/jobs/:jobId/inputs/:inputId',async(req:any,reply:any)=>{
 const s=await user(req);if(await relayMemoryRequest(req,reply,req.params.jobId,s.subject_id,executionNode))return reply;
 const pre=(await pool.query('SELECT j.upload_hash,j.durable_queue,q.plan FROM jobs j JOIN quotes q ON q.id=j.quote_id WHERE j.id=$1 AND j.user_id=$2',[req.params.jobId,s.subject_id])).rows[0];if(!pre)fail('NOT_FOUND',404);
 if(hash(String(req.headers['x-upload-grant']??''))!==pre.upload_hash)fail('UPLOAD_GRANT',403);
 const descriptor=pre.plan.spec.inputs.find((i:any)=>i.inputId===req.params.inputId);
 if(!descriptor||!Buffer.isBuffer(req.body)||req.body.length!==descriptor.bytes||hash(req.body)!==descriptor.sha256||req.headers['content-type']!==descriptor.mime)fail('INPUT_MISMATCH');
 // Decode outside the global admission lock; immutable quote descriptors are rechecked below.
 try{await validateImage(req.body,descriptor.mime);}catch{
  const released=await tx(async c=>{
   const {rows:[j]}=await c.query(`SELECT j.*,q.plan FROM jobs j JOIN quotes q ON q.id=j.quote_id
    WHERE j.id=$1 AND j.user_id=$2 FOR UPDATE OF j`,[req.params.jobId,s.subject_id]);
   if(!j||j.upload_hash!==pre.upload_hash)return false;
   const pinned=j.plan.spec.inputs.find((input:any)=>input.inputId===req.params.inputId);
   if(!pinned||pinned.sha256!==descriptor.sha256||pinned.mime!==descriptor.mime||pinned.bytes!==descriptor.bytes)return false;
   if(j.status==='failed'&&j.safe_error_code==='INVALID_JOB_IMAGE')return true;
   if(!['awaiting_upload','ready'].includes(j.status))return false;
   const items=(await c.query('SELECT * FROM job_items WHERE job_id=$1 ORDER BY id FOR UPDATE',[j.id])).rows;
   if(items.some(item=>item.state!=='pending'))return false;
   for(const item of items)await release(c,j,item,'原始图片无法使用，任务尚未开始，释放预留');
   await c.query("UPDATE jobs SET safe_error_code='INVALID_JOB_IMAGE',safe_error_stage='workflow_validation' WHERE id=$1",[j.id]);
   await refreshJobStatusLocked(c,j);
   return true;
  });
  if(!released)fail('JOB_STATE',409,'任务状态已改变，请刷新后查看');
  drop(req.params.jobId);
  fail('INVALID_JOB_IMAGE',422,'图片格式或尺寸不受支持，已释放预占积分，请换图后重新提交');
 }
 let added=false;
 try{return await tx(async c=>{
  if(!pre.durable_queue)await lockAdmission(c);const j=(await c.query('SELECT j.*,q.plan FROM jobs j JOIN quotes q ON q.id=j.quote_id WHERE j.id=$1 AND j.user_id=$2 FOR UPDATE OF j',[req.params.jobId,s.subject_id])).rows[0];if(!j)fail('NOT_FOUND',404);
  if(!['awaiting_upload','ready'].includes(j.status))fail('JOB_STATE',409);
  if(hash(String(req.headers['x-upload-grant']??''))!==j.upload_hash)fail('UPLOAD_GRANT',403);
  const d=j.plan.spec.inputs.find((i:any)=>i.inputId===req.params.inputId);if(!d||d.sha256!==descriptor.sha256||d.bytes!==descriptor.bytes||d.mime!==descriptor.mime)fail('INPUT_MISMATCH');
  if(j.durable_queue){
   if(new Date(j.queue_expires_at)<=new Date())fail('JOB_QUEUE_EXPIRED',409,'图片上传已超时，请重新提交');
   await persistQueuedInput(c,j.id,d,req.body);
   const uploaded=await queuedInputIds(c,j.id);
   if(j.status!=='ready'&&j.plan.spec.inputs.every((input:any)=>uploaded.has(input.inputId))){
    await c.query("UPDATE jobs SET status='ready',revision=revision+1 WHERE id=$1",[j.id]);
   }
   return {accepted:true,sha256:d.sha256};
  }
  if(j.execution_node!==executionNode){const prior=j.execution_node?(await c.query('SELECT expires_at FROM executor_nodes WHERE id=$1',[j.execution_node])).rows[0]:undefined;if(prior&&new Date(prior.expires_at)>new Date())fail('INPUT_NODE_CHANGED',409,'临时上传连接已改变，请重新提交本地图片');await admitJob(c,executionNode,j.plan.spec.inputs,j.id,s.subject_id);}
  added=!arena.get(j.id)?.inputs.has(d.inputId);put(j.id,d.inputId,{bytes:req.body,mime:d.mime});await c.query('UPDATE jobs SET execution_node=$2 WHERE id=$1',[j.id,executionNode]);
  if(arena.get(j.id)?.inputs.size===new Set(j.plan.spec.inputs.map((i:any)=>i.inputId)).size)await c.query("UPDATE jobs SET status='ready',revision=revision+1 WHERE id=$1",[j.id]);return {accepted:true,sha256:d.sha256};
 });}catch(error){if(added)removeInput(req.params.jobId,req.params.inputId);throw error;}
});
route('PUT','/jobs/:jobId/recognition',async(req:any,reply:any)=>{const s=await user(req),jid=req.params.jobId;if(await relayMemoryRequest(req,reply,jid,s.subject_id,executionNode))return reply;const b=z.object({sha256:z.string().regex(/^[a-f0-9]{64}$/),analysis:z.string().trim().min(1).max(MAX_RECOGNITION_CHARS)}).strict().parse(req.body);await tx(async c=>{const j=(await c.query('SELECT j.status,j.durable_queue,q.plan FROM jobs j JOIN quotes q ON q.id=j.quote_id WHERE j.id=$1 AND j.user_id=$2 FOR UPDATE OF j',[jid,s.subject_id])).rows[0];if(!j)fail('NOT_FOUND',404);if(!['awaiting_upload','ready'].includes(j.status))fail('JOB_STATE',409);if(j.plan?.spec?.toolId!=='knit')fail('INVALID_RECOGNITION',400);const ref=j.plan.spec.inputs.find((i:any)=>i.role==='refImage');const inputs=j.durable_queue?await queuedInputIds(c,jid):arena.get(jid)?.inputs;if(!ref||ref.sha256!==b.sha256||!inputs?.has(ref.inputId))fail('INPUT_MISMATCH',400);if(j.durable_queue)await c.query('UPDATE jobs SET queue_recognition=$2 WHERE id=$1',[jid,b]);else putRecognition(jid,b);});reply.header('Cache-Control','no-store');return {accepted:true,sha256:b.sha256};});
route('GET','/jobs/:jobId/recognition',async(req:any,reply:any)=>{const s=await user(req),jid=req.params.jobId;if(await relayMemoryRequest(req,reply,jid,s.subject_id,executionNode))return reply;const j=(await pool.query('SELECT j.durable_queue,j.queue_recognition,q.plan FROM jobs j JOIN quotes q ON q.id=j.quote_id WHERE j.id=$1 AND j.user_id=$2',[jid,s.subject_id])).rows[0];if(!j)fail('NOT_FOUND',404);if(j.plan?.spec?.toolId!=='knit')fail('INVALID_RECOGNITION',400);const ref=j.plan.spec.inputs.find((i:any)=>i.role==='refImage'),r=j.durable_queue?j.queue_recognition:arena.get(jid)?.recognition;reply.header('Cache-Control','no-store');return ref&&r&&r.sha256===ref.sha256?{sha256:r.sha256,analysis:r.analysis}:{analysis:null};});
route('POST','/jobs/:jobId/start',async(req:any,reply:any)=>{
 const s=await user(req),jid=req.params.jobId;if(await relayMemoryRequest(req,reply,jid,s.subject_id,executionNode))return reply;
 await tx(async c=>{
  const waiting=(await c.query('SELECT durable_queue FROM jobs WHERE id=$1 AND user_id=$2',[jid,s.subject_id])).rows[0];
  if(!waiting?.durable_queue)await lockAdmission(c);const activeUser=(await c.query('SELECT status FROM users WHERE id=$1 FOR UPDATE',[s.subject_id])).rows[0];if(activeUser?.status!=='active')fail('UNAUTHORIZED',401,'账号已停用');
  const j=(await c.query('SELECT j.*,q.plan FROM jobs j JOIN quotes q ON q.id=j.quote_id WHERE j.id=$1 AND j.user_id=$2 FOR UPDATE OF j',[jid,s.subject_id])).rows[0];if(!j)fail('NOT_FOUND',404);
  if(await idem(c,s.subject_id,'start',req.headers['idempotency-key'],{jobId:jid},jid))return;
  if(['queued','running','delivering'].includes(j.status))return;const expected=j.plan?.spec?.inputs,uploaded=j.durable_queue?await queuedInputIds(c,jid):arena.get(jid)?.inputs;
  if(j.durable_queue&&new Date(j.queue_expires_at)<=new Date())fail('JOB_QUEUE_EXPIRED',409,'图片上传已超时，请重新提交');
  if(j.status!=='ready'||!Array.isArray(expected)||expected.some((input:any)=>!uploaded?.has(input.inputId)))fail('INPUTS_UNAVAILABLE',409,'原始图片尚未完整上传，请继续提交');
  const limits=await executionLimits(c);await c.query('SELECT user_id FROM wallets WHERE user_id=$1 FOR UPDATE',[s.subject_id]);
  const queued=Number((await c.query("SELECT count(*) FROM jobs WHERE user_id=$1 AND id<>$2 AND status='queued'",[s.subject_id,jid])).rows[0].count);
  if(queued>=limits.perUserQueued)fail('USER_QUEUE_FULL',429,'待执行任务过多，请先完成或取消已有任务');
  const deadline=j.durable_queue?queueDeadline(true):null;
  if(deadline)await c.query('UPDATE job_items SET hold_deadline=$2 WHERE job_id=$1',[jid,initialHoldDeadline(deadline)]);
  await c.query("UPDATE jobs SET status='queued',queued_at=now(),execution_node=$2,queue_expires_at=$3,revision=revision+1 WHERE id=$1",[jid,j.durable_queue?null:executionNode,deadline]);
 });
 // The executor can only observe committed queue rows; no fire-and-forget run inside tx.
 executor?.wake();return jobView(jid,s.subject_id);
});
route('GET','/jobs/:jobId/items/:itemId/content',async(req:any,reply:any)=>{
 const s=await user(req),{jobId,itemId}=req.params;
 acquireDownload(s.subject_id,reply,true);
 const itemFile=(await pool.query(`SELECT g.content AS bytes,g.nonce,g.trashed,i.output_mime AS mime,i.output_digest,i.state,i.gallery_purged_at
  FROM job_items i JOIN jobs j ON j.id=i.job_id
  LEFT JOIN generated_outputs g ON g.item_id=i.id AND g.user_id=j.user_id
  WHERE j.user_id=$1 AND i.id=$2 AND j.id=$3`,[s.subject_id,itemId,jobId])).rows[0];
 if(!itemFile)fail('NOT_FOUND',404);
 if(itemFile.gallery_purged_at)fail('IMAGE_PURGED',410,'图片已永久删除');
 if(itemFile.trashed)fail('IMAGE_TRASHED',410,'图片已移至回收站');
 const stored=itemFile.bytes&&['available','settled','delivery_uncertain','delivery_review'].includes(itemFile.state)?itemFile:undefined;
 if(!stored&&await relayMemoryRequest(req,reply,jobId,s.subject_id,executionNode))return reply;
 const data=stored??arena.get(jobId)?.outputs.get(itemId);
 if(!data){await jobView(jobId,s.subject_id);fail('OUTPUT_EXPIRED',410,'图片内容已过期');}
 const recordTransfer=!(stored?.state==='settled'||trustedRelay(req)||req.method==='HEAD');
 const item=stored?.state==='settled'?stored:await beginDelivery(jobId,itemId,s.subject_id,recordTransfer);
 reply.header('Cache-Control','no-store').header('X-Content-Type-Options','nosniff')
  .header('X-Content-SHA256',item.output_digest).header('Content-Length',String(data.bytes.length)).type(data.mime);
 if(data.nonce)reply.header('X-Delivery-Nonce',data.nonce);
 if(recordTransfer)reply.raw.once('finish',()=>{
  void finishDelivery(jobId,itemId).then(()=>refreshStatus(jobId)).catch(()=>console.error(JSON.stringify({event:'delivery_refresh_failed',jobId,itemId})));
 });
 return reply.send(Buffer.from(data.bytes.buffer,data.bytes.byteOffset,data.bytes.byteLength));
});
route('POST','/jobs/:jobId/receipts',async(req:any)=>{const s=await user(req),b=z.object({itemId:z.guid(),sha256:z.string().regex(/^[a-f0-9]{64}$/),bytes:z.number().int().positive(),deliveryNonce:z.string(),localSaveId:z.string().min(1).max(100)}).strict().parse(req.body),jid=req.params.jobId;await awaitDeliveryFinish(b.itemId,jid,s.subject_id);await tx(async c=>{const j=(await c.query('SELECT * FROM jobs WHERE id=$1 AND user_id=$2 FOR UPDATE',[jid,s.subject_id])).rows[0];if(!j)fail('NOT_FOUND',404);if(await idem(c,s.subject_id,'receipt',req.headers['idempotency-key'],{jobId:jid,...b},jid))return;const item=(await c.query('SELECT * FROM job_items WHERE id=$1 AND job_id=$2 FOR UPDATE',[b.itemId,jid])).rows[0];if(!item||item.output_digest!==b.sha256||item.output_bytes!==b.bytes||item.nonce_hash!==hash(b.deliveryNonce)||!item.transfer_complete)fail('DELIVERY_UNCONFIRMED',409);await c.query('UPDATE job_items SET acknowledged_at=coalesce(acknowledged_at,now()) WHERE id=$1',[item.id]);if(item.state==='released'||BigInt(item.released_units)>0n)return;await settleItem(c,j,item,'receipt','本地保存回执确认交付');});removeOutput(jid,b.itemId);await refreshStatus(jid);return jobView(jid,s.subject_id);});
route('POST','/jobs/:jobId/cancel',async(req:any)=>{
 const s=await user(req),jid=req.params.jobId;let cancelledOwner:string|null=null;
 await tx(async c=>{const j=(await c.query('SELECT * FROM jobs WHERE id=$1 AND user_id=$2 FOR UPDATE',[jid,s.subject_id])).rows[0];if(!j)fail('NOT_FOUND',404);if(await idem(c,s.subject_id,'cancel',req.headers['idempotency-key'],{jobId:jid},jid))return;
  if(await cancelElementsEnrichment(c,j)){cancelledOwner=j.lease_owner;return;}
  if(terminalJobStates.has(j.status))return;const items=(await c.query('SELECT * FROM job_items WHERE job_id=$1 ORDER BY id FOR UPDATE',[jid])).rows;
  // A result already being saved remains available; cancellation only stops work
  // that has not reached delivery, never a local transfer or acknowledged debit.
  if(!jobActions(j,items).actions.includes('cancel'))return;
  for(const i of items)if(i.state==='pending')await release(c,j,i,'任务取消');await c.query("UPDATE jobs SET cancel_requested=true WHERE id=$1",[jid]);
  j.cancel_requested=true;
  await refreshJobStatusLocked(c,j);
  cancelledOwner=j.lease_owner;
 });abortExecution(jid,cancelledOwner);return jobView(jid,s.subject_id);
});
function orderStatus(o:any){
 return o.status==='pending'&&o.expires_at&&o.expires_at<=new Date()?'expired':o.status;
}
function orderActions(o:any,staff?:{canAdjust:boolean;canFundRefund:boolean}){
 const status=orderStatus(o),now=Date.now(),actions:string[]=['view'],unavailableActions:Record<string,string>={};
 function action(key:string,reason:string|null){if(reason)unavailableActions[key]=reason;else actions.push(key);}
 const staffCashCheck=staff?.canAdjust && !o.affiliate_agent_id && !o.payment_cash_explicit;
 const queryable=['pending','expired'].includes(status)||(status==='paid'&&(o.affiliate_cash_pending||staffCashCheck));
 let checkReason:string|null=null;
 if(staff&&!staff.canAdjust)checkReason='需要资金管理权限';
 else if(!queryable)checkReason='当前订单状态无需查单';
 else if(!o.checkout_started||!o.merchant_config_id)checkReason='尚未发起渠道支付';
 else if(o.payment_query_lease_until>now)checkReason='正在核对付款结果';
 else if(!staff&&!o.affiliate_cash_pending&&o.created_at.getTime()<=now-7*86400000)checkReason='已超过自助查单期限';
 else if(!staff&&o.payment_next_query_at>now)checkReason='请稍后再核对';
 action('checkPayment',checkReason);
 if(staff){
  action('refund',!staff.canAdjust?'需要资金管理权限':status!=='paid'?'仅已付款订单可退款':
   !o.merchant_config_id?'缺少订单支付渠道':!staff.canFundRefund?'可用积分不足以退还本单':null);
 }else{
  action('pay',status!=='pending'?'订单已结束付款':!o.checkout_url?'付款码尚未就绪':null);
  if(['pending','reconciliation_required'].includes(status)||checkReason==='请稍后再核对'||checkReason==='正在核对付款结果')actions.push('refresh');
  actions.push('contactSupport');
 }
 return {actions,unavailableActions};
}
async function staffOrderViews(rows:any[],permissions:string[]){
 if(!rows.length)return [];

 const balances=await pool.query('SELECT user_id,available_units FROM wallets WHERE user_id=ANY($1::uuid[])',[rows.map(o=>o.user_id)]);
 const units=new Map(balances.rows.map(w=>[w.user_id,BigInt(w.available_units)]));
 return rows.map(o=>({...orderView(o),...orderActions(o,{canAdjust:permissions.includes('billing.adjust'),canFundRefund:(units.get(o.user_id)??0n)>=BigInt(o.credit_units)}),userId:o.user_id,paidAmountFen:o.payment_cash_explicit?o.paid_amount_fen:null}));
 }
const orderView=(o:any)=>({
 ...orderActions(o),id:o.id,...(o.package_id?{packageVersionId:o.package_id}:{}),kind:o.topup_rule_id?'topup':'package',...(o.topup_rule_id?{topupRuleVersionId:o.topup_rule_id}:{}),amountFen:o.amount_fen,creditUnits:o.credit_units,currency:'CNY',status:orderStatus(o),createdAt:o.created_at.toISOString(),expiresAt:o.expires_at?.toISOString(),payment:{status:o.checkout_url?'ready':o.checkout_started?'uncertain':'unconfigured',channel:o.channel,...(o.checkout_url?{checkoutUrl:o.checkout_url}:{}),...(o.payment_last_checked_at?{lastCheckedAt:o.payment_last_checked_at.toISOString()}:{}),...(o.payment_last_error_code?{checkFailed:true}:{}),...(!o.affiliate_cash_pending&&o.created_at.getTime()<Date.now()-7*86400000?{automaticChecksEnded:true}:{})}});route('POST','/orders',async(req:any)=>{const s=await user(req),b=z.object({packageVersionId:z.guid(),channel:z.enum(['wechat','alipay'])}).strict().parse(req.body),oid=id();const result=await tx(async c=>{const prior=await idem(c,s.subject_id,'order',req.headers['idempotency-key'],b,oid);if(prior)return prior;const p=(await c.query("SELECT * FROM packages WHERE id=$1 AND status='published' FOR SHARE",[b.packageVersionId])).rows[0];if(!p)fail('PACKAGE_UNAVAILABLE',409);await c.query('INSERT INTO orders(id,user_id,package_id,amount_fen,credit_units,channel) VALUES($1,$2,$3,$4,$5,$6)',[oid,s.subject_id,p.id,p.amount_fen,p.credit_units,b.channel]);
 await snapshotAffiliateOrder(c,oid,s.subject_id);
 return oid;});let order=(await pool.query('SELECT * FROM orders WHERE id=$1',[result])).rows[0];if(!order.checkout_started){try{await createCheckout(order);}catch{/* ambiguous gateway creation is retained and never automatically retried */}}order=(await pool.query('SELECT * FROM orders WHERE id=$1',[result])).rows[0];return orderView(order);});route('POST','/orders/topups',async(req:any)=>{const s=await user(req),b=z.object({ruleVersionId:z.guid(),amountFen:z.string().regex(/^[1-9]\d{0,9}$/),channel:z.enum(['wechat','alipay'])}).strict().parse(req.body),oid=id();const orderId=await tx(async c=>{const prior=await idem(c,s.subject_id,'topup-order',req.headers['idempotency-key'],b,oid);if(prior)return prior;const rule=await currentRecharge(c);if(!rule||rule.id!==b.ruleVersionId)fail('TOPUP_RULE_CHANGED',409,'充值规则已更新，请刷新后重试');const units=topupUnits(rule,b.amountFen);await c.query('INSERT INTO orders(id,user_id,package_id,topup_rule_id,amount_fen,credit_units,channel) VALUES($1,$2,NULL,$3,$4,$5,$6)',[oid,s.subject_id,rule.id,b.amountFen,units,b.channel]);
 await snapshotAffiliateOrder(c,oid,s.subject_id);
 return oid;});let order=(await pool.query('SELECT * FROM orders WHERE id=$1',[orderId])).rows[0];if(!order.checkout_started){try{await createCheckout(order);}catch{}}order=(await pool.query('SELECT * FROM orders WHERE id=$1',[orderId])).rows[0];return orderView(order);});
route('GET','/admin/recharge-rules',async(req:any)=>{await admin(req,'billing.read');const f=adminSearch(req,[],{statusColumn:'status'});return paged(req,'recharge_rules',f.where,f.args,rechargeView);});route('POST','/admin/recharge-rules',async(req:any)=>{const a=await admin(req,'prices.publish'),b=RechargeSchema.parse(req.body),rid=id();await tx(async c=>{await c.query("INSERT INTO recharge_rules(id,status,min_amount_fen,max_amount_fen,credit_units_per_yuan) VALUES($1,'draft',$2,$3,$4)",[rid,b.minAmountFen,b.maxAmountFen,b.creditUnitsPerYuan]);await audit(c,a.subject_id,'prices.publish',rid,'recharge-rule-create','new immutable recharge rule draft');});return rechargeView((await pool.query('SELECT * FROM recharge_rules WHERE id=$1',[rid])).rows[0]);});route('POST','/admin/recharge-rules/:id/publish',async(req:any)=>{const a=await admin(req,'prices.publish',true),b=reason.parse(req.body);const rule=await tx(async c=>{await c.query('SELECT pg_advisory_xact_lock(41804182)');await c.query("UPDATE recharge_rules SET status='archived' WHERE status='published'");const r=(await c.query("UPDATE recharge_rules SET status='published',published_at=now() WHERE id=$1 AND status='draft' RETURNING *",[req.params.id])).rows[0];if(!r)fail('NOT_FOUND',404);await audit(c,a.subject_id,'prices.publish',r.id,'recharge-rule-publish',b.reason);return r;});return rechargeView(rule);});
route('GET','/orders/:orderId',async(req:any)=>{const s=await user(req),o=(await pool.query('SELECT * FROM orders WHERE id=$1 AND user_id=$2',[req.params.orderId,s.subject_id])).rows[0];if(!o)fail('NOT_FOUND',404);return orderView(o);});route('POST','/orders/:orderId/check',async(req:any)=>{const s=await user(req);const o=(await pool.query('SELECT * FROM orders WHERE id=$1 AND user_id=$2',[req.params.orderId,s.subject_id])).rows[0];if(!o)fail('NOT_FOUND',404);const denied=orderActions(o).unavailableActions.checkPayment;const check=denied?{queried:false,reason:denied}:await queryPayment(o.id);return {order:orderView((await pool.query('SELECT * FROM orders WHERE id=$1 AND user_id=$2',[o.id,s.subject_id])).rows[0]),check};});route('GET','/orders',async(req:any)=>{const s=await user(req);await pool.query("UPDATE orders SET status='expired' WHERE user_id=$1 AND status='pending' AND expires_at<now()",[s.subject_id]);return paged(req,'orders','user_id=$1',[s.subject_id],orderView);});route('POST','/payments/:channel/webhook',async(req:any,reply:any)=>{if(!['wechat','alipay'].includes(req.params.channel))fail('PAYMENT_UNCONFIGURED',503);await fulfill(req.params.channel,req.paymentRaw??'',req.headers);if(req.params.channel==='alipay')return reply.type('text/plain').send('success');return {code:'SUCCESS',message:'成功'};});
route('GET','/admin/payment-reconciliations',async(req:any)=>{await admin(req,'billing.read');const f=adminSearch(req,['id::text', 'order_id::text', 'transaction_id'],{statusColumn:'state'});return paged(req,'payment_reconciliations',f.where,f.args,r=>({id:r.id,channel:r.channel,orderId:r.order_id,transactionId:r.transaction_id,amountFen:r.amount_fen,status:r.state,reason:r.reason,createdAt:r.created_at.toISOString()}));});route('POST','/admin/payment-reconciliations/:id/resolve',async(req:any)=>{const a=await admin(req,'billing.adjust',true),b=reason.parse(req.body);await tx(c=>idem(c,a.subject_id,'payment-reconcile',req.headers['idempotency-key'],{id:req.params.id,...b},req.params.id));return reconcilePayment(req.params.id,a.subject_id,b.reason);});
route('POST','/admin/orders/:id/check-payment',async(req:any)=>{const a=await admin(req,'billing.adjust',true),b=reason.parse(req.body);const o=(await pool.query('SELECT id FROM orders WHERE id=$1',[req.params.id])).rows[0];if(!o)fail('NOT_FOUND',404);await tx(async c=>{const prior=await idem(c,a.subject_id,'payment-check',req.headers['idempotency-key'],{orderId:o.id,reason:b.reason},o.id);if(!prior)await audit(c,a.subject_id,'billing.adjust',o.id,'payment-query',b.reason);});const result=await queryPayment(o.id,{force:true});
 const current=(await pool.query('SELECT * FROM orders WHERE id=$1',[o.id])).rows[0];
 return {...result,order:(await staffOrderViews([current],a.permissions))[0],affiliateCashPending:current.affiliate_cash_pending};});route('GET','/admin/orders',async(req:any)=>{const actor=await admin(req,'billing.read');const f=await adminUserSearch(req,'user_id',['id::text', 'user_id::text'],{statusColumn:"CASE WHEN status='pending' AND expires_at<=now() THEN 'expired' ELSE status END"});return paged(req,'orders',f.where,f.args,o=>o,rows=>staffOrderViews(rows,actor.permissions));});route('GET','/admin/refunds',async(req:any)=>{await admin(req,'billing.read');const f=adminSearch(req,['id::text', 'order_id::text'],{statusColumn:'state'});return paged(req,'refunds',f.where,f.args,r=>({id:r.id,orderId:r.order_id,status:r.state,amountFen:r.amount_fen,creditUnits:r.credit_units,reason:r.reason,createdAt:r.created_at.toISOString()}));});route('POST','/admin/orders/:id/refunds',async(req:any)=>{const a=await admin(req,'billing.adjust',true),b=reason.parse(req.body);const rid=await reserveRefund(req.params.id,a.subject_id,String(req.headers['idempotency-key']??''),b.reason);const r=await processRefund(rid,a.subject_id);return {id:r.id,orderId:r.order_id,status:r.state};});route('POST','/admin/refunds/:id/reconcile',async(req:any)=>{const a=await admin(req,'billing.adjust',true);const b=reason.parse(req.body);await tx(c=>idem(c,a.subject_id,'refund-reconcile',req.headers['idempotency-key'],{id:req.params.id,...b},req.params.id));await audit(pool,a.subject_id,'billing.adjust',req.params.id,'refund-query',b.reason);const r=await processRefund(req.params.id,a.subject_id,true);return {id:r.id,orderId:r.order_id,status:r.state};});
route('GET','/admin/payments',async(req:any)=>{
 await admin(req,'billing.read');
 const q=z.object({cursor:z.guid().optional(),limit:z.coerce.number().int().min(1).max(100).default(100)}).parse(req.query??{});
 const rows=(await pool.query(`
   WITH active AS (
     SELECT DISTINCT ON (channel) id FROM merchant_configs WHERE enabled ORDER BY channel,created_at DESC,id DESC
   )
   SELECT m.id,m.channel,m.app_id,m.merchant_id,m.notify_url,m.enabled,m.created_at,
          EXISTS (SELECT 1 FROM active WHERE active.id=m.id) AS current
   FROM merchant_configs m
   WHERE $1::uuid IS NULL OR (m.created_at,m.id)<(SELECT created_at,id FROM merchant_configs WHERE id=$1)
   ORDER BY m.created_at DESC,m.id DESC LIMIT $2`,[q.cursor??null,q.limit+1])).rows;
 const items=rows.slice(0,q.limit).map(r=>({id:r.id,channel:r.channel,appId:r.app_id,merchantId:r.merchant_id,notifyUrl:r.notify_url,enabled:r.enabled,current:r.current,configured:r.enabled,createdAt:r.created_at.toISOString()}));
 return {items,nextCursor:rows.length>q.limit?items.at(-1)?.id:null};
});
route('POST','/admin/payments',async(req:any)=>{const a=await admin(req,'providers.manage',true),b=parseMerchantInput(req.body),mid=await saveMerchant(b);await audit(pool,a.subject_id,'providers.manage',mid,'merchant-config','write-only encrypted merchant version');return {id:mid,channel:b.channel,appId:b.appId,merchantId:b.merchantId,notifyUrl:b.notifyUrl,enabled:b.enabled,configured:b.enabled};});
route('POST','/admin/auth/login',async(req:any,reply:any)=>{const b=credentials.parse(req.body);await guardLogin('admin',b.email,req,reply);const a=(await pool.query("SELECT * FROM admins WHERE email=$1 AND status='active'",[b.email])).rows[0];const passwordValid=await passwordVerifyAsync(b.password,a?.password_hash??DUMMY_PASSWORD_HASH);if(!a||!passwordValid)fail('LOGIN_FAILED',401,'凭据无效');if(passwordOnlyTestAdmin(a.id)){const s=await tx(async c=>{const issued=await session('admin',a.id,c,id(),false);await audit(c,a.id,'admins.manage',a.id,'test-password-login','explicit password-only test account');return issued;});reply.setCookie('zhixu_admin',s.accessToken,{httpOnly:true,secure:process.env.NODE_ENV==='production',sameSite:'strict',path:'/api/v1/admin',maxAge:900});reply.setCookie('zhixu_admin_csrf',s.csrfToken,{httpOnly:true,secure:process.env.NODE_ENV==='production',sameSite:'strict',path:'/api/v1/admin',maxAge:900});return {admin:{id:a.id,email:a.email,permissions:a.permissions},csrfToken:s.csrfToken};}const challengeId=id();await pool.query("INSERT INTO challenges VALUES($1,$2,now()+interval '3 minutes',false)",[challengeId,a.id]);return {challengeId};});
route('POST','/admin/auth/mfa/verify',async(req:any,reply:any)=>{const b=z.object({challengeId:z.guid(),totp:z.string().regex(/^\d{6}$/).optional(),recoveryCode:z.string().min(10).max(100).optional()}).strict().parse(req.body);Factor.parse({totp:b.totp,recoveryCode:b.recoveryCode});await guardLogin('admin','mfa:'+b.challengeId,req,reply);const data=await verifyAdminChallenge(b);reply.setCookie('zhixu_admin',data.s.accessToken,{httpOnly:true,secure:process.env.NODE_ENV==='production',sameSite:'strict',path:'/api/v1/admin',maxAge:900});reply.setCookie('zhixu_admin_csrf',data.s.csrfToken,{httpOnly:true,secure:process.env.NODE_ENV==='production',sameSite:'strict',path:'/api/v1/admin',maxAge:900});return {admin:{id:data.a.id,email:data.a.email,permissions:data.a.permissions},csrfToken:data.s.csrfToken};});
route('POST','/admin/auth/reauth',async(req:any)=>{const a=await admin(req);await tx(async c=>{await reauthenticate(c,a.subject_id,req.body);await c.query('UPDATE sessions SET mfa_at=now() WHERE id=$1',[a.id]);await audit(c,a.subject_id,'admins.manage',a.subject_id,'reauth','password and MFA verified');});return {recentMfaUntil:new Date(Date.now()+600000).toISOString()};});
route('POST','/admin/auth/mfa/enroll',async(req:any)=>{const a=await admin(req);return await tx(async c=>{await reauthenticate(c,a.subject_id,req.body);await c.query('UPDATE mfa_enrollments SET consumed=true WHERE admin_id=$1',[a.subject_id]);const e=newEnrollment(a.subject_id,a.email);await c.query("INSERT INTO mfa_enrollments VALUES($1,$2,$3,now()+interval '5 minutes',false)",[e.id,a.subject_id,e.cipher]);await c.query('UPDATE sessions SET mfa_at=now() WHERE id=$1',[a.id]);await audit(c,a.subject_id,'admins.manage',e.id,'mfa-enrollment-begin','current factor verified');return {enrollmentId:e.id,secret:e.secret,otpauthUri:e.uri,expiresAt:new Date(Date.now()+300000).toISOString()};});});
route('POST','/admin/auth/mfa/enroll/confirm',async(req:any)=>{const a=await admin(req,undefined,true),b=z.object({enrollmentId:z.guid(),totp:z.string().regex(/^\d{6}$/)}).strict().parse(req.body);const codes=await tx(async c=>{const codes=await confirmEnrollment(c,a.subject_id,b.enrollmentId,b.totp);await c.query("UPDATE sessions SET revoked_at=now() WHERE subject_type='admin' AND subject_id=$1 AND id<>$2 AND revoked_at IS NULL",[a.subject_id,a.id]);await c.query('UPDATE sessions SET mfa_at=now() WHERE id=$1',[a.id]);return codes;});return {recoveryCodes:codes};});
route('POST','/admin/auth/mfa/recovery-codes',async(req:any)=>{const a=await admin(req);const codes=await tx(async c=>{await reauthenticate(c,a.subject_id,req.body);const codes=recoveryCodes();await c.query('UPDATE admins SET recovery_hashes=$2 WHERE id=$1',[a.subject_id,JSON.stringify(recoveryHashes(codes))]);await c.query('UPDATE sessions SET mfa_at=now() WHERE id=$1',[a.id]);await audit(c,a.subject_id,'admins.manage',a.subject_id,'mfa-recovery-rotate','password and current factor verified');return codes;});return {recoveryCodes:codes};});
route('GET','/admin/auth/me',async(req:any,reply:any)=>{const a=await admin(req);let csrfToken=req.cookies.zhixu_admin_csrf;if(!csrfToken||hash(csrfToken)!==a.csrf_hash){csrfToken=hash('admin-csrf-recovery-v1:'+req.cookies.zhixu_admin);const updated=await pool.query("UPDATE sessions SET csrf_hash=$2 WHERE id=$1 AND revoked_at IS NULL AND expires_at>now() AND subject_type='admin' AND EXISTS(SELECT 1 FROM admins WHERE id=subject_id AND status='active')",[a.id,hash(csrfToken)]);if(!updated.rowCount)fail('ADMIN_UNAUTHORIZED',401,'请登录管理后台');reply.setCookie('zhixu_admin_csrf',csrfToken,{httpOnly:true,secure:process.env.NODE_ENV==='production',sameSite:'strict',path:'/api/v1/admin',maxAge:900});}reply.header('Cache-Control','no-store');return {admin:{id:a.subject_id,email:a.email,permissions:a.permissions},csrfToken};});route('POST','/admin/auth/logout',async(req:any,reply:any)=>{const a=await admin(req);await pool.query('UPDATE sessions SET revoked_at=now() WHERE id=$1',[a.id]);reply.clearCookie('zhixu_admin',{path:'/api/v1/admin'}).code(204);});route('GET','/admin/users',async(req:any)=>{
 const actor=await admin(req,'users.read');
 const filter=await adminUserSearch(req,'id',['phone','email','name','id::text'],{statusColumn:'status'});
 const finance=actor.permissions.includes('billing.read');
 if (!finance && !actor.permissions.includes('billing.adjust')) return paged(req,'users',filter.where,filter.args,userView);
 return paged(req,'users',filter.where,filter.args,userView,async rows=>{
   if (!rows.length) return [];
   const list=await pool.query(`SELECT u.id,a.id AS agent_id,a.code AS agent_code, parent.code AS effective_referrer_code, CASE WHEN m.assigned THEN parent.code END AS subaccount_code,
     CASE WHEN $2 THEN w.available_units END AS available_units,
     CASE WHEN $2 THEN w.reserved_units END AS reserved_units,
     CASE WHEN $2 THEN inviter.code END AS referrer_code
     FROM users u LEFT JOIN affiliate_agents a ON a.user_id=u.id
     LEFT JOIN affiliate_direct_members m ON m.user_id=u.id LEFT JOIN affiliate_agents parent ON parent.id=m.agent_id
     LEFT JOIN wallets w ON $2 AND w.user_id=u.id
     LEFT JOIN affiliate_referrals r ON $2 AND r.user_id=u.id
     LEFT JOIN affiliate_agents inviter ON inviter.id=r.agent_id
     WHERE u.id=ANY($1::uuid[])`,[rows.map(r=>r.id),finance]);
   const byUser=new Map(list.rows.map(r=>[r.id,r]));
   return rows.map(r=>{
     const detail=byUser.get(r.id);
     return {...userView(r),effectiveReferrerCode:detail?.effective_referrer_code??null,subaccountCode:detail?.subaccount_code??null,agentCode:detail?.agent_code??null,agentProfileId:detail?.agent_id??null,
       ...(finance?{availableUnits:detail?.available_units??null,reservedUnits:detail?.reserved_units??null,
         referrerCode:detail?.referrer_code??null,promotionSource:r.promotion_source??null}:{})};
   });
 });
});
route('POST','/admin/users/:id/revoke-sessions',async(req:any)=>{
 const actor=await admin(req,'users.sessions.revoke',true);
 const userId=z.guid().parse(req.params.id);
 const {reason:explanation}=reason.parse(req.body);
 await tx(async c=>{
  const target=await c.query('SELECT id FROM users WHERE id=$1 FOR UPDATE',[userId]);
  if(!target.rowCount)fail('NOT_FOUND',404,'找不到该用户');
  await c.query("UPDATE sessions SET revoked_at=now() WHERE subject_type='user' AND subject_id=$1 AND revoked_at IS NULL",[userId]);
  await audit(c,actor.subject_id,'users.sessions.revoke',userId,'revoke-sessions',explanation);
 });
 return {revoked:true};
});
route('GET','/admin/wallets/:userId/ledger',async(req:any)=>{await admin(req,'billing.read');return paged(req,'ledger','user_id=$1',[req.params.userId],ledgerView);});route('POST','/admin/wallets/:userId/adjustments',async(req:any)=>{const a=await admin(req,'billing.adjust',true),b=z.object({units:z.string().regex(/^-?[1-9]\d{0,11}$/),reason:z.string().min(3).max(500)}).strict().parse(req.body),rid=id();const resultId=await tx(async c=>{const prior=await idem(c,a.subject_id,'adjustment',req.headers['idempotency-key'],{userId:req.params.userId,...b},rid);if(prior)return prior;await ledger(c,req.params.userId,BigInt(b.units),0n,'admin_adjustment','adjust:'+rid,b.reason,a.subject_id);await audit(c,a.subject_id,'billing.adjust',req.params.userId,'adjustment',b.reason);return rid;});return {id:resultId};});
route('GET','/admin/providers',async(req:any)=>{await admin(req,'providers.manage');const routes=await routing();return paged(req,'providers',"status<>'archived'",[],p=>{const activeRoles=(['vision','image'] as const).filter(role=>routes[role][0]===p.id);const priorityByRole=Object.fromEntries((['vision','image'] as const).filter(role=>routes[role].includes(p.id)).map(role=>[role,routes[role].indexOf(p.id)+1]));return {...providerView(p),active:activeRoles.length>0,activeRoles,priorityByRole};});});const providerBase={imageTransport:z.enum(['auto','openai-images','toapis-async','br-async']).optional(),name:z.string().min(1).max(100),baseUrl:z.string().trim().url().transform(normalizeProviderBaseUrl),providerId:z.guid().optional(),apiKey:z.string().min(1).max(500),verifyConnection:z.boolean().optional()};const providerSchema=z.union([z.object({...providerBase,kind:z.enum(['vision','image']),model:z.string().min(1).max(200),capabilities:z.array(z.string().max(100)).max(20).optional()}).strict().transform(b=>{const {model,...rest}=b;return {...rest,visionModel:b.kind==='vision'?model:'',imageModel:b.kind==='image'?model:'',capabilities:[...new Set([...(b.capabilities??[]).filter(c=>c!=='vision'&&c!=='image-edit'),b.kind==='vision'?'vision':'image-edit'])]};}),z.object({...providerBase,visionModel:z.string().min(1).max(200),imageModel:z.string().min(1).max(200),capabilities:z.array(z.string().max(100)).max(20)}).strict()]);route('POST','/admin/providers/discover',async(req:any)=>{const a=await admin(req,'providers.manage',true);const b=z.object({baseUrl:z.string().max(2000),apiKey:z.string().min(1).max(500)}).strict().parse(req.body);return discoverProviderModels(b.baseUrl,b.apiKey,a.subject_id);});route('DELETE','/admin/providers/:id',async(req:any)=>{const a=await admin(req,'providers.manage',true),b=reason.parse(req.body);return tx(c=>archiveProvider(c,req.params.id,a.subject_id,b.reason));});route('POST','/admin/providers',async(req:any)=>{const a=await admin(req,'providers.manage',true),b=providerSchema.parse(req.body),pid=id();const {apiKey,providerId,verifyConnection,...config}=b;if(verifyConnection){const discovered=await discoverProviderModels(config.baseUrl,apiKey,a.subject_id);const selected=[config.visionModel,config.imageModel].filter(Boolean);if(selected.some(model=>!discovered.models.some(item=>item.id===model)))fail('PROVIDER_MODEL_UNAVAILABLE',422,'所选模型已不可用，请重新连接并选择模型');}const previous=providerId?(await pool.query('SELECT version FROM providers WHERE provider_id=$1 ORDER BY version DESC LIMIT 1',[providerId])).rows[0]:null;if(providerId&&!previous)fail('NOT_FOUND',404);await pool.query("INSERT INTO providers VALUES($1,$2,$3,$4,$5,$6,$7,now())",[pid,providerId??id(),Number(previous?.version??0)+1,config,encrypt(apiKey,pid),'••••'+apiKey.slice(-4),verifyConnection?'validated':'draft']);await audit(pool,a.subject_id,'providers.manage',pid,'create',verifyConnection?'model listing connection verified; generation not tested':'new provider draft');return providerView((await pool.query('SELECT * FROM providers WHERE id=$1',[pid])).rows[0]);});route('POST','/admin/providers/:id/test',async(req:any)=>{const a=await admin(req,'providers.manage',true);const p=(await pool.query("SELECT * FROM providers WHERE id=$1 AND status IN ('draft','validated','published')",[req.params.id])).rows[0];if(!p)fail('NOT_FOUND',404);if(isAsyncImageProvider(p.config)){const found=await discoverProviderModels(p.config.baseUrl,decrypt(p.secret_cipher,p.id),a.subject_id);if([p.config.visionModel,p.config.imageModel].filter(Boolean).some(model=>!found.models.some(candidate=>candidate.id===model)))fail('PROVIDER_MODEL_UNAVAILABLE',422,'所选模型已不可用，请重新连接并选择模型');await pool.query("UPDATE providers SET status='validated' WHERE id=$1 AND status='draft'",[p.id]);return {validated:true,checks:['async-model-list','async-generation-not-probed']};}const probeId=await reserveProviderProbe(p.id,a.subject_id,providerKind(p.config)==='combined'?2:1);/* Probe actual protocols with in-memory synthetic references. */const sharp=(await import('sharp')).default;const bytes=await sharp({create:{width:64,height:64,channels:3,background:'#42617a'}}).png().toBuffer();const svc=services(p.config,decrypt(p.secret_cipher,p.id));try{const roles=providerKind(p.config);const checks:string[]=[];if(roles!=='image'){await svc.vision({prompt:'Describe the color of this image in one word.',images:[{bytes,mime:'image/png'}]});checks.push('vision-image');}const maskEnabled=roles!=='vision'&&p.config.capabilities.includes(REGION_MASK_CAPABILITY);const regionMask=maskEnabled?await createRegionMask({bytes,mime:'image/png'},{x:.25,y:.25,width:.5,height:.5}):undefined;if(roles!=='vision'){await svc.edit({prompt:'Create a plain blue square using these two reference images.',images:[{bytes,mime:'image/png'},{bytes,mime:'image/png'}],...(regionMask?{regionMask}:{})});checks.push('two-reference-edit',...(maskEnabled?['region-mask-v1-protocol']:[]),'output-decode');}await pool.query("UPDATE providers SET status='validated' WHERE id=$1 AND status IN ('draft','validated')",[p.id]);await pool.query("UPDATE provider_probe_attempts SET status='succeeded' WHERE id=$1",[probeId]);await audit(pool,a.subject_id,'providers.manage',p.id,'test',checks.join(',')+' protocol passed; visual mask adherence not evaluated');return {validated:true,checks,visualAdherenceEvaluated:false};}catch{await pool.query("UPDATE provider_probe_attempts SET status='failed_or_uncertain' WHERE id=$1",[probeId]);await audit(pool,a.subject_id,'providers.manage',p.id,'test-failed','provider protocol probe did not complete');return {validated:false,checks:['provider-protocol-failed']};}});route('POST','/admin/providers/:id/publish',async(req:any)=>{const a=await admin(req,'providers.manage',true),b=reason.parse(req.body);const p=await tx(async c=>{await lockRouting(c);const row=(await c.query("UPDATE providers SET status='published' WHERE id=$1 AND status='validated' RETURNING *",[req.params.id])).rows[0];if(!row)fail('PROVIDER_NOT_VALIDATED',409);await registerProvider(c,row,a.subject_id,b.reason);await audit(c,a.subject_id,'providers.manage',row.id,'publish-and-route',b.reason);return row;});return providerView(p);});
route('POST','/admin/providers/:id/traffic',async(req:any)=>{
 const operator=await admin(req,'providers.manage',true),pid=z.guid().parse(req.params.id);
 const b=z.object({role:z.enum(['image','vision']),paused:z.boolean(),reason:z.string().trim().min(3).max(500)}).strict().parse(req.body);
 return setChannelPaused(pid,b.role,b.paused,operator.subject_id,b.reason);
});
route('GET','/admin/provider-health',async(req:any)=>{await admin(req,'providers.manage');return {items:await providerHealthView()};});
route('GET','/admin/provider-routing',async(req:any)=>{await admin(req,'providers.manage');return routing();});route('PUT','/admin/provider-routing',async(req:any)=>{const a=await admin(req,'providers.manage',true);const b=z.object({revision:z.string(),vision:z.array(z.string()),image:z.array(z.string()),asyncImageOnly:z.boolean().optional(),reason:z.string().trim().min(3).max(500)}).strict().parse(req.body);const {reason:why,...value}=b;const next=routingSchema.parse(value);return tx(c=>saveRouting(c,next,a.subject_id,why));});
route('POST','/admin/providers/:id/activate',async(req:any)=>{const a=await admin(req,'providers.manage',true),b=reason.parse(req.body);const p=await tx(async c=>{await lockRouting(c);const row=(await c.query("SELECT * FROM providers WHERE id=$1 AND status='published' FOR SHARE",[req.params.id])).rows[0];if(!row)fail('PROVIDER_NOT_PUBLISHED',409);await registerProvider(c,row,a.subject_id,b.reason,true);await audit(c,a.subject_id,'providers.manage',row.id,'activate',b.reason);return row;});return providerView(p);});
route('GET','/admin/prices',async(req:any)=>{await admin(req,'billing.read');const f=adminSearch(req,[],{statusColumn:'status'});return paged(req,'prices',f.where,f.args,priceView);});route('POST','/admin/prices',async(req:any)=>{const a=await admin(req,'prices.publish'),b=z.object({rules:z.array(z.object({toolId:z.enum(TOOL_IDS),operation:z.string().min(1).max(100),unitPrice:z.string().regex(/^(0|[1-9]\d{0,11})$/),enabled:z.boolean()}).strict()).min(1).max(500)}).strict().parse(req.body),pid=id();if(new Set(b.rules.map(x=>x.toolId+':'+x.operation)).size!==b.rules.length)fail('DUPLICATE_PRICE');await pool.query("INSERT INTO prices VALUES($1,'draft',$2,now(),NULL)",[pid,JSON.stringify(customerPriceRules(b.rules))]);await audit(pool,a.subject_id,'prices.publish',pid,'create','new price draft');return priceView((await pool.query('SELECT * FROM prices WHERE id=$1',[pid])).rows[0]);});route('POST','/admin/prices/:id/publish',async(req:any)=>{const a=await admin(req,'prices.publish',true),b=reason.parse(req.body);const p=(await pool.query("UPDATE prices SET status='published',published_at=now() WHERE id=$1 AND status='draft' RETURNING *",[req.params.id])).rows[0];if(!p)fail('NOT_FOUND',404);await audit(pool,a.subject_id,'prices.publish',p.id,'publish',b.reason);return priceView(p);});
route('POST','/admin/packages/:id/price',async(req:any)=>{
 const actor=await admin(req,'prices.publish',true);
 const change=packagePriceChange.parse(req.body);
 return tx(c=>replacePackagePrice(c,actor.subject_id,req.params.id,change,req.headers['idempotency-key']));
});
route('GET','/admin/packages',async(req:any)=>{await admin(req,'billing.read');const f=adminSearch(req,['name', 'id::text'],{statusColumn:'status'});return paged(req,'packages',f.where,f.args,packageView);});route('POST','/admin/packages',async(req:any)=>{const a=await admin(req,'prices.publish'),b=packageDraft.parse(req.body),pid=id();await pool.query("INSERT INTO packages(id,name,description,amount_fen,credit_units,status,original_amount_fen) VALUES($1,$2,$3,$4,$5,'draft',$6)",[pid,b.name,b.description,b.amountFen,b.creditUnits,b.originalAmountFen??null]);await audit(pool,a.subject_id,'prices.publish',pid,'package-create','new package draft');return packageView((await pool.query('SELECT * FROM packages WHERE id=$1',[pid])).rows[0]);});route('POST','/admin/packages/:id/publish',async(req:any)=>{const a=await admin(req,'prices.publish',true),b=reason.parse(req.body);const p=(await pool.query("UPDATE packages SET status='published' WHERE id=$1 AND status='draft' RETURNING *",[req.params.id])).rows[0];if(!p)fail('NOT_FOUND',404);await audit(pool,a.subject_id,'prices.publish',p.id,'package-publish',b.reason);return packageView(p);});route('POST','/admin/packages/:id/archive',async(req:any)=>{const a=await admin(req,'prices.publish',true),b=reason.parse(req.body);const p=await tx(async c=>{const row=(await c.query("UPDATE packages SET status='archived' WHERE id=$1 AND status IN ('draft','published','archived') RETURNING *",[req.params.id])).rows[0];if(!row)fail('NOT_FOUND',404);await audit(c,a.subject_id,'prices.publish',row.id,'package-archive',b.reason);return row;});return packageView(p);});
route('GET','/admin/delivery-reconciliations',async(req:any)=>{
 await admin(req,'billing.read');const q=z.object({cursor:z.guid().optional(),limit:z.coerce.number().int().min(1).max(100).default(50)}).parse(req.query??{}),values:any[]=[];let cursor='';
 if(q.cursor){values.push(q.cursor);cursor=' AND (coalesce(i.review_required_at,j.created_at),i.id)<(SELECT coalesce(i2.review_required_at,j2.created_at),i2.id FROM job_items i2 JOIN jobs j2 ON j2.id=i2.job_id WHERE i2.id=$1)';}values.push(q.limit+1);
 const rows=(await pool.query(`SELECT i.*,${reviewEvidence},j.user_id,j.tool_id,j.status AS job_status,j.lease_owner,j.lease_until,j.created_at AS job_created_at FROM job_items i JOIN jobs j ON j.id=i.job_id LEFT JOIN quotes q ON q.id=j.quote_id WHERE i.state IN ('delivery_review','delivery_uncertain')`+cursor+" ORDER BY coalesce(i.review_required_at,j.created_at) DESC,i.id DESC LIMIT $"+values.length,values)).rows,items=rows.slice(0,q.limit);
 return{items:items.map(item=>({jobId:item.job_id,itemId:item.id,userId:item.user_id,toolId:item.tool_id,label:item.label,quotedUnits:item.quoted_units,settledUnits:item.settled_units,releasedUnits:item.released_units,heldUnits:heldUnits(item),deliveryPolicyVersion:item.delivery_policy_version,status:item.state,startedAt:item.delivery_started_at?.toISOString(),completedAt:item.delivery_completed_at?.toISOString(),holdDeadline:item.hold_deadline?.toISOString(),createdAt:item.job_created_at.toISOString(),evidenceSource:item.delivery_evidence_version,safeError:item.safe_error,resolutionEligibility:resolutionEligibility({status:item.job_status,lease_owner:item.lease_owner,lease_until:item.lease_until},item)})),nextCursor:rows.length>q.limit?items.at(-1)?.id??null:null};
});
route('POST','/admin/jobs/:jobId/items/:itemId/resolve-delivery',async(req:any)=>{
 const a=await admin(req,'billing.adjust',true),b=z.object({resolution:z.enum(['settle','release']),reason:z.string().trim().min(3).max(500)}).strict().parse(req.body);const{jobId,itemId}=z.object({jobId:z.guid(),itemId:z.guid()}).parse(req.params);
 await tx(async c=>{const previous=await idem(c,a.subject_id,'resolve-delivery',req.headers['idempotency-key'],{jobId,itemId,...b},jobId);if(previous)return;
  const job=(await c.query('SELECT * FROM jobs WHERE id=$1 FOR UPDATE',[jobId])).rows[0];if(!job)fail('NOT_FOUND',404);const item=(await c.query(`SELECT i.*,${reviewEvidence} FROM job_items i LEFT JOIN quotes q ON q.id=$3 WHERE i.id=$1 AND i.job_id=$2 FOR UPDATE OF i`,[itemId,jobId,job.quote_id])).rows[0];if(!item)fail('NOT_FOUND',404);
  const eligibility=resolutionEligibility(job,item),uncertain=item.state==='delivery_uncertain';
  if(item.state==='delivery_review'&&item.delivery_policy_version===LIBRARY_POLICY_VERSION&&b.resolution==='settle')fail('CLOUD_PUBLICATION_REQUIRED',409,'云端任务只在结果保存到账户时结算');
  if(uncertain&&b.resolution!=='release')fail('DELIVERY_RELEASE_ONLY',409,'未生成结果的任务仅可释放预留，不能结算');
  if(b.resolution==='release'?!eligibility.canRelease:!eligibility.canSettle)fail(uncertain?'DELIVERY_RECOVERY_INELIGIBLE':'DELIVERY_ALREADY_RESOLVED',409,'该项目仍在执行、已有结果或交付证据，或已处理，暂不能按此方式核对');
  if(b.resolution==='settle')await settleItem(c,job,item,'admin_settle',b.reason,a.subject_id);else{await release(c,job,item,b.reason,!uncertain);await c.query('UPDATE job_items SET resolution_reason=$2 WHERE id=$1',[item.id,b.reason]);}
  await refreshJobStatusLocked(c,job);await audit(c,a.subject_id,'billing.adjust',item.id,uncertain?'delivery-uncertain-release':'delivery-'+b.resolution,b.reason);
 });return jobView(jobId);
});
route('GET','/admin/overview',async(req:any,reply:any)=>{
 const actor=await admin(req),has=(permission:string)=>actor.permissions.includes(permission);
 // Compare the same milliseconds returned to clients; PostgreSQL otherwise retains microseconds.
 const {rows:[r]}=await pool.query(`WITH bounds AS (SELECT date_trunc('milliseconds',now()) AS until)
   SELECT (SELECT count(*)::text FROM users WHERE $1) AS users,
     (SELECT count(*)::text FROM jobs WHERE $1) AS jobs,
     (SELECT count(*)::text FROM providers WHERE $2) AS providers,
     (SELECT count(*)::text FROM prices WHERE $3) AS prices,
     until, until - interval '24 hours' AS since, stats.*
   FROM bounds CROSS JOIN LATERAL (
     SELECT count(*)::text AS total, count(*) FILTER (WHERE status='failed')::text AS failed,
       count(*) FILTER (WHERE status='partial')::text AS partial
     FROM jobs WHERE $1 AND created_at >= until - interval '24 hours' AND created_at < until
   ) AS stats`,[has('users.read'),has('providers.manage'),has('billing.read')]);
 reply.header('Cache-Control','no-store');
 return {users:has('users.read')?r.users:null,jobs:has('users.read')?r.jobs:null,
   providers:has('providers.manage')?r.providers:null,prices:has('billing.read')?r.prices:null,
   updatedAt:r.until.toISOString(),recentJobs:has('users.read')?{
     from:r.since.toISOString(),to:r.until.toISOString(),total:r.total,failed:r.failed,partial:r.partial
   }:null};
});
route('GET','/admin/execution-settings',async(req:any,reply:any)=>{await admin(req,'providers.manage');reply.header('Cache-Control','no-store');return executionSettingsWithUsage();});
route('PATCH','/admin/execution-settings',async(req:any)=>{const s=await admin(req,'providers.manage',true),b=z.object({limits:ExecutionLimitsSchema,reason:z.string().trim().min(3).max(500)}).strict().parse(req.body);await tx(async c=>{await c.query("INSERT INTO runtime_settings(key,config) VALUES('execution',$1) ON CONFLICT(key) DO UPDATE SET config=excluded.config,updated_at=now()",[JSON.stringify(b.limits)]);await audit(c,s.subject_id,'providers.manage','execution','execution-settings-update',b.reason);});return {limits:b.limits};});
route('GET','/live',async()=>({status:'ok'}));
route('GET','/ready',async(_req:any,reply:any)=>{if(draining){reply.code(503);return {status:'draining'};}try{await pool.query('SELECT 1');return {status:'ready'};}catch{reply.code(503);return {status:'unavailable'};}});
route('GET','/admin/jobs',async(req:any)=>{await admin(req,'users.read');const f=await adminUserSearch(req,'user_id',['id::text','tool_id','status','user_id::text'],{statusColumn:'status',dateRange:true});return paged(req,'jobs',f.where,f.args,r=>r,rows=>jobViews(rows));});route('GET','/admin/audit',async(req:any)=>{await admin(req,'audit.read');const f=adminSearch(req,['id::text','actor_id::text','resource_id','action','reason','permission'],{dateRange:true});return paged(req,'audit',f.where,f.args,a=>({id:a.id,actorId:a.actor_id,permission:a.permission,resourceId:a.resource_id,action:a.action,reason:a.reason,createdAt:a.created_at.toISOString()}));});
// An injected test server has no registered executor. Its tests advance recovery explicitly.
function scheduleMaintenance(run: () => void, intervalMs: number) {
  if (!executor) return;
  setImmediate(run);
  const timer = setInterval(run, intervalMs);
  timer.unref();
  return timer;
}
let maintenance:Promise<void>|undefined;const sweepOnce=()=>{if(maintenance||draining)return;maintenance=sweep(false,executionNode).catch(()=>console.error(JSON.stringify({event:'task_sweep_failed'}))).finally(()=>{maintenance=undefined;});};
const timer = scheduleMaintenance(sweepOnce, 5000);
let paymentRecovery:Promise<unknown>|undefined;const recoverPaymentsOnce=()=>{if(paymentRecovery||draining)return;paymentRecovery=recoverPayments({limit:5}).catch(()=>console.error(JSON.stringify({event:'payment_recovery_failed'}))).finally(()=>{paymentRecovery=undefined;});};
const paymentRecoveryTimer = scheduleMaintenance(recoverPaymentsOnce, 30000);
let recovery:Promise<void>|undefined;const recoverOnce=()=>{if(recovery||draining)return;recovery=recoverAsyncImages(executionNode).catch(()=>console.error(JSON.stringify({event:'async_task_recovery_failed'}))).finally(()=>{recovery=undefined;});};
const recoveryTimer = scheduleMaintenance(recoverOnce, 5000);
app.decorate('prepareShutdown',async()=>{if(draining)return;draining=true;await executor?.drain();const duration=Number(process.env.EXECUTION_DELIVERY_DRAIN_MS??10000);if(!Number.isInteger(duration)||duration<0||duration>600000)throw new Error('Invalid EXECUTION_DELIVERY_DRAIN_MS');const deadline=Date.now()+duration;while(executor&&Date.now()<deadline){const pending=Number((await pool.query("SELECT count(*) FROM job_items i JOIN jobs j ON j.id=i.job_id WHERE j.execution_node=$1 AND i.state='available' AND NOT i.transfer_complete",[executionNode])).rows[0].count);if(!pending)break;await new Promise(r=>setTimeout(r,100));}});app.addHook('onClose',async()=>{clearInterval(timer);clearInterval(recoveryTimer);if(paymentRecoveryTimer)clearInterval(paymentRecoveryTimer);await executor?.close();await maintenance;await recovery;await paymentRecovery;});return app;}
