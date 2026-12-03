import sharp,{type OverlayOptions} from 'sharp';
import type {TaskSpec} from '@zhixu/contracts';
import type {WorkflowImage} from './index';

export function canComposeWhiteHero(spec:TaskSpec):boolean {
 const options=String(spec.parameters.optimizations??'').split(',');
 return options.includes('纯白背景')&&!options.includes('场景展示')&&
  !String(spec.parameters.creativePrompt??'').trim()&&(spec.outputSettings?.count??1)===1;
}

export const heroCoverage = {
 '宽松留白': .78,
 '标准留白': .9,
 '紧凑留白': .95,
} as const;
export function heroScale(framing:unknown){
 return heroCoverage[framing as keyof typeof heroCoverage]??heroCoverage['标准留白'];
}

/** Keep original seams and marks when an isolated product only needs a studio backdrop. */
export async function whiteProductHero(spec:TaskSpec,source:WorkflowImage):Promise<WorkflowImage|undefined>{
 if(!canComposeWhiteHero(spec))return;
 const options=String(spec.parameters.optimizations??'').split(',');
 const meta=await sharp(source.bytes).metadata();
 if(!meta.hasAlpha)return;
 const {data:alpha,info}=await sharp(source.bytes).rotate().toColourspace('srgb').ensureAlpha().extractChannel(3).raw().toBuffer({resolveWithObject:true});
 let x0=info.width,y0=info.height,x1=-1,y1=-1,clear=0;
 for(let i=0;i<alpha.length;i++){
  if(alpha[i]!<8){clear++;continue;}
  const x=i%info.width,y=Math.floor(i/info.width);
  x0=Math.min(x0,x);y0=Math.min(y0,y);x1=Math.max(x1,x);y1=Math.max(y1,y);
 }
 if(x1<x0||clear<alpha.length*.08)return;
 const choice=spec.outputSettings?.aspectRatio??'auto';
 const ratio=choice==='auto'?info.width/info.height:Number(choice.split(':')[0])/Number(choice.split(':')[1]);
 const longEdge=parseInt(spec.outputSettings?.resolution??'1K')*1024;
 const width=Math.max(1,Math.round(longEdge*Math.min(1,ratio))),height=Math.max(1,Math.round(longEdge*Math.min(1,1/ratio)));
 const centered=options.includes('居中构图');
 let garment=sharp(source.bytes).rotate();
 if(centered)garment=garment.extract({left:x0,top:y0,width:x1-x0+1,height:y1-y0+1});
 const coverage=centered?heroScale(spec.parameters.framing):1;
 const obj=await garment.resize({width:Math.max(1,Math.round(width*coverage)),height:Math.max(1,Math.round(height*coverage)),fit:'inside'}).png().toBuffer({resolveWithObject:true});
 const left=Math.floor((width-obj.info.width)/2),top=Math.floor((height-obj.info.height)/2);
 const layers:OverlayOptions[]=[];
 if(options.includes('自然阴影')){
  const shadowAlpha=await sharp(obj.data).extractChannel('alpha').linear(.18).raw().toBuffer();
  const rgba=Buffer.alloc(shadowAlpha.length*4);
  for(let i=0;i<shadowAlpha.length;i++)rgba[i*4+3]=shadowAlpha[i]!;
  const shift=Math.min(height-top-obj.info.height,Math.round(height*.009));
  const shadow=await sharp(rgba,{raw:{width:obj.info.width,height:obj.info.height,channels:4}})
    .extend({top:top+shift,bottom:height-top-shift-obj.info.height,left,right:width-left-obj.info.width,background:'#00000000'})
    .blur(Math.max(.3,Math.round(width*.006))).png().toBuffer();
  layers.push({input:shadow});
 }
 layers.push({input:obj.data,left,top});
 const bytes=await sharp({create:{width,height,channels:3,background:'#ffffff'}}).composite(layers).png().toBuffer();
 return {mime:'image/png',bytes};
}
