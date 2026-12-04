import {STUDIO_TOOL_IDS,TOOL_IDS,type ToolId} from '@zhixu/contracts';
import {operationRegistry,outputKind} from '@zhixu/workflows-server';
import type {DB} from '@zhixu/db';
import {resolveToolPrice} from './tool-pricing.js';
import {id} from './security.js';

const firstCatalogVersion = 'commercial-20261123-v1';
const firstCatalogPackages = [
  {name:'体验包',yuan:29,credits:30},
  {name:'设计师包',yuan:99,credits:110},
  {name:'工作室包',yuan:299,credits:360},
  {name:'批量创作包',yuan:699,credits:900},
];
const studioTools=new Set<ToolId>(STUDIO_TOOL_IDS);
function defaultPriceOperations(toolId:ToolId){
  // Studio retries inherit the generation price until an operator specifies an override.
  return operationRegistry[toolId].filter(operation=>operation!=='retry'||!studioTools.has(toolId));
}

// Called inside one transaction. The marker also preserves the IDs and rate
// used before publication; subsequent operator edits survive every rerun.
async function installFirstCatalog(c:DB) {
  await c.query('SELECT pg_advisory_xact_lock(41802311)');
  const marker=await c.query('SELECT config FROM runtime_settings WHERE key=$1',[firstCatalogVersion]);
  if (marker.rowCount) return {applied:false,version:firstCatalogVersion};
  const previous=(await c.query("SELECT id,rules FROM prices WHERE status='published' ORDER BY published_at DESC LIMIT 1")).rows[0];
  const priceId=id();
  const rules=TOOL_IDS.flatMap(toolId=>defaultPriceOperations(toolId).map(operation=>({
    toolId,operation,unitPrice:outputKind(toolId,operation)==='image'?'100':'0',
    enabled:previous ? (resolveToolPrice(toolId,operation,previous.rules).rule?.enabled ?? false) : true,
  })));
  await c.query("INSERT INTO prices VALUES($1,'published',$2,now(),now())",[priceId,JSON.stringify(rules)]);

  const oldPackages=await c.query(`UPDATE packages SET status='archived' WHERE status='published'
    AND (name,amount_fen,credit_units,description) IN (
    ('轻量积分包',10000,10000,'100积分，一次性充值'),('创作积分包',50000,55000,'550积分，一次性充值')) RETURNING id`);
  const packageIds=[];
  for (const p of firstCatalogPackages) {
    const packageId=id();
    await c.query("INSERT INTO packages VALUES($1,$2,$3,$4,$5,'published',now())",
      [packageId,p.name,`一次购买，到账${p.credits}积分。可分次使用，分析免费，按成功交付的图片计费。`,p.yuan*100,p.credits*100]);
    packageIds.push(packageId);
  }
  const recharge=(await c.query("SELECT id FROM recharge_rules WHERE status='published' ORDER BY published_at DESC LIMIT 1")).rows[0];
  if (!recharge) await c.query("INSERT INTO recharge_rules VALUES($1,'published',1000,1000000,100,100,now(),now())",[id()]);
  const affiliate=(await c.query('SELECT default_rate_bps FROM affiliate_settings WHERE singleton FOR UPDATE')).rows[0];
  await c.query('UPDATE affiliate_settings SET default_rate_bps=1500 WHERE singleton');
  const config={priceId,previousPriceId:previous?.id??null,packageIds,archivedPackageIds:oldPackages.rows.map(r=>r.id),previousRateBps:affiliate.default_rate_bps};
  await c.query('INSERT INTO runtime_settings(key,config) VALUES($1,$2)',[firstCatalogVersion,config]);
  await c.query('INSERT INTO audit(id,permission,resource_id,action,reason) VALUES($1,$2,$3,$4,$5)',
    [id(),'prices.publish',firstCatalogVersion,'commercial-catalog-install','商业化首发套餐、工具定价与默认代理比例']);
  return {applied:true,version:firstCatalogVersion};
}

export const commercialVersion='commercial-20261123-ten-credits-v2';

