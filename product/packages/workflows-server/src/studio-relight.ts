import sharp,{type Sharp} from 'sharp';
import type {WorkflowImage} from './index.js';
import {encodeLossless} from './image-delivery.js';

// When only the light changes, the original cloth carries the fine detail.
// Estimate smooth per-channel exposure changes from the generated reference.
export async function transferStudioLight(source:WorkflowImage, rendered:WorkflowImage, minimumEdge:number, preserveSourceGeometry=false):Promise<WorkflowImage>{
 const original=sharp(source.bytes).rotate(), lighting=sharp(rendered.bytes).rotate();
 const [a,b]=await Promise.all([original.metadata(),lighting.metadata()]);
 const {width:sw,height:sh}=a.autoOrient,{width:rw,height:rh}=b.autoOrient;
 const mismatchedAspect=Math.abs((sw/sh)/(rw/rh)-1)>.015;
 if(mismatchedAspect&&!preserveSourceGeometry)return rendered;
 const targetScale=Math.max(1,minimumEdge/Math.max(sw,sh));
 const candidateScale=Math.min(targetScale,rw/sw,rh/sh);
 const scale=preserveSourceGeometry?Math.max(1,candidateScale):candidateScale;
 const width=Math.max(1,Math.round(sw*scale)),height=Math.max(1,Math.round(sh*scale));
 const small=48/Math.max(width,height),gw=Math.max(1,Math.round(width*small)),gh=Math.max(1,Math.round(height*small));
 const guide=(img:Sharp,fit:'fill'|'cover'='fill')=>img.clone().toColourspace('srgb').flatten({background:'#fff'})
  .resize(gw,gh,{fit}).blur(1.2).removeAlpha().raw().toBuffer();
 const [before,after,pixels]=await Promise.all([
  guide(original),guide(lighting,mismatchedAspect?'cover':'fill'),
  original.clone().resize(width,height,{fit:'fill'}).toColourspace('srgb').ensureAlpha().raw().toBuffer(),
 ]);
 const floor=16, gains=Buffer.alloc(before.length);
 for(let i=0;i<gains.length;i++){
  const ratio=(after[i]!+floor)/(before[i]!+floor);
  gains[i]=Math.max(0,Math.min(255,Math.round(128+64*Math.log2(ratio))));
 }
 const exposure=await sharp(gains,{raw:{width:gw,height:gh,channels:3}}).resize(width,height,{fit:'fill',kernel:'linear'}).raw().toBuffer();
 const factor=Array.from({length:256},(_,i)=>2**((i-128)/64));
 for(let i=0,j=0;i<pixels.length;i+=4){
  for(let c=0;c<3;c++,j++){
   pixels[i+c]=Math.max(0,Math.min(255,Math.round((pixels[i+c]!+floor)*factor[exposure[j]!]!-floor)));
  }
 }
 return encodeLossless(sharp(pixels,{raw:{width,height,channels:4}}),'RELIGHT_OUTPUT_TOO_LARGE');
}
