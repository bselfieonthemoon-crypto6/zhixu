import {generatedPatch} from './original-runtime';
import vm from 'node:vm';
import sharp from 'sharp';
import {ApiError,SWATCH_DENSITIES,SWATCH_STRAND_COUNTS,SWATCH_STRIPE_STEPS,SWATCH_EXPLORATION_MODES,type TaskSpec} from '@zhixu/contracts';
import {crop,originalImage,dataImage,type OriginalImage} from './original-runtime';
const split=(v:unknown)=>String(v??'').split(/[,，]/).map(x=>x.trim()).filter(Boolean);
const bad=(s:string):never=>{throw new ApiError('INVALID_PARAMETERS',s,400)};
export function swatchSettings(p:TaskSpec['parameters']){const densities=split(p.densities??SWATCH_DENSITIES.join(',')),counts=split(p.strandCounts??'1,2,3'),steps=split(p.stripeSteps??'2,4,6,8,12'),explorationMode=p.explorationMode??'多样探索';if(!SWATCH_EXPLORATION_MODES.includes(explorationMode as any)||!densities.length||densities.some(x=>!SWATCH_DENSITIES.includes(x as any))||!counts.length||counts.some(x=>!SWATCH_STRAND_COUNTS.includes(x as any))||!steps.length||steps.some(x=>!SWATCH_STRIPE_STEPS.includes(x as any)))bad('请选择有效的小样探索范围');if(explorationMode==='粗细对照'&&p.gauge!=='自动探索'&&p.gauge!=='auto')bad('粗细对照需要同时选择粗针和细针');return {densities:densities.map(x=>({紧密:'compact',适中:'regular',疏松:'relaxed'}[x]!)),counts:counts.map(Number),steps:steps.map(Number),explorationMode};}
export function expandedSwatchPool(o:any,yarns:any[],settings:any,history:any[]=[]){const extra=swatchSettings(settings),recipes:any[]=[];
 // Extend the original pool's recipes, retaining its stitch/gauge/size and canonical semantics.
 const originals=o.poolFor(yarns,{...settings,stitches:[settings.stitches[0]],gauge:'coarse'});
 const seenRecipes=new Set<string>();for(const p of originals){const {recipe,mode,stripeRows}=p;if(recipe.some((r:any)=>!extra.counts.includes(r.count)))continue;if(mode==='stripe')continue;const k=JSON.stringify([recipe,mode]);if(!seenRecipes.has(k)){seenRecipes.add(k);recipes.push({recipe,mode,...(stripeRows?{stripeRows}:{})});}}
 for(const y of yarns)for(const count of extra.counts){const mode=count===1?'single':'held';if(settings.mix==='combined')continue;recipes.push({recipe:[{id:y.id,count}],mode});}
 // A count is the number of ends of each yarn, including two different
 // yarns held 2+2. Retain all original eligible recipes for saved batches.
 if (settings.mix !== 'single') {
  for (const [index, first] of yarns.entries()) {
   for (const second of yarns.slice(index + 1)) {
    for (const firstCount of extra.counts) {
     for (const secondCount of extra.counts) {
      recipes.push({
       mode: 'held',
       recipe: [{id: first.id, count: firstCount}, {id: second.id, count: secondCount}],
      });
     }
    }
   }
  }
 }
 if(settings.mix!=='single'&&extra.counts.includes(1))for(let a=0;a<yarns.length;a++)for(let b=a+1;b<yarns.length;b++)for(const stripeRows of extra.steps)recipes.push({recipe:[{id:yarns[a].id,count:1},{id:yarns[b].id,count:1}],mode:'stripe',stripeRows});
 const excluded=new Set(history.map(p=>o.canonical(p))),used=new Set<string>(),pool:any[]=[];
 for(const r of recipes)for(const stitch of settings.stitches)for(const density of extra.densities)for(const gauge of settings.gauge==='auto'?['coarse','fine']:[settings.gauge]){const p={...r,stitch,gauge,density,sampleSize:Number(settings.sampleSize)};const key=o.canonical(p);if(!used.has(key)&&!excluded.has(key)){used.add(key);pool.push({...p,key});}}
 return pool;
}
// Selection is separate from eligibility: retries validate against every permitted recipe.
export function chooseSwatchCandidates(o:any,pool:any[],settings:any){
 if(swatchSettings(settings).explorationMode!=='粗细对照')return pool;
 const pairs=new Map<string,any[]>();for(const p of pool){const key=o.canonical({...p,gauge:'coarse'});const a=pairs.get(key)||[];a.push(p);pairs.set(key,a);}
 const remaining=[...pairs.values()].filter(a=>new Set(a.map(p=>p.gauge)).size===2),chosen:any[][]=[];
 const stitches=new Set<string>(),recipes=new Set<string>(),densities=new Set<string>();
 for(let i=0;i<3&&remaining.length;i++){
  let best=0,bestScore=-1;
  for(let j=0;j<remaining.length;j++){const p=remaining[j][0],recipe=JSON.stringify([p.recipe,p.mode,p.stripeRows||0]);const score=(!stitches.has(p.stitch)?100:0)+(!recipes.has(recipe)?10:0)+(!densities.has(p.density)?1:0);if(score>bestScore){bestScore=score;best=j;}}
  const [pair]=remaining.splice(best,1),p=pair[0];chosen.push(pair);stitches.add(p.stitch);recipes.add(JSON.stringify([p.recipe,p.mode,p.stripeRows||0]));densities.add(p.density);
 }
 return chosen.flat();
}
export function installSwatchPool(runtime:any,pool:any[]){runtime.context.__threeToolsPool=pool;new vm.Script('poolFor=()=>__threeToolsPool').runInContext(runtime.context);}
/** Match the original upload preview: max edge 2048, white flattened JPEG at quality 94. */
export async function sketchUploadImage(input:OriginalImage){
 const bytes=await sharp(Buffer.from(input.data,'base64')).rotate().resize({width:2048,height:2048,fit:'inside',withoutEnlargement:true}).flatten({background:'#ffffff'}).jpeg({quality:94}).toBuffer();
 return originalImage(bytes,'image/jpeg',input.id);
}
export async function prepareSketchImage(original:OriginalImage,cropValue?:TaskSpec['parameters'][string]){
 const input=await sketchUploadImage(original);
 if(!cropValue)return input;
 const r=JSON.parse(String(cropValue)),width=r.width??r.w,height=r.height??r.h;
 if(r.imageId&&r.imageId!==input.id)bad('裁剪依据与当前输入不一致');
 if(r.x===0&&r.y===0&&width===1&&height===1)return input;
 return sketchUploadImage(await crop(input,{x:r.x,y:r.y,width,height}));
}
export async function prepareSketchInputs(get:(role:string)=>OriginalImage|undefined,p:TaskSpec['parameters']){
 const sketch=await prepareSketchImage(get('sketch')!,p.sketchCrop);
 const reference=await prepareSketchImage(get('reference')!,p.referenceCrop);
 return {sketch,reference};
}
/** The model box is in the preprocessed preview's 0..1000 coordinates. */
export async function cropSketchAnalysisBox(input:OriginalImage,box:number[]){
 if(box.length!==4||box.some(n=>!Number.isFinite(n)||n<0||n>1000)||box[2]-box[0]<40||box[3]-box[1]<40)bad('服装识别区域无效');
 const [ymin,xmin,ymax,xmax]=box,padding=.012;
 const left=Math.max(0,Math.floor((xmin/1000-padding)*input.width)),top=Math.max(0,Math.floor((ymin/1000-padding)*input.height));
 const right=Math.min(input.width,Math.ceil((xmax/1000+padding)*input.width)),bottom=Math.min(input.height,Math.ceil((ymax/1000+padding)*input.height));
 return originalImage(await sharp(Buffer.from(input.data,'base64')).extract({left,top,width:right-left,height:bottom-top}).flatten({background:'#ffffff'}).jpeg({quality:96}).toBuffer(),'image/jpeg',input.id);
}
export function regionPixels(source:OriginalImage,regions:TaskSpec['regions']) {
 return regions.map((r,index)=>{
  const x0=Math.ceil(r.x*source.width),x1=Math.floor((r.x+r.width)*source.width),y0=Math.ceil(r.y*source.height),y1=Math.floor((r.y+r.height)*source.height);
  if(x1<=x0||y1<=y0)throw new ApiError('REGION_TOO_SMALL',`区域 ${index+1} 太小，未包含完整像素，请放大选框后重试`,400);
  return {x0,x1,y0,y1};
 });
}
export async function localRegionCanvas(source:OriginalImage,regions:TaskSpec['regions']){
 regionPixels(source,regions);
 const minX=Math.min(...regions.map(r=>r.x)),minY=Math.min(...regions.map(r=>r.y)),maxX=Math.max(...regions.map(r=>r.x+r.width)),maxY=Math.max(...regions.map(r=>r.y+r.height));
 const padX=Math.max(.03,(maxX-minX)*.2),padY=Math.max(.03,(maxY-minY)*.2);
 let left=Math.max(0,Math.floor((minX-padX)*source.width)),top=Math.max(0,Math.floor((minY-padY)*source.height)),right=Math.min(source.width,Math.ceil((maxX+padX)*source.width)),bottom=Math.min(source.height,Math.ceil((maxY+padY)*source.height));
 // Add real surrounding context towards a square before resorting to neutral padding.
 const side=Math.max(right-left,bottom-top),wantedWidth=Math.min(source.width,side),wantedHeight=Math.min(source.height,side);
 left=Math.max(0,Math.min(source.width-wantedWidth,Math.floor((left+right-wantedWidth)/2)));top=Math.max(0,Math.min(source.height-wantedHeight,Math.floor((top+bottom-wantedHeight)/2)));right=left+wantedWidth;bottom=top+wantedHeight;
 const rawWidth=right-left,rawHeight=bottom-top,width=Math.max(rawWidth,Math.ceil(rawHeight/4)),height=Math.max(rawHeight,Math.ceil(rawWidth/4));
 const insetLeft=Math.floor((width-rawWidth)/2),insetTop=Math.floor((height-rawHeight)/2);
 let image=sharp(Buffer.from(source.data,'base64')).extract({left,top,width:rawWidth,height:rawHeight});if(width!==rawWidth||height!==rawHeight)image=image.extend({left:insetLeft,right:width-rawWidth-insetLeft,top:insetTop,bottom:height-rawHeight-insetTop,background:'#ffffff'});
 const canvas=await originalImage(await image.png().toBuffer(),'image/png');left-=insetLeft;top-=insetTop;
 return {canvas,left,top,width,height,annotations:regions.map(r=>({id:r.id,text:r.note,region:{x:(r.x*source.width-left)/width,y:(r.y*source.height-top)/height,width:r.width*source.width/width,height:r.height*source.height/height}}))};
}
/** Preserve the entire source at native pixel scale on a centered 3:4 request canvas. */
export async function fullRegionCanvas(source:OriginalImage,regions:TaskSpec['regions']){
 const metadata=await sharp(Buffer.from(source.data,'base64')).metadata();
 const sourceCanvas=metadata.orientation&&metadata.orientation!==1?await originalImage(await sharp(Buffer.from(source.data,'base64')).rotate().png().toBuffer(),'image/png',source.id):source;
 regionPixels(sourceCanvas,regions);
 // Keep source bytes for output compositing; only the provider copy follows the
 // original page's max-2048 white/JPEG-94 upload transport.
 const providerBytes=await sharp(Buffer.from(sourceCanvas.data,'base64')).resize({width:2048,height:2048,fit:'inside',withoutEnlargement:true}).flatten({background:'#ffffff'}).png().toBuffer();
 const providerMeta=await sharp(providerBytes).metadata();
 const providerWidth=providerMeta.width!,providerHeight=providerMeta.height!;
 const padded=await standardSketchCanvas({bytes:providerBytes,mime:'image/png'});
 const encoded=await originalImage(await sharp(padded.image.bytes).jpeg({quality:94}).toBuffer(),'image/jpeg',source.id);
 const preview=`data:image/png;base64,${Buffer.from(padded.image.bytes).toString('base64')}`;
 const canvas={...encoded,preview,url:preview};
 const annotations=regions.map(r=>{
  const mapAxis=(start:number,size:number,offset:number,sourceSize:number,canvasSize:number)=>{
   const originalStart=(offset+start*sourceSize)/canvasSize,originalSize=size*sourceSize/canvasSize;
   // The original page requires at least 1% per axis. Expand only the request crop,
   // never the final ROI: a narrow valid selection must still reach its prompt.
   const mappedSize=Math.max(.01,originalSize),center=originalStart+originalSize/2;
   return {start:Math.max(0,Math.min(1-mappedSize,center-mappedSize/2)),size:mappedSize};
  };
  const x=mapAxis(r.x,r.width,padded.left,providerWidth,padded.width),y=mapAxis(r.y,r.height,padded.top,providerHeight,padded.height);
  return {id:r.id,text:r.note,region:{x:x.start,y:y.start,width:x.size,height:y.size}};
 });
 return {canvas,annotations,...padded,providerWidth,providerHeight,sourceCanvas};
}
/** Map an arbitrary-ratio result conservatively by contain, then copy original ROIs only. */
export async function compositeFullRegion(source:OriginalImage,generated:any,padded:Awaited<ReturnType<typeof fullRegionCanvas>>,regions:TaskSpec['regions']){
 source=padded.sourceCanvas;
 const output=dataImage(generated.url||generated.preview),metadata=await sharp(output.bytes,{limitInputPixels:40_000_000}).metadata();
 if(!metadata.width||!metadata.height)bad('生成图片尺寸无效');
 const aspectMismatch=Math.abs(metadata.width/metadata.height-padded.width/padded.height)>0.002;
 const canvasPixels=await generatedPatch(Buffer.from(padded.canvas.data,'base64'),output.bytes,padded.width,padded.height);
 const sourcePixels=await sharp(Buffer.from(source.data,'base64')).ensureAlpha().raw().toBuffer();
 const content=await sharp(canvasPixels,{raw:{width:padded.width,height:padded.height,channels:4}}).extract({left:padded.left,top:padded.top,width:padded.providerWidth,height:padded.providerHeight}).resize(source.width,source.height).raw().toBuffer();
 for(const {x0,x1,y0,y1} of regionPixels(source,regions))for(let y=y0;y<y1;y++){
  const sourceAt=(y*source.width+x0)*4;
  content.copy(sourcePixels,sourceAt,sourceAt,sourceAt+(x1-x0)*4);
 }
 const bytes=await sharp(sourcePixels,{raw:{width:source.width,height:source.height,channels:4}}).png().toBuffer();
 return {url:`data:image/png;base64,${bytes.toString('base64')}`,mimeType:'image/png',width:source.width,height:source.height,geometryReview:{status:'requires_review',aspectMismatch,outputAspectRatio:`${metadata.width}:${metadata.height}`,mapping:'isotropic-contain-to-padded-canvas',outsidePixelsPreserved:true}};
}
/** Blend inward only. The immutable source is used once even where selections overlap. */
export async function compositeLocal(source:OriginalImage,generated:any,local:Awaited<ReturnType<typeof localRegionCanvas>>,regions:TaskSpec['regions']){
 const pixelRegions=regionPixels(source,regions),image=dataImage(generated.url||generated.preview);
 const patch=await generatedPatch(Buffer.from(local.canvas.data,'base64'),image.bytes,local.width,local.height),base=await sharp(Buffer.from(source.data,'base64')).ensureAlpha().raw().toBuffer();
 // A sparse local matte bounds memory by the context canvas, rather than the full source.
 const matte=new Float32Array(local.width*local.height);
 for(const {x0,x1,y0,y1} of pixelRegions){
  const feather=Math.min(8,Math.floor(Math.min(x1-x0,y1-y0)/16));
  for(let y=y0;y<y1;y++)for(let x=x0;x<x1;x++){
   const distance=Math.min(x0===0?Infinity:x-x0+.5,x1===source.width?Infinity:x1-x-.5,y0===0?Infinity:y-y0+.5,y1===source.height?Infinity:y1-y-.5),t=feather?Math.min(1,distance/feather):1,alpha=t*t*(3-2*t),at=(y-local.top)*local.width+x-local.left;
   matte[at]=Math.max(matte[at],alpha);
  }
 }
 for(let y=0;y<local.height;y++)for(let x=0;x<local.width;x++){
  const weight=matte[y*local.width+x];if(!weight)continue;
  const at=((y+local.top)*source.width+x+local.left)*4,pi=(y*local.width+x)*4;
  const oldAlpha=base[at+3]/255,newAlpha=patch[pi+3]/255,alpha=oldAlpha*(1-weight)+newAlpha*weight;
  for(let c=0;c<3;c++)base[at+c]=alpha?Math.round((base[at+c]*oldAlpha*(1-weight)+patch[pi+c]*newAlpha*weight)/alpha):0;
  base[at+3]=Math.round(alpha*255);
 }
 const bytes=await sharp(base,{raw:{width:source.width,height:source.height,channels:4}}).png().toBuffer();return {url:`data:image/png;base64,${bytes.toString('base64')}`};
}
/** Keep every decoded subject pixel; add only the white margin needed for a standard output ratio. */
export async function standardSketchCanvas(image:{bytes:Uint8Array;mime:string},aspectRatio='3:4'){
 const metadata=await sharp(image.bytes,{limitInputPixels:40_000_000}).metadata();if(!metadata.width||!metadata.height)bad('手绘图片尺寸无效');
 const sourceWidth=metadata.width,sourceHeight=metadata.height;
 const [unitWidth,unitHeight]=aspectRatio.split(':').map(Number),multiple=Math.ceil(Math.max(sourceWidth/unitWidth,sourceHeight/unitHeight));
 const width=unitWidth*multiple,height=unitHeight*multiple,left=Math.floor((width-sourceWidth)/2),top=Math.floor((height-sourceHeight)/2);
 const bytes=await sharp(image.bytes).extend({left,right:width-sourceWidth-left,top,bottom:height-sourceHeight-top,background:'#ffffff'}).png().toBuffer();
 return {image:{bytes,mime:'image/png'},aspectRatio,width,height,left,top,sourceWidth,sourceHeight};
}

/** A review record is a user's target, never a machine observation of generated pixels. */
export function sketchQualityReview(analysis:unknown,notes:unknown,forPrompt=false){
 const sketch=(analysis as {sketch?:Record<string,unknown>}|undefined)?.sketch;
 const labels:Record<string,string>={category:'品类',view:'视角与补全',neckline:'领型',sleeves:'袖型',frontOpening:'门襟与数量',hem:'下摆',length:'衣长方向'};
 const checks=Object.entries(labels).flatMap(([id,label])=>typeof sketch?.[id]==='string'&&sketch[id].trim()?[{id,label,expected:String(sketch[id]).trim(),status:'pending' as const}]:[]);
 if(typeof notes==='string'&&notes.trim())checks.push({id:'notes',label:'补充要求',expected:notes.trim(),status:'pending'});
 if(!forPrompt)for(const check of checks)if(/(?:https?:\/\/|data:|base64|apiKey|systemPrompt|\"prompt\")/i.test(check.expected))check.expected='原始要求包含链接或受保护文本，请对照当次输入核对。';
 return {status:'requires_review' as const,source:sketch?'user_confirmed' as const:'user_notes' as const,checks,automaticVerification:false};
}
