import {pool} from '@zhixu/db';
import {TOOL_IDS} from '@zhixu/contracts';
import {collectionForm} from './collections.js';
import {designResourceActions,designResourceFields,unusedDraftFileHours} from './workspace.js';
import {policy} from './jobs.js';
import {libraryPolicy,purgePrerequisite} from './gallery.js';
import {supportContact} from './support.js';
import {executionLimits} from './execution-settings.js';
import {currentRecharge,rechargeView} from './recharge.js';
import {catalogNames,getToolVisibility} from './tool-catalog.js';
import {readDirectory,directoryParents} from './tool-directory.js';
import {toolPricing} from './tool-pricing.js';

interface Rule {
 key:string; title:string; scope:string; value:string; source:string; editor?:string;
 updatedAt?:Date; updatedBy?:string;
}

const actions:Record<string,string>={view:'查看',apply:'应用',copy:'复制',edit:'编辑',delete:'删除',setPersonalLocks:'设置个人锁定'};
const priceSource:Record<string,string>={explicit:'操作单价',legacy:'沿用历史操作',default:'工具默认价',missing:'未定价'};
const disposition=(action:string)=>({settle:'结算',manual_review:'人工核对',release:'释放'})[action]??action;
const hundredths=(units:string)=> (Number(units)/100).toLocaleString('zh-CN',{maximumFractionDigits:2});

