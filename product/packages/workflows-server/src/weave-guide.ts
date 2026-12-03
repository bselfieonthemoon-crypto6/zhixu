import sharp from 'sharp';
import type {WorkflowImage} from './index';

/** Orthographic repeat at the requested full-swatch scale. Subpixel yarns are
 * averaged to avoid a false low-frequency moiré when density exceeds resolution. */
export async function weaveGuide(structure:string, ends:number, picks:number):Promise<WorkflowImage> {
  const side=1024, margin=48, span=side-2*margin;
  const pixels=Buffer.alloc(side*side,255);
  const repeat=structure==='平纹'?2:structure==='斜纹'?4:5;
  const warpAbove=(col:number,row:number)=>{
    if(repeat===2) return (col+row)%2===0;
    if(repeat===4) return (col-row+4*(picks+1))%4<2;
    return (col+2*row)%5!==0;
  };
  for(let y=0;y<span;y++){
    const fy=(y+0.5)*picks/span;
    for(let x=0;x<span;x++){
      const fx=(x+0.5)*ends/span;
      const warp=warpAbove(Math.floor(fx),Math.floor(fy));
      const phase=warp?fx:fy;
      const shade=warp?158:110;
      const level=shade+26*Math.sin(Math.PI*(phase%1));
      const contrast=Math.min(1,span/(2*Math.max(ends,picks)));
      pixels[(y+margin)*side+x+margin]=Math.round(150+(level-150)*contrast);
    }
  }
  const bytes=await sharp(pixels,{raw:{width:side,height:side,channels:1}}).png().toBuffer();
  return {mime:'image/png',bytes};
}
