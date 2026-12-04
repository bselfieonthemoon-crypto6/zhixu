import type {TaskSpec} from '@zhixu/contracts';
import type {OriginalImage} from './original-runtime';
import type {WorkflowPart, WorkflowRequest} from './index';
import {revisionFabricRequest} from './revision-fabric';
import {KNIT_SILHOUETTES} from './variant-dedup';

export const DIRECT_REDESIGN_VERSION = 'direct-redesign-v1';

const directions: Record<string, string[]> = {
 color: ['暖中性色', '冷灰蓝色系', '酒红色系', '柔和绿色系', '深棕色系', '低饱和紫色系'],
 elements: ['门襟与扣件', '边缘收口', '口袋细节', '局部纹理', '装饰线条', '局部拼接'],
 silhouette: ['短款比例', '宽松直筒', '轻收腰', '落肩廓形', '中长款比例', '袖型变化'],
 creative: ['日常通勤', '轻运动休闲', '极简都市', '复古学院', '周末度假', '柔和休闲'],
};
const colorVariations = ['浅色', '深色', '中明度', '柔和灰调', '浓郁色调'];
const designVariations = ['简洁基础款', '轻量层次', '线条对比', '精致细节', '轻复古'];

export function redesignLabels(spec: TaskSpec, style?: OriginalImage, fabric?: OriginalImage): string[] {
 const history: {label:string}[] = JSON.parse(String(spec.parameters.history || '[]'));
 const used = new Set(history.map(entry => entry.label));
 if (style || fabric) {
  const source = style ? '参考款式' : '原款版型';
  return [source + (fabric ? ' · 固定面料' : '') + ' ' + String(spec.operation === 'append' ? history.length + 1 : 1).padStart(2,'0')];
 }
 if (spec.toolId === 'knit' && spec.mode === 'silhouette') {
  const fresh = KNIT_SILHOUETTES.filter(label => !used.has(label));
  return fresh.length >= 6 || spec.operation !== 'retry' ? fresh : KNIT_SILHOUETTES;
 }
 const base = directions[spec.mode!]!;
 const variations = spec.mode === 'color' ? colorVariations : designVariations;
 const choices = [...base, ...variations.flatMap(v => base.map(b => b + ' · ' + v))];
 const fresh = choices.filter(label => !used.has(label));
 for (let round = 2; fresh.length < 6; round++) {
  for (const label of base) {
   const next = label + ' · 延伸 ' + round;
   if (!used.has(next)) fresh.push(next);
  }
 }
 return fresh;
}

export function directRedesignRequest(spec: TaskSpec, label: string, source: OriginalImage, style?: OriginalImage, fabric?: OriginalImage, strictSources=false): WorkflowRequest {
 const brief = String(spec.parameters.revisionConstraints || '');
 if (fabric && spec.toolId === 'revision') return revisionFabricRequest(source, style, fabric, brief, strictSources);
 const rules: Record<string,string> = {
  color:'只改变配色，保持原款版型、领袖、门襟、面料纹理和图案的形状位置。选用与母款有明显差异且适合该面料的配色。',
  elements:'在原款上添加一个与面料、结构相容的工艺或装饰细节，保留原来的轮廓、衣长与配色。',
  silhouette:'保留原款配色与面料肌理，按设计方向调整衣长、肩袖、领型或廓形。',
  creative:'从母款延伸出一件适合销售和实际穿着的新款，在结构与细节上做可辨认的变化。用户指定了风格或只允许局部改动时，严格按其要求设计。',
 };
 const parts:WorkflowPart[] = [];
 const add = (text:string) => parts.push({text});
 const attach = (input:OriginalImage) => parts.push({image:{mime:input.mimeType,bytes:Buffer.from(input.data,'base64')}});
 add('以图1的服装为母款，直接输出单款服装效果图，材质清晰，画面中不添加文字。');
 attach(source);
 if (style || fabric) {
  add(style ? '按款式参考图调整廓形、比例、领袖与门襟。' : '保留母款版型、领袖、衣长、门襟与整件衣服的比例。');
  if (style) {add('款式参考图只提供版型和结构，忽略参考图的颜色和面料。'); attach(style);}
  if (fabric) {add('材质参考图只提供纱线质感、针法、织纹尺度、厚度和垂感，保留母款配色。'); attach(fabric);}
  else add('保留母款配色与面料肌理。');
 } else {
  const direction=spec.mode==='creative'&&spec.parameters.creativePrompt&&strictSources
   ? '本张探索方向可用于补足用户未指定的细节：'
   : '本张探索方向：';
  add(rules[spec.mode!] + ' '+ direction + label + '。在用户明确要求允许的范围内使用这一方向。');
 }
 if (spec.toolId === 'knit') add('按针织成衣处理，针路、罗纹、收放针、领口袖口与接缝符合衣片结构。');
 if (spec.mode === 'creative' && spec.parameters.creativePrompt) add('用户的改款要求优先：' + spec.parameters.creativePrompt);
 if (brief) {
  const role=strictSources
   ? '工艺与保留要求只补充本模式允许调整的细节，不能扩大改动范围或覆盖图像已指定的版型与材质来源：'
   : '工艺与保留要求：';
  add(role + brief);
 }
 return {parts, prompt:parts.flatMap(p=>'text' in p?[p.text]:[]).join('\n'),images:parts.flatMap(p=>'image' in p?[p.image]:[]),generationConfig:{responseModalities:['TEXT','IMAGE']}};
}
