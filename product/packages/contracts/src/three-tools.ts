import {z} from 'zod';
import type {TaskSpec} from './index';
export const THREE_TOOLS_VERSION='three-tools-20261027.1';
export const GARMENT_SKETCH_WORKFLOW='garment-v1';
const fusionStrength=z.enum(['轻度借鉴','自然融合','尽量还原']).optional();
const fusionSource=z.enum(['参考图','手绘稿','自定义']).optional();
const fusionDetail=z.string().trim().max(4000).optional();
const measurement=z.union([z.number(),z.string().max(24)]).refine(v=>Number.isFinite(Number(v))&&Number(v)>0&&Number(v)<=500,'尺寸须大于 0 且不超过 500 cm').optional();
export const GarmentSketchParametersSchema=z.object({
 sketchWorkflow:z.literal(GARMENT_SKETCH_WORKFLOW),
 creativePrompt:z.string().trim().max(4000,'创作描述最多 4000 字').optional(),
 garmentColor:z.string().trim().regex(/^[^#\r\n]{1,64}\s+#[a-fA-F0-9]{6}$/u,'请选择带有名称与六位色值的服装颜色').optional(),
 sketchView:z.enum(['半幅前片 · 对称补全','完整设计 · 按原稿','自动判断']).optional(),
 referenceSubject:z.enum(['只取上装','只取下装','只取裙装','面料特写','匹配手绘品类']).optional(),
 materialSource:fusionSource, patternSource:z.enum(['参考图','手绘稿','无花纹','自定义']).optional(), colorSource:fusionSource,
 materialStrength:fusionStrength, patternStrength:fusionStrength, colorStrength:fusionStrength,
 materialDetail:fusionDetail, patternDetail:fusionDetail, colorDetail:fusionDetail,
 patternScale:z.enum(['原始尺度','缩小花纹','放大花纹']).optional(),
 garmentLength:measurement, garmentChest:measurement, garmentShoulder:measurement, garmentWaist:measurement, garmentSleeve:measurement, garmentHem:measurement,
 presentation:z.enum(['白底成衣 · 正面','模特上身 · 正面']).optional(),
 analyzeStructure:z.boolean().optional(),
 confirmedAnalysis:z.string().max(30000).optional(),
 sketchCrop:z.string().optional(),
 referenceCrop:z.string().optional(),
}).strict();
export const SWATCH_EXPLORATION_MODES=['多样探索','粗细对照'] as const;
export const SWATCH_DENSITIES=['紧密','适中','疏松'] as const;
export const SWATCH_STRAND_COUNTS=['1','2','3'] as const;
export const SWATCH_STRIPE_STEPS=['2','4','6','8','12'] as const;
const text=z.string().trim().min(1).max(1000);
const box=z.tuple([z.number().int().min(0).max(1000),z.number().int().min(0).max(1000),z.number().int().min(0).max(1000),z.number().int().min(0).max(1000)]).refine(b=>b[2]-b[0]>=40&&b[3]-b[1]>=40);
export const SketchAnalysisSchema=z.object({sketch:z.object({category:text,view:text,neckline:text,sleeves:text,frontOpening:text,hem:text,length:text,box_2d:box}).strict(),reference:z.object({garment:text,material:text,pattern:text,patternDirection:text,patternSpacing:text,primaryColor:text,secondaryColor:text,box_2d:box}).strict()}).strict();
const rect=z.object({x:z.number().min(0).max(1),y:z.number().min(0).max(1),width:z.number().positive().max(1),height:z.number().positive().max(1)}).strict().refine(r=>r.x+r.width<=1.000001&&r.y+r.height<=1.000001);
export const SketchBindingSchema=z.object({promptPolicy:z.literal('original-page-prompts-v1'),inputs:z.array(z.object({role:z.enum(['sketch','reference']),inputId:z.string().min(1).max(100),sha256:z.string().regex(/^[a-f0-9]{64}$/)}).strict()).length(2),sketchCrop:rect.nullable(),referenceCrop:rect.nullable(),sketchView:z.string().max(100),referenceSubject:z.string().max(100)}).strict();
export const ConfirmedSketchAnalysisSchema=z.object({version:z.literal('sketch-confirmation-v2'),binding:SketchBindingSchema,analysis:SketchAnalysisSchema}).strict();
export type SketchAnalysis=z.infer<typeof SketchAnalysisSchema>;
export type ConfirmedSketchAnalysis=z.infer<typeof ConfirmedSketchAnalysisSchema>;
function selectedCrop(value:unknown){if(!value)return null;const r=typeof value==='string'?JSON.parse(value):value;return {x:r.x,y:r.y,width:r.width??r.w,height:r.height??r.h};}
export function buildSketchAnalysisBinding(spec:Pick<TaskSpec,'inputs'|'parameters'>):z.infer<typeof SketchBindingSchema>{return SketchBindingSchema.parse({promptPolicy:'original-page-prompts-v1',inputs:['sketch','reference'].map(role=>{const input=spec.inputs.find(i=>i.role===role);if(!input)throw new Error('缺少手绘稿或参考图');return {role,inputId:input.inputId,sha256:input.sha256};}),sketchCrop:selectedCrop(spec.parameters.sketchCrop),referenceCrop:selectedCrop(spec.parameters.referenceCrop),sketchView:String(spec.parameters.sketchView??'半幅前片 · 对称补全'),referenceSubject:String(spec.parameters.referenceSubject??'只取上装')});}
export function createConfirmedSketchAnalysis(spec:Pick<TaskSpec,'inputs'|'parameters'>,analysis:unknown):ConfirmedSketchAnalysis{return ConfirmedSketchAnalysisSchema.parse({version:'sketch-confirmation-v2',binding:buildSketchAnalysisBinding(spec),analysis});}
export function verifyConfirmedSketchAnalysis(spec:Pick<TaskSpec,'inputs'|'parameters'>,value:unknown):ConfirmedSketchAnalysis {const parsed=ConfirmedSketchAnalysisSchema.parse(typeof value==='string'?JSON.parse(value):value);if(JSON.stringify(parsed.binding)!==JSON.stringify(buildSketchAnalysisBinding(spec)))throw new Error('识别确认已过期，请针对当前图片、裁剪和主体重新确认');return parsed;}
