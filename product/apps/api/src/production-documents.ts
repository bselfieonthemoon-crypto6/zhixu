import {z} from 'zod';
import {createHmac,randomBytes} from 'node:crypto';
import {buildProduction,buildOrder,CATEGORIES,FITS,SLEEVES,LENGTHS,SIZE_CHARTS,initialProductionState,prepareOrderDraft,productionKey,validateProduction} from '@zhixu/contracts/production';
import {fail,hash} from './security.js';

const text=z.string().max(2000);
const field=z.union([text,z.number().finite()]);
const row=z.object({key:text,color:text,size:text,qty:field,price:field}).strict();
const fields=z.object({
 code:text,name:text,chartId:text,sizes:text,category:text,fit:text,sleeve:text,length:text,
 referenceHeight:field,bustEase:field,waistEase:field,hipEase:field,shoulderEase:field,
 colors:text,material:text,craft:text,notes:text,customer:text,contact:text
}).strict();
const dimension=z.object({key:z.string().max(80),tolerance:field.optional(),minus:field.optional(),plus:field.optional(),label:z.string().trim().min(1).max(80).optional(),method:z.string().trim().min(1).max(300).optional(),values:z.record(z.string(),field)}).strict();
const document=z.object({
 details:z.array(z.object({id:z.guid(),sha256:z.string().regex(/^[a-f0-9]{64}$/),note:z.string().max(2000)}).strict()).max(30).optional(),
 version:z.literal(2).optional(),reviewToken:z.string().length(64).optional(),sheetDate:z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
 action:z.enum(['sheet','confirm','order']),
 image:z.guid(),back:z.guid().optional(),fields,
 binding:z.string().length(64).optional(),sheetId:z.string().max(80).optional(),
 dimensions:z.array(dimension).max(30).optional(),
 confirmed:z.boolean().optional(),
 order:z.object({contextKey:text,number:text,supplier:text,deadline:text,notes:text,rows:z.array(row).max(400)}).strict().optional()
}).strict();
function enumId(map:Record<string,string>,value:string) {
 const key=Object.keys(map).find(k=>map[k]===value);
 if(!key)throw Error('款式参数无效');
 return key;
}
const reviewSecret=process.env.SECRET_MASTER_KEY || randomBytes(32).toString('base64');
function measurement(value:unknown,label:string,allowZero=false) {
 const s=String(value??'').trim();
 if(!/^(?:\d+(?:\.\d+)?|\.\d+)$/.test(s)||!Number.isFinite(Number(s))||(!allowZero && Number(s)<=0))throw Error('请填写'+label+(allowZero?'（零或正数）':'（大于零）'));
 return s;
}
function reviewDimensions(sheet:any,edits:z.infer<typeof dimension>[],version?:2){
 const byKey=new Map(edits.map(d=>[d.key,d]));
 if(byKey.size!==edits.length)throw Error('量度部位编号重复');
 const rows=sheet.dimensions;
 for(const edit of edits)if(!rows.some((d:any)=>d.key===edit.key)){
   if(!version||!/^custom-[a-zA-Z0-9_-]{1,65}$/.test(edit.key)||!edit.label||!edit.method)throw Error('请填写新增部位的名称与量法');
   rows.push({key:edit.key,label:edit.label,method:edit.method,values:{},origin:'版师自定义',bodyKey:null,custom:true});
 }
 for(const d of rows){
  const e=byKey.get(d.key);if(!e)throw Error('成衣尺寸不完整');
  const previous=JSON.stringify(d.values);
  for(const s of sheet.sizeRows)d.values[s.size]=measurement(e.values[s.size],d.label+' '+s.size+' 目标尺寸');
  if(version){
   d.minus=measurement(e.minus??e.tolerance,d.label+' 负公差',true);
   d.plus=measurement(e.plus??e.tolerance,d.label+' 正公差',true);
   d.tolerance=d.plus;
   if(e.method)d.method=e.method;
   if(!d.custom && previous!==JSON.stringify(d.values))d.origin='已人工修订建议值';
  }else d.tolerance=measurement(e.tolerance,d.label+' 允差',true);
 }
 validateProduction(sheet);
}
export function calculateDocument(raw:unknown,owner='local-calculation'){
 const b=document.parse(raw), f=b.fields;
 const base=initialProductionState().form;
 const chart=SIZE_CHARTS.find((v:any)=>v.label===f.chartId);
 if(!chart)throw Error('请选择有效尺码系列');
 const form={...base,...Object.fromEntries(['code','name','colors','material','craft','notes','customer','contact'].map(k=>[k,f[k as keyof typeof f]])),
  chartId:chart.id,sizes:f.sizes.split(/[,，、\s]+/).filter(Boolean),image:b.image,back:b.back??'',
  category:enumId(CATEGORIES,f.category),fit:enumId(FITS,f.fit),sleeve:enumId(SLEEVES,f.sleeve),length:enumId(LENGTHS,f.length),
  referenceHeight:f.referenceHeight,ease:{bust:f.bustEase,waist:f.waistEase,hip:f.hipEase,shoulder:f.shoulderEase}};
 const legacyBinding=hash(JSON.stringify(form));
 const binding=b.version?hash(JSON.stringify([form,b.details??[]])):legacyBinding,sheet=buildProduction(form);
 if(b.action!=='sheet'){
  if((binding!==b.binding && !(b.action==='confirm' && b.binding===legacyBinding))||!b.sheetId||!b.dimensions)throw Error('款式或尺码已变化，请重新生成生产单');
  sheet.id=b.sheetId;
  if(b.sheetDate)sheet.date=b.sheetDate;
  reviewDimensions(sheet,b.dimensions,b.version);
 } else if(b.version){
  // Each buyer specifies a tolerance for each point of measure.
  for(const d of sheet.dimensions){d.minus='';d.plus='';d.tolerance='';}
 }
 const token=createHmac('sha256',reviewSecret).update(JSON.stringify([owner,binding,sheet.id,sheet.date,sheet.dimensions])).digest('hex');
 if(b.action==='order'&&b.version&&b.reviewToken!==token)throw Error('当前尺寸、量法或公差有变化，请重新人工核对');
 const draft=prepareOrderDraft(sheet,b.order??{});
 if(draft.rows.length>400)throw Error('颜色和尺码组合超过400项，请分单');
 if(b.action==='order' && b.version){
  if(!b.order || b.order.rows.length!==draft.rows.length)throw Error('色码明细已变化，请重新核对各色各码数量');
  const unique=new Set(b.order.rows.map(r=>r.key));
  if(unique.size!==draft.rows.length || !draft.rows.every((entry:any)=>b.order!.rows.some(r=>r.key===entry.key && r.size===entry.size && r.color===entry.color)))throw Error('色码明细重复或错配，请重新核对');
  for(const r of b.order.rows)if(String(r.qty).trim()!==''&&!/^\d+$/.test(String(r.qty)))throw Error('数量必须填写非负整数');
  const date=b.order.deadline.trim();if(date&&(!/^\d{4}-\d{2}-\d{2}$/.test(date)||!Number.isFinite(Date.parse(date))||new Date(date).toISOString().slice(0,10)!==date))throw Error('交期请填写有效的 YYYY-MM-DD 日期');
 }
 const view={...(b.version?{version:2}:{}),id:sheet.id,date:sheet.date,chart:sheet.chartLabel,source:sheet.chartSource,sizes:sheet.sizeRows.map((r:any)=>r.size),dimensions:sheet.dimensions};
 if(b.action!=='order')return {binding,order:undefined,...(b.version&&b.action==='confirm'?{reviewToken:token}:{}),sheet:view,orderDraft:draft};
 if(!b.confirmed)throw Error('请先确认当前成衣尺寸');
 const order=buildOrder(sheet,productionKey(sheet),form,draft);
 return {binding,...(b.version?{reviewToken:token}:{}),sheet:view,orderDraft:draft,order:{id:order.id,date:order.date,sheetId:sheet.id,status:order.status,rows:order.rows,supplier:order.supplier,deadline:order.deadline,notes:order.notes,quantity:order.quantity,amountCents:order.amountCents}};
}
export function registerProductionDocuments(route:any,user:any){
 route('POST','/production/documents',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id;reply.header('Cache-Control','private, no-store');
  try{return calculateDocument(req.body,owner);}catch(e){if(e instanceof z.ZodError)throw e;return fail('INVALID_DOCUMENT',400,e instanceof Error?e.message:'生产单参数无效');}
 });
}
