import {ApiError} from '@zhixu/contracts';

// Compare labels, not their display text; NFKC unifies full-width forms.
export const variantKey=(label:string)=>label.normalize('NFKC').toLocaleLowerCase().replace(/[\s\p{P}\p{S}]+/gu,'');
export const KNIT_SILHOUETTES=['经典圆领套头衫','罗纹排扣开衫','高领套头毛衣','宽松V领针织衫','半拉链立领跳线','无袖针织背心','修身半高领衫','前开襟长款开衫','蝙蝠袖廓形开衫','粗针麻花套头衫','POLO领针织套头衫','针织开衫','圆领短袖针织衫','V领短袖针织衫','POLO领短袖针织衫','圆领落肩套头衫','圆领插肩袖套头衫','圆领短款套头衫','圆领中长款套头衫','圆领排扣开衫','V领短款开衫','立领全拉链开衫','V领套头针织背心','V领排扣针织马甲'];
export function remainingKnit(labels:string[]){const used=new Set(labels.map(variantKey));return KNIT_SILHOUETTES.filter(x=>!used.has(variantKey(x)));}
export function uniqueVariants(values:unknown,labels:string[]){const used=new Set(labels.map(variantKey));const result:string[]=[];if(Array.isArray(values))for(const value of values){if(typeof value!=='string')continue;const key=variantKey(value);if(key&&!used.has(key)){used.add(key);result.push(value.trim());}}return result;}
export function variantShortage(count:number){return new ApiError('VARIANT_DEDUP_INSUFFICIENT',`仅得到 ${count} 个不重复方案，需要 6 个；请调整设计方向后重试`,400);}
