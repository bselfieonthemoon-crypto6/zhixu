import sharp from 'sharp';
import type {TaskSpec} from '@zhixu/contracts';

export const standardAspects=['1:1','3:4','4:3','2:3','3:2','16:9','9:16'] as const;

// In priority order. Detail, fabric, style and identity references never choose the canvas.
const motherRoles:Record<string,readonly string[]>={
 revision:['refImage'],knit:['refImage'],recolor:['originalImage'],elements:['originalImage'],
 sketch:['sketch'],tryon:['garment'],white:['garmentPhoto'],photo:['front','back'],
 look:['garmentFront','garmentBack'],outfit:['source'],
 inspiration:['garment'],'single-design':['sketch'],'series-design':['master'],
 'style-blend':['garment'],'category-transfer':['targetBlock','source'],'angle-display':['garment','back'],
 'garment-extract':['source'],'batch-tryon':['garment'],'virtual-fitting':['top'],
 'dynamic-tryon':['garment'],'pose-variants':['model'],
 relight:['source'],'scene-swap':['source'],'hero-optimize':['garment'],'local-redesign':['garment'],
 'print-placement':['garment'],'pattern-drape':['garment'],'lineart-extract':['garment'],
 'pattern-transfer':['pattern'],'pattern-upscale':['pattern'],'pattern-recolor':['pattern'],cutout:['source'],
};

export function motherInput(spec:TaskSpec,inputs=spec.inputs){
 const roles=motherRoles[spec.toolId];
 if(!roles)return;
 if(['replace','redraw','pose','extend','hd','retry'].includes(spec.operation)){
  const base=inputs.find(input=>input.role==='base');
  if(base)return base;
 }
 for(const role of roles){
  const input=inputs.find(input=>input.role===role);
  if(input)return input;
 }
}

export function closestStudioAspect(width:number,height:number):string {
 const ratio=width/height;
 const distance=(value:string)=>{
  const [w,h]=value.split(':').map(Number);
  return Math.abs(Math.log((w!/h!)/ratio));
 };
 return standardAspects.reduce((best,next)=>distance(next)<distance(best)?next:best);
}

export async function imageAspect(image:{bytes:Uint8Array}){
 const {autoOrient:{width,height}}=await sharp(image.bytes).metadata();
 return closestStudioAspect(width,height);
}
