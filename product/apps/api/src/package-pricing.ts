import {z} from 'zod';
import type {DB} from '@zhixu/db';
import {audit,fail,id,idem} from './security.js';

// Abort the cross-field integer comparison when a price failed format validation.
const fen=z.string().regex(/^[1-9]\d{0,10}$/,{abort:true});
const priceFields=z.object({amountFen:fen,originalAmountFen:fen.nullish()}).strict();
const validDiscount=(v:{amountFen:string;originalAmountFen?:string|null})=>
  !v.originalAmountFen || BigInt(v.amountFen)<BigInt(v.originalAmountFen);
const discountError={message:'折扣价应低于原价',path:['originalAmountFen']};
export const packagePriceChange=priceFields.refine(validDiscount,discountError);
export const packageDraft=priceFields.extend({
  name:z.string().min(1).max(100),description:z.string().max(1000),creditUnits:z.string().regex(/^[1-9]\d{0,11}$/),
}).refine(validDiscount,discountError);

export function packageView(p:any){
  return {id:p.id,name:p.name,description:p.description,amountFen:p.amount_fen,
    ...(p.original_amount_fen?{originalAmountFen:p.original_amount_fen}:{}),creditUnits:p.credit_units,status:p.status};
}

export async function replacePackagePrice(c:DB,actor:string,previousId:string,price:z.infer<typeof packagePriceChange>,key:string|undefined){
  const nextId=id();
  const replay=await idem(c,actor,'package-price',key??previousId,{previousId,...price},nextId);
  if(replay)return packageView((await c.query('SELECT * FROM packages WHERE id=$1',[replay])).rows[0]);
  const old=(await c.query("UPDATE packages SET status='archived' WHERE id=$1 AND status='published' RETURNING *",[previousId])).rows[0];
  if(!old)fail('PACKAGE_VERSION_CHANGED',409,'套餐版本已变化，请刷新后再修改');
  const next=await c.query(`INSERT INTO packages(id,name,description,amount_fen,credit_units,status,original_amount_fen)
    VALUES($1,$2,$3,$4,$5,'published',$6) RETURNING *`,
    [nextId,old.name,old.description,price.amountFen,old.credit_units,price.originalAmountFen??null]);
  await audit(c,actor,'prices.publish',nextId,'package-price-change',
    `上版 ${previousId}，实售价（分）${old.amount_fen} → ${price.amountFen}，标示原价（分）${price.originalAmountFen??'无折扣'}`);
  return packageView(next.rows[0]);
}