// Use the same effective readers as the public catalog, validators and quote path.
// Audit metadata is associated only with the specific kind of published change.
export async function effectiveRules(permissions:string[],query='') {
 const rows:Rule[]=[];
 const metadata=new Map<Rule,string>();
 const allow=(p:string)=>permissions.includes(p)||permissions.includes('*');
 const add=(row:Rule,resource?:string,action?:string)=>{
  rows.push(row);
  if(resource && action)metadata.set(row,resource+'/'+action);
 };
 const [directory,visible,contact]=await Promise.all([readDirectory(),getToolVisibility(),supportContact()]);
 const names=catalogNames(directory);
 for(const [groupIndex,group] of directory.categories.entries()){
  for(const [toolIndex,tool] of group.tools.entries()){
   const ids=TOOL_IDS.filter(id=>(directoryParents[id]??id)===tool.id);
   const editor=allow('billing.read')?'prices':undefined;
   add({key:'directory.'+tool.id,title:tool.name,scope:'创作目录、首页常用和新建创作',value:
    [group.name+' · 第 '+(groupIndex+1)+' 类 / 第 '+(toolIndex+1)+' 项',tool.summary,tool.description,'工具 ID '+ids.join('、'),...(tool.searchAliases?.length?['搜索别名 '+tool.searchAliases.join('、')]:[])].join('\n'),
    source:'创作工具目录 · 版本 '+directory.revision,editor},'creation-tool-directory','tool-directory');
   for(const id of ids)add({key:'visibility.'+id,title:tool.name+' · '+id,scope:'工具入口与提交权限',
    value:visible.has(id)?'显示':'隐藏',source:'工具管理 · 显示状态',editor},id,'tool-visibility');
  }
 }
 for(const kind of ['style','material'] as const){
  const form=collectionForm(kind),title=kind==='style'?'款式档案':'素材库';
  for(const [group,fields] of [['资料',form.fields],['图片',form.memberFields]] as const){
   for(const field of fields)add({key:[kind,group,field.id].join('.'),title:title+' · '+field.label,scope:group+'字段',
    value:('options' in field?field.options.join('、')+'；默认 '+field.defaultValue:
     'maxItems' in field?'最多 '+field.maxItems+' 项，每项 '+field.itemMaxLength+' 字':'最多 '+field.maxLength+' 字')+
     ('required' in field && field.required?'，必填':''),source:'资源表单定义'});
  }
 }
 for(const kind of ['briefs','genes'] as const){
  const label=kind==='genes'?'设计基因':'设计 Brief';
  for(const preset of [true,false]){
   add({key:kind+'.'+(preset?'preset':'personal'),title:label+'权限',scope:preset?'平台预设':'账户自建',
    value:designResourceActions(kind,preset).map(id=>actions[id]??id).join('、'),source:'设计资源权限'});
  }
  add({key:kind+'.fields',title:label+'字段',scope:'资源中心与创作表单',
   value:designResourceFields(kind).map(f=>f.label+(f.personalLock?'（可个人锁定）':'')).join('、'),source:'设计资源字段'});
 }
 const presets=await pool.query(`SELECT 'briefs' AS kind,id,name,fields,display_order FROM design_brief_presets
   UNION ALL SELECT 'genes',id,name,fields,display_order FROM design_gene_presets ORDER BY kind,display_order,id`);
 for(const kind of ['briefs','genes'] as const){
  const fields=designResourceFields(kind);
  for(const preset of presets.rows.filter(r=>r.kind===kind))add({key:kind+'.preset.'+preset.id,title:preset.name,
   value:fields.filter(f=>preset.fields[f.id]).map(f=>f.label+'：'+preset.fields[f.id]).join('\n')||'无预填字段',
   scope:kind==='genes'?'全平台预设设计基因':'全平台预设 Brief',source:'已安装资源预设'});
 }
 add({key:'workspace.close',title:'工作页关闭与草稿文件清理',scope:'账户工作区',
  value:'关闭的工作页移出草稿，已生成的图片保留在生成记录。保存工作区或上传新文件时，写入已超过 '+unusedDraftFileHours+' 小时且无草稿引用的工作区文件会被清理。',source:'工作区保存规则'});
 add({key:'gallery.purge',title:'生成图片永久删除',scope:'账户生成记录',value:purgePrerequisite+'。回收站中的图片可还原，永久删除会移除图片及其在素材集合中的关联。',source:'图库回收规则'});
 add({key:'support.contact',title:'客服联系方式',scope:'用户端客服中心',
  value:'微信号 '+(contact.wechat||'未设置')+' · 二维码'+(contact.qrUrl?'已设置':'未设置'),
  source:'客服中心 · 联系方式',editor:allow('admins.manage')?'support/contact':undefined},'support-contact','support-contact-update');
 if(allow('billing.read')){
  const [prices,packages,activeRecharge]=await Promise.all([
   pool.query("SELECT id,rules,published_at FROM prices WHERE status='published' ORDER BY published_at DESC LIMIT 1"),
   pool.query("SELECT id,name,amount_fen,original_amount_fen,credit_units FROM packages WHERE status='published' ORDER BY amount_fen,id"),currentRecharge()]);
  const price=prices.rows[0];
  for(const id of TOOL_IDS){
   for(const op of toolPricing(id,price?.rules??[]))add({key:'price.'+id+'.'+op.operation,title:names[id]+' · '+op.label,scope:'操作报价与提交',
    value:op.unitPrice==null?'待定价':(op.enabled?'启用':'停用')+' · '+hundredths(op.unitPrice)+' 积分 / '+op.unit,
    source:'工具定价 · '+priceSource[op.source],editor:'prices',updatedAt:price?.published_at},price?.id,'publish');
  }
  for(const item of packages.rows)add({key:'package.'+item.id,title:item.name,scope:'已上架积分套餐',
   value:hundredths(item.amount_fen)+' 元 · '+hundredths(item.credit_units)+' 积分'+(item.original_amount_fen?' · 原价 '+hundredths(item.original_amount_fen)+' 元':''),
   source:'已发布套餐',editor:'packages'},item.id,'package-publish');
  const recharge=activeRecharge && rechargeView(activeRecharge);
  add({key:'recharge',title:'自定义充值',scope:'账户充值',
   value:recharge?hundredths(recharge.minAmountFen)+' 至 '+hundredths(recharge.maxAmountFen)+' 元，步长 '+hundredths(recharge.stepFen)+' 元，每元 '+hundredths(recharge.creditUnitsPerYuan)+' 积分':'尚未发布',
   source:'充值规则',editor:'recharge-rules',updatedAt:activeRecharge?.published_at},recharge?.id,'recharge-rule-publish');
  add({key:'delivery',title:'临时交付结算',scope:'临时下载任务',value:'结果保留 '+policy.memoryWindowSeconds+' 秒，交付待确认 '+policy.uncertainHoldSeconds+' 秒。到期处理：完整传输 '+disposition(policy.completedTransferAtDeadline)+'，证据不清 '+disposition(policy.ambiguousTransferAtDeadline)+'，未传输 '+disposition(policy.neverSentAtDeadline),
   source:policy.billingPolicyVersion});
  add({key:'delivery.cloud',title:'账户图库结算',scope:'保存到账户的生成结果',value:libraryPolicy.settleOn==='durable_publication'?'结果保存到账户时结算':libraryPolicy.settleOn,source:libraryPolicy.billingPolicyVersion});
 }
 if(allow('providers.manage')){
  const limits=await executionLimits();
  const labels={globalConcurrency:'全站并发',perUserConcurrency:'单用户并发',perUserQueued:'单用户排队',dailyCalls:'每日服务商调用',dailyBudgetFen:'每日预算（分）',maxAttemptsPerJob:'每个任务尝试次数'};
  for(const [key,label] of Object.entries(labels))add({key:'execution.'+key,title:label,scope:'任务执行',
   value:String(limits[key as keyof typeof limits]),source:'运行时执行限额',editor:'settings'},'execution','execution-settings-update');
 }
 const resources=[...new Set([...metadata.values()].map(k=>k.split('/')[0]))];
 const audit=await pool.query(`SELECT DISTINCT ON (resource_id,action) resource_id,action,actor_id,created_at
   FROM audit WHERE resource_id=ANY($1::text[]) ORDER BY resource_id,action,created_at DESC,id DESC`,[resources]);
 const latest=new Map(audit.rows.map(a=>[a.resource_id+'/'+a.action,a]));
 for(const [rule,key] of metadata){
  const change=latest.get(key)??(rule.key.startsWith('package.')?latest.get(key.replace('/package-publish','/package-price-change')):undefined);
  if(change){rule.updatedAt=change.created_at;rule.updatedBy=change.actor_id??undefined;}
 }
 const needle=query.trim().toLowerCase();
 return {items:rows.filter(r=>[r.key,r.title,r.scope,r.value,r.source].some(v=>v.toLowerCase().includes(needle)))};
}