// The release command runs with the API and workers drained. Old ledger entries
// remain immutable; the adjustment records the redenomination of the balance.
export async function installCommercialCatalog(c:DB) {
  await c.query('SELECT pg_advisory_xact_lock(41802311)');
  if ((await c.query('SELECT 1 FROM runtime_settings WHERE key=$1',[commercialVersion])).rowCount)
    return {applied:false,version:commercialVersion};
  await installFirstCatalog(c);
  const current=(await c.query("SELECT id,rules FROM prices WHERE status='published' ORDER BY published_at DESC,id DESC LIMIT 1")).rows[0];
  const rules=TOOL_IDS.flatMap(toolId=>defaultPriceOperations(toolId).map(operation=>({
    toolId,operation,unitPrice:outputKind(toolId,operation)==='image'?'1000':'0',
    enabled:resolveToolPrice(toolId,operation,current.rules).rule?.enabled??false,
  })));
  const priceId=id();
  await c.query("UPDATE prices SET status='archived' WHERE status='published'");
  await c.query("INSERT INTO prices VALUES($1,'published',$2,now(),now())",[priceId,JSON.stringify(rules)]);
  await c.query(`UPDATE prices SET rules=(SELECT jsonb_agg(
    jsonb_set(r,'{unitPrice}',to_jsonb(((r->>'unitPrice')::bigint*10)::text)) ORDER BY n)
    FROM jsonb_array_elements(rules) WITH ORDINALITY AS t(r,n)) WHERE status='draft'`);

  const packages=(await c.query("SELECT * FROM packages WHERE status IN ('published','draft') FOR UPDATE")).rows;
  for(const p of packages){
    const credits=BigInt(p.credit_units)*10n;
    const description=p.description.startsWith(`一次购买，到账${BigInt(p.credit_units)/100n}积分。`)
      ? '一次购买，可分次使用。分析免费，每张成功交付的图片消耗 10 积分。' : p.description;
    if(p.status==='draft'){
      await c.query('UPDATE packages SET credit_units=$2,description=$3 WHERE id=$1',[p.id,credits.toString(),description]);
    }else{
      await c.query("UPDATE packages SET status='archived' WHERE id=$1",[p.id]);
      await c.query(`INSERT INTO packages(id,name,description,amount_fen,credit_units,status,original_amount_fen)
        VALUES($1,$2,$3,$4,$5,'published',$6)`,[id(),p.name,description,p.amount_fen,credits.toString(),p.original_amount_fen]);
    }
  }
  const recharge=(await c.query("SELECT * FROM recharge_rules WHERE status='published' ORDER BY published_at DESC,id DESC LIMIT 1")).rows[0];
  await c.query("UPDATE recharge_rules SET status='archived' WHERE status='published'");
  await c.query("UPDATE recharge_rules SET credit_units_per_yuan=credit_units_per_yuan*10 WHERE status='draft'");
  await c.query(`INSERT INTO recharge_rules(id,status,min_amount_fen,max_amount_fen,credit_units_per_yuan,step_fen,published_at)
    VALUES($1,'published',$2,$3,$4,100,now())`,[id(),recharge.min_amount_fen,recharge.max_amount_fen,(BigInt(recharge.credit_units_per_yuan)*10n).toString()]);

  // Stale unaccepted quotes must be shown again. Accepted open jobs carry the
  // same purchasing power on their item, quote and wallet when resumed.
  await c.query('UPDATE quotes SET expires_at=now() WHERE consumed_job_id IS NULL AND expires_at>now()');
  const openJobs="SELECT id FROM jobs WHERE status NOT IN ('succeeded','failed','partial','cancelled')";
  await c.query(`UPDATE quotes SET maximum_units=maximum_units*10,items=(SELECT jsonb_agg(
    jsonb_set(i,'{units}',to_jsonb(((i->>'units')::bigint*10)::text)) ORDER BY n)
    FROM jsonb_array_elements(items) WITH ORDINALITY AS t(i,n)) WHERE consumed_job_id IN (${openJobs})`);
  await c.query(`UPDATE job_items SET quoted_units=quoted_units*10,settled_units=settled_units*10,
    released_units=released_units*10 WHERE job_id IN (${openJobs})`);
  // A late payment or refund must still credit/recover the equivalent number
  // of pictures. Channel cash, commission and payment evidence are untouched.
  await c.query('UPDATE orders SET credit_units=credit_units*10');
  await c.query('UPDATE refunds SET credit_units=credit_units*10');
  const wallets=await c.query(`WITH adjusted AS (
    UPDATE wallets SET available_units=available_units*10,reserved_units=reserved_units*10,revision=revision+1
    WHERE available_units<>0 OR reserved_units<>0 RETURNING user_id,available_units,reserved_units)
    INSERT INTO ledger(id,user_id,delta_available,delta_reserved,kind,business_key,reason)
    SELECT gen_random_uuid(),user_id,available_units/10*9,reserved_units/10*9,'credit_conversion',$1||':'||user_id,
      '积分单位换算：原 1 积分折合新 10 积分，可用与预占余额同步换算' FROM adjusted`,[commercialVersion]);
  await c.query('INSERT INTO runtime_settings(key,config) VALUES($1,$2)',
    [commercialVersion,{priceId,previousPriceId:current.id,factor:10,convertedWallets:wallets.rowCount}]);
  await c.query(`INSERT INTO audit(id,permission,resource_id,action,reason) VALUES($1,'prices.publish',$2,'commercial-catalog-install',$3)`,
    [id(),commercialVersion,'每张图 10 积分，钱包、未结算权益及充值按同一比例换算']);
  return {applied:true,version:commercialVersion,convertedWallets:wallets.rowCount};
}
