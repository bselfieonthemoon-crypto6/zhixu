import {z} from 'zod';
import {ApiError,ConfirmedSketchAnalysisSchema,type TaskSpec} from '@zhixu/contracts';

// These schemas describe metadata, never image transports. Unknown nested fields fail closed.
const id=z.string().min(1).max(100).regex(/^[A-Za-z0-9][A-Za-z0-9._:-]*$/);
const text=(max:number)=>z.string().max(max).refine(v=>!/(?:data\s*:|https?:\/\/|[A-Za-z0-9+/]{160,}={0,2})/i.test(v),'metadata text is not an image transport');
const coord=z.number().finite().min(0).max(1),extent=z.number().finite().positive().max(1);
const rect=z.object({x:coord,y:coord,width:extent,height:extent}).strict().refine(r=>r.x+r.width<=1.000001&&r.y+r.height<=1.000001);
const uiRect=z.object({x:coord,y:coord,w:extent,h:extent}).strict().refine(r=>r.x+r.w<=1.000001&&r.y+r.h<=1.000001);
const crop=z.union([z.object({imageId:id.optional(),x:coord,y:coord,width:extent,height:extent}).strict().refine(r=>r.x+r.width<=1.000001&&r.y+r.height<=1.000001),z.object({imageId:id.optional(),x:coord,y:coord,w:extent,h:extent}).strict().refine(r=>r.x+r.w<=1.000001&&r.y+r.h<=1.000001)]);
const view=z.enum(['front','back','side','neck','cuff','hem','fabric','正面','背面','侧面','领口','袖口','下摆','面料']);
const sourceRole=z.enum(['front','back','detail']);
const viewEvidence=z.union([
 z.object({sourceId:sourceRole,box:rect,imageId:id.optional()}).strict(),
 z.object({role:sourceRole,imageId:id,x:coord,y:coord,w:extent,h:extent}).strict().refine(r=>r.x+r.w<=1.000001&&r.y+r.h<=1.000001),
 z.object({role:sourceRole,imageId:id,x:coord,y:coord,width:extent,height:extent}).strict().refine(r=>r.x+r.width<=1.000001&&r.y+r.height<=1.000001)
]);
const recipeEntry=z.object({id,count:z.number().int().min(1).max(3)}).strict();
const planBase=z.object({recipe:z.array(recipeEntry).min(1).max(3),mode:z.enum(['single','held','stripe']),stitch:z.enum(['plain','rib1','rib2','seed','cable']),gauge:z.enum(['coarse','fine']),density:z.enum(['compact','regular','relaxed']),sampleSize:z.union([z.literal(10),z.literal(20),z.literal(30)]),stripeRows:z.union([z.literal(2),z.literal(6)]).optional(),key:text(2000).optional(),id:id.optional(),title:text(32).optional(),rationale:text(160).optional(),itemKey:z.string().regex(/^swatch-[1-6]$/).optional()}).strict();
const plan=planBase.superRefine((p,ctx)=>{if(new Set(p.recipe.map(r=>r.id)).size!==p.recipe.length)ctx.addIssue({code:'custom',message:'duplicate yarn'});if(p.mode==='single'&&p.recipe.length!==1||p.mode!=='single'&&p.recipe.length<2||p.mode==='stripe'&&!p.stripeRows)ctx.addIssue({code:'custom',message:'invalid recipe'});if(p.key){const expected=JSON.stringify([p.recipe.map(x=>[x.id,x.count]).sort((a,b)=>String(a[0]).localeCompare(String(b[0]))),p.mode,p.stitch,p.gauge,p.density,p.mode==='stripe'?p.stripeRows:0,p.sampleSize]);if(p.key!==expected)ctx.addIssue({code:'custom',message:'invalid canonical recipe key'});}});
const material=z.object({id,appearance:text(200)}).strict();
const outfit=z.object({id:id.optional(),title:text(100).optional(),kind:z.literal('look').optional(),category:text(80).optional(),schemeKey:text(800),brief:text(3000).optional(),outfitBrief:text(3000).optional(),sequence:z.number().int().min(1).max(1_000_000),imageId:id.optional(),presentation:z.enum(['白底成衣','模特上身']).optional(),summary:text(1000).optional(),imageKey:z.string().regex(/^(?:sha256:[a-f0-9]{64}|hash128:[a-f0-9]+:\d+)$/).optional(),label:text(100).optional()}).strict();
const outfitTask=outfit.pick({id:true,title:true,kind:true,category:true,schemeKey:true,brief:true,outfitBrief:true,sequence:true}).required({id:true,title:true,kind:true,category:true,schemeKey:true,brief:true,sequence:true});
const revision=z.object({label:text(200),id:id.optional()}).strict();
const replacements=z.array(z.object({id:id.optional(),sourceColor:z.string().regex(/^#[a-f0-9]{6}$/i),targetColor:z.string().regex(/^#[a-f0-9]{6}$/i),label:text(100).optional()}).strict()).max(24);
const schemas:Record<string,z.ZodTypeAny>={detailReferences:z.array(z.object({imageId:id,part:text(100).refine(v=>v.trim().length>0)}).strict()).max(6),replacements,manualRules:replacements,usedSuggestions:z.array(text(100)).max(120),yarnSpecs:z.record(id,z.union([text(1000),z.object({spec:text(1000),color:text(100).optional()}).strict()])).refine(v=>Object.keys(v).length<=6),materials:z.array(material).max(6),plans:z.union([z.record(z.string().regex(/^swatch-[1-6]$/),plan),z.array(z.union([plan,z.object({itemKey:z.string().regex(/^swatch-[1-6]$/),plan}).strict()])).max(6)]),sketchCrop:crop,referenceCrop:crop,swatchCrop:z.union([rect,uiRect]),viewRegions:z.partialRecord(view,viewEvidence)};
export function validateParameterMetadata(spec:TaskSpec,v2=false):void{
 const p=spec.parameters;
 // UI evidence markers are not consumed by any server builder and have no place in persisted plans.
 for(const key of ['analysis','historyLabels','twoToneOverride','viewEvidence','sketchAnalysisConfirmed','batchKey','suggestionsVersion','suggestions'])delete p[key];
 const v2Plan=planBase.extend({stripeRows:z.union([z.literal(2),z.literal(4),z.literal(6),z.literal(8),z.literal(12)]).optional()}).superRefine((p,ctx)=>{if(new Set(p.recipe.map(r=>r.id)).size!==p.recipe.length||p.mode==='single'&&(p.recipe.length!==1||p.recipe[0].count!==1)||p.mode==='held'&&p.recipe.length===1&&p.recipe[0].count<2||p.mode==='stripe'&&(p.recipe.length!==2||!p.stripeRows))ctx.addIssue({code:'custom',message:'invalid recipe'});if(p.key){const expected=JSON.stringify([p.recipe.map(x=>[x.id,x.count]).sort((a,b)=>String(a[0]).localeCompare(String(b[0]))),p.mode,p.stitch,p.gauge,p.density,p.mode==='stripe'?p.stripeRows:0,p.sampleSize]);if(p.key!==expected)ctx.addIssue({code:'custom',message:'invalid canonical recipe key'});}});
 const selected:Record<string,z.ZodTypeAny>={...schemas,...(v2?{confirmedAnalysis:ConfirmedSketchAnalysisSchema}: {})};
 if(v2&&spec.toolId==='swatch')selected.plans=z.union([z.record(z.string().regex(/^swatch-[1-6]$/),v2Plan),z.array(z.union([v2Plan,z.object({itemKey:z.string().regex(/^swatch-[1-6]$/),plan:v2Plan}).strict()])).max(6)]);
 if(spec.toolId==='swatch')selected.history=z.array(v2?v2Plan:plan).max(120);
 else if(spec.toolId==='outfit')selected.history=z.array(outfit).max(120);
 if(spec.toolId==='outfit'){selected.acceptedHistory=z.array(outfit).max(120);selected.retryOriginalHistory=z.array(outfit).max(120);selected.retryPlans=z.record(z.string().regex(/^outfit-[1-4]$/),outfitTask).refine(value=>Object.keys(value).length<=4);}
 else if(['revision','knit'].includes(spec.toolId))selected.history=z.array(revision).max(120);
 for(const [key,schema]of Object.entries(selected)){
  const value=p[key];if(value===undefined)continue;if(value===''){delete p[key];continue;}
  if(typeof value!=='string')throw new ApiError('INVALID_PARAMETERS',`${key}必须使用结构化元数据`,400);
  let parsed:unknown;try{parsed=JSON.parse(value);}catch{throw new ApiError('INVALID_PARAMETERS',`${key}格式无效`,400);}
  const result=schema.safeParse(parsed);if(!result.success)throw new ApiError('INVALID_PARAMETERS',`${key}包含无效或未支持的元数据字段`,400);
  p[key]=JSON.stringify(result.data);
 }
 for(const key of ['baseImageId','parentResultId','originalBaseId','uncroppedSwatchId','selectedFamilyId','selectedFamilyColorId','smartCategory','smartThemeId','recolorFamilyId'])if(p[key]!==undefined&&p[key]!==''&&!id.safeParse(p[key]).success)throw new ApiError('INVALID_PARAMETERS','素材编号无效',400);
 for(const key of ['deepTone','lightTone'])if(p[key]!==undefined&&!/^#[a-f0-9]{6}$/i.test(String(p[key])))throw new ApiError('INVALID_PARAMETERS','目标颜色无效',400);
 if(p.recolorColorId!==undefined&&!id.safeParse(p.recolorColorId).success&&!/^#[a-f0-9]{6}$/i.test(String(p.recolorColorId)))throw new ApiError('INVALID_PARAMETERS','颜色编号无效',400);
 if(p.baseVersion!==undefined&&(!Number.isInteger(Number(p.baseVersion))||Number(p.baseVersion)<0||Number(p.baseVersion)>10000))throw new ApiError('INVALID_PARAMETERS','版本编号无效',400);
 if(JSON.stringify(p).length>64000)throw new ApiError('INVALID_PARAMETERS','元数据总量过大',400);
}
