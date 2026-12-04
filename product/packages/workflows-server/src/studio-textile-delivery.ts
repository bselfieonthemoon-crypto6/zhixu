import sharp,{type Sharp} from 'sharp';
import {encodeLossless} from './image-delivery.js';
import type {TaskSpec} from '@zhixu/contracts';
import type {WorkflowImage} from './index';

async function orientedSize(image:WorkflowImage){
 const info=await sharp(image.bytes).metadata();
 return info.autoOrient;
}

const losslessDelivery=(image:Sharp)=>encodeLossless(image,'TEXTILE_OUTPUT_TOO_LARGE');

export async function checkDoubleSize(source:WorkflowImage){
 const {width,height}=await orientedSize(source);
 if(width*height*4>40_000_000||Math.max(width,height)*2>16384)
  throw Object.assign(new Error('原图放大后超过交付尺寸上限'),{code:'TEXTILE_OUTPUT_TOO_LARGE'});
 return {width:width*2,height:height*2};
}

export async function lowContrastStructureGuide(source:WorkflowImage):Promise<WorkflowImage|undefined>{
 const sampled=await sharp(source.bytes).rotate().flatten({background:'white'}).resize({width:128,height:128,fit:'inside'}).greyscale().raw().toBuffer();
 const histogram=new Uint32Array(256);
 for(const pixel of sampled)histogram[pixel]=histogram[pixel]!+1;
 const percentile=(p:number)=>{
  let sum=0;
  for(let i=0;i<256;i++){sum+=histogram[i]!;if(sum>=sampled.length*p)return i;}
  return 255;
 };
 const low=percentile(.02),high=percentile(.98),span=high-low;
 if(span<6||span>45)return;
 const factor=215/span;
 return {mime:'image/png',bytes:await sharp(source.bytes).rotate().flatten({background:'white'})
  .resize({width:1400,height:1400,fit:'inside',withoutEnlargement:true}).greyscale().linear(factor,20-low*factor).png().toBuffer()};
}

export async function placementGuide(garment:WorkflowImage,artwork:WorkflowImage,p:TaskSpec['parameters'],fullSize=false):Promise<WorkflowImage>{
 const base=sharp(garment.bytes).rotate();
 if(!fullSize)base.resize({width:1024,height:1024,fit:'inside',withoutEnlargement:true});
 const source=await base.png().toBuffer({resolveWithObject:true});
 const {width,height}=source.info;
 const overlayWidth=Math.max(1,Math.round(width*Number(p.size)/100));
 const orientedArt=await sharp(artwork.bytes).rotate().png().toBuffer();
 // Resize before rotating, exactly as the workbench preview does.
 const artSize=await sharp(orientedArt).metadata();
 const overlayHeight=Math.max(1,Math.round(overlayWidth*artSize.height/artSize.width));
 if(overlayWidth*overlayHeight>40_000_000||overlayHeight>16384)throw Object.assign(new Error('定位图案超过交付尺寸上限'),{code:'TEXTILE_OUTPUT_TOO_LARGE'});
 const overlay=await sharp(orientedArt).resize({width:overlayWidth}).png().toBuffer();
 const rotated=await sharp(overlay).rotate(Number(p.rotation),{background:'#00000000'}).png().toBuffer({resolveWithObject:true});
 const x=Math.round(width*Number(p.positionX)/100-rotated.info.width/2);
 const y=Math.round(height*Number(p.positionY)/100-rotated.info.height/2);
 const left=Math.max(0,x),top=Math.max(0,y);
 const visible=await sharp(rotated.data).extract({left:left-x,top:top-y,width:Math.min(width,x+rotated.info.width)-left,height:Math.min(height,y+rotated.info.height)-top}).png().toBuffer();
 return losslessDelivery(sharp(source.data).composite([{input:visible,left,top}]));
}

export async function boxStencil(source:WorkflowImage,regions:{x:number;y:number;width:number;height:number}[]):Promise<WorkflowImage>{
 const {width,height}=await orientedSize(source);
 const raw=Buffer.alloc(width*height);
 for(const r of regions){
  const left=Math.floor(r.x*width),right=Math.min(width,Math.ceil((r.x+r.width)*width));
  const top=Math.floor(r.y*height),bottom=Math.min(height,Math.ceil((r.y+r.height)*height));
  for(let y=top;y<bottom;y++)raw.fill(255,y*width+left,y*width+right);
 }
 return {mime:'image/png',bytes:await sharp(raw,{raw:{width,height,channels:1}}).png().toBuffer()};
}

export async function validateMaskAspect(source:WorkflowImage,mask:WorkflowImage){
 const {width,height}=await orientedSize(source);
 const maskSize=await orientedSize(mask);
 if(Math.abs(Math.log(width/height/(maskSize.width/maskSize.height)))>0.025)throw Object.assign(new Error('蒙版比例与原图不一致'),{code:'MASK_ASPECT_MISMATCH'});
}

export async function protectOutsideMask(source:WorkflowImage,candidate:WorkflowImage,mask:WorkflowImage,opacity=1):Promise<WorkflowImage>{
 const {width,height}=await orientedSize(source);
 const rgba=async (image:WorkflowImage)=>sharp(image.bytes).rotate().resize(width,height,{fit:'fill'}).toColourspace('srgb').ensureAlpha().raw().toBuffer();
 const [original,generated,alpha]=await Promise.all([rgba(source),rgba(candidate),sharp(mask.bytes).rotate().flatten({background:'#000'}).resize(width,height,{fit:'fill'}).greyscale().raw().toBuffer()]);
 for(let i=0;i<alpha.length;i++){
  const weight=alpha[i]!*opacity;
  if(!weight)continue;
  for(let c=0;c<4;c++){const at=i*4+c;original[at]=Math.round((original[at]!*(255-weight)+generated[at]!*weight)/255);}
 }
 return losslessDelivery(sharp(original,{raw:{width,height,channels:4}}));
}

export async function mirrorRepeat(source:WorkflowImage):Promise<WorkflowImage>{
 const size=await checkDoubleSize(source);
 const original=await sharp(source.bytes).rotate().png().toBuffer();
 const [horizontal,vertical,both]=await Promise.all([
  sharp(original).flop().png().toBuffer(),
  sharp(original).flip().png().toBuffer(),
  sharp(original).flip().flop().png().toBuffer(),
 ]);
 return losslessDelivery(sharp({create:{...size,channels:4,background:'#00000000'}}).composite([
  {input:original,left:0,top:0},{input:horizontal,left:size.width/2,top:0},
  {input:vertical,left:0,top:size.height/2},{input:both,left:size.width/2,top:size.height/2},
 ]));
}

export async function cleanPattern(source:WorkflowImage,mode:string):Promise<WorkflowImage>{
 const input=sharp(source.bytes).rotate();
 if(mode==='去除噪点')return losslessDelivery(input.median(3));
 if(mode==='边缘锐化')return losslessDelivery(input.sharpen({sigma:1,m1:.4,m2:1.2}));
 throw new Error('未知图案处理方式');
}

export async function doublePattern(source:WorkflowImage,candidate?:WorkflowImage,pixelArt=false):Promise<WorkflowImage>{
 const {width,height}=await checkDoubleSize(source);
 if(pixelArt){
  // Interpolators premultiply and unpremultiply even for nearest-neighbor
  // resizing. Copy the four original channels to retain translucent ink RGB.
  const data=await sharp(source.bytes).rotate().toColourspace('srgb').ensureAlpha().raw().toBuffer();
  const output=Buffer.allocUnsafe(width*height*4);
  for(let y=0;y<height/2;y++){
   let sourceAt=y*width*2,targetAt=y*width*8;
   for(let x=0;x<width/2;x++,sourceAt+=4,targetAt+=8){
    const rgba=data.readUInt32LE(sourceAt);
    output.writeUInt32LE(rgba,targetAt);
    output.writeUInt32LE(rgba,targetAt+4);
   }
   output.copy(output,targetAt,y*width*8,targetAt);
  }
  return losslessDelivery(sharp(output,{raw:{width,height,channels:4}}));
 }
 const enlarged=sharp(source.bytes).rotate().resize(width,height,{fit:'fill',kernel:'lanczos3'});
 if(!candidate)return losslessDelivery(enlarged);
 const base=await enlarged.toColourspace('srgb').ensureAlpha().raw().toBuffer();
 const detail=await sharp(candidate.bytes).rotate().resize(width,height,{fit:'fill'}).toColourspace('srgb').removeAlpha().raw().toBuffer();
 // Keep the source silhouette, palette and alpha. Admit only fine luminance
 // variation where the candidate agrees with a textured part of the source.
 const light=(offset:number)=>(detail[offset]!*54+detail[offset+1]!*183+detail[offset+2]!*19)/256;
 for(let y=2;y<height-2;y++)for(let x=2;x<width-2;x++){
  const pixel=y*width+x,at=pixel*4,ref=pixel*3;
  if(!base[at+3])continue;
  let texture=0,mismatch=0;
  for(let c=0;c<3;c++){
   const v=base[at+c]!;
   texture=Math.max(texture,Math.abs(v-base[at+8+c]!),Math.abs(v-base[at+width*8+c]!));
   mismatch+=Math.abs(v-detail[ref+c]!);
  }
  if(texture<4||mismatch>135)continue;
  const low=(light(ref-6)+light(ref+6)+light(ref-width*6)+light(ref+width*6))/4;
  const gain=Math.min(1,texture/20)*Math.max(0,1-mismatch/135);
  const delta=Math.round(Math.max(-12,Math.min(12,light(ref)-low))*gain);
  for(let c=0;c<3;c++)base[at+c]=Math.min(255,Math.max(0,base[at+c]!+delta));
 }
 return losslessDelivery(sharp(base,{raw:{width,height,channels:4}}));
}

export async function patternLinework(candidate:WorkflowImage,traceOriginal=false):Promise<WorkflowImage>{
 const {data,info:{width,height}}=await sharp(candidate.bytes).rotate().flatten({background:'white'}).greyscale().raw().toBuffer({resolveWithObject:true});
 let dark=0;for(const value of data)if(value<170)dark++;
 if(!traceOriginal&&dark/data.length<.17){
  return losslessDelivery(sharp(data,{raw:{width,height,channels:1}}).linear(1.15,-10).greyscale());
 }
 // If the provider drew filled leaves, recover their contours and visible veins
 // from luminance changes. A grayscale conversion alone keeps solid gray shapes.
 const smooth=await sharp(data,{raw:{width,height,channels:1}}).blur(.7).greyscale().raw().toBuffer();
 const lines=Buffer.alloc(width*height,255);
 for(let y=1;y<height-1;y++)for(let x=1;x<width-1;x++){
  const at=y*width+x;
  const dx=smooth[at-width+1]!+2*smooth[at+1]!+smooth[at+width+1]!-smooth[at-width-1]!-2*smooth[at-1]!-smooth[at+width-1]!;
  const dy=smooth[at+width-1]!+2*smooth[at+width]!+smooth[at+width+1]!-smooth[at-width-1]!-2*smooth[at-width]!-smooth[at-width+1]!;
  const edge=Math.hypot(dx,dy)/4;
  lines[at]=255-Math.max(0,Math.min(255,Math.round((edge-12)*9)));
 }
 return losslessDelivery(sharp(lines,{raw:{width,height,channels:1}}).greyscale());
}

type PixelGrid={data:Buffer;width:number;height:number};
function visibleDifference(data:Buffer,a:number,b:number){
 const alphaA=data[a+3]!,alphaB=data[b+3]!;
 let difference=0;
 for(let c=0;c<3;c++)difference+=Math.abs(data[a+c]!*alphaA-data[b+c]!*alphaB)/255;
 return Math.max(Math.abs(alphaA-alphaB),difference/3);
}

// A flat-ground original is usable as a cell when the entire border has a
// common ground and the interior contains artwork. Fitting this cell only
// changes its scale and padding, never the shape of an individual motif.
export async function repeatFlatGround(source:WorkflowImage,width:number,height:number):Promise<WorkflowImage|undefined>{
 const {data,info:{width:sourceWidth,height:sourceHeight}}=await sharp(source.bytes).rotate()
  .toColourspace('srgb').ensureAlpha().raw().toBuffer({resolveWithObject:true});
 if(Math.min(sourceWidth,sourceHeight)<24)return;
 const border=Math.max(1,Math.floor(Math.min(sourceWidth,sourceHeight)*.018));
 let motif=false;
 for(let y=0;y<sourceHeight;y++)for(let x=0;x<sourceWidth;x++){
  const at=(y*sourceWidth+x)*4;
  if(x<border||y<border||x>=sourceWidth-border||y>=sourceHeight-border){
   if(visibleDifference(data,0,at)>4)return;
  }else if(visibleDifference(data,0,at)>24)motif=true;
 }
 if(!motif)return;
 const background={r:data[0]!,g:data[1]!,b:data[2]!,alpha:data[3]!/255};
 return losslessDelivery(sharp(data,{raw:{width:sourceWidth,height:sourceHeight,channels:4}})
  .resize(width,height,{fit:'contain',background}));
}

// A generated frame can make opposite borders identical while cutting every
// diagonal stripe a few pixels inside. Look for an abrupt, flat-sided cut.
function clippedMargin(grid:PixelGrid,horizontal:boolean,fromEnd:boolean){
 const {data,width,height}=grid,length=horizontal?width:height,across=horizontal?height:width;
 const offset=(d:number,row:number)=>{
  const position=fromEnd?length-1-d:d;
  return (horizontal?row*width+position:position*width+row)*4;
 };
 const step=Math.max(1,Math.floor(across/160)),maxDepth=Math.min(96,Math.floor(length*.075));
 let quiet=0;
 for(let depth=1;depth<=maxDepth;depth++){
  let changed=0,count=0;
  for(let row=0;row<across;row+=step){
   if(visibleDifference(data,offset(depth,row),offset(0,row))>32)changed++;
   count++;
  }
  const fraction=changed/count;
  if(fraction<.018){quiet=depth;continue;}
  if(fraction>.075)return quiet>=2&&depth-quiet<=3?depth:0;
 }
 return 0;
}

function repeatingPeriod(grid:PixelGrid,horizontal:boolean,left:number,right:number,top:number,bottom:number){
 const {width,height,data}=grid,w=width-left-right,h=height-top-bottom,length=horizontal?w:h;
 let best=0,bestError=Infinity;
 for(let shift=Math.max(4,Math.floor(length/40));shift<=Math.floor(length/2);shift++){
  const availableW=horizontal?w-shift:w,availableH=horizontal?h:h-shift;
  let error=0,samples=0;
  const stepX=Math.max(1,Math.floor(availableW/32)),stepY=Math.max(1,Math.floor(availableH/32));
  for(let y=top;y<top+availableH;y+=stepY)for(let x=left;x<left+availableW;x+=stepX){
   const at=(y*width+x)*4;
   error+=visibleDifference(data,at,at+shift*(horizontal?4:width*4));samples++;
  }
  const mean=error/samples;
  if(mean<bestError){best=shift;bestError=mean;}
 }
 // Only tile artwork that demonstrably contains the same design at this lag.
 return bestError<4.5?best:0;
}

function fittedRepeatPeriod(grid:PixelGrid,horizontal:boolean){
 const length=horizontal?grid.width:grid.height;
 // Ignore the outer edit band when measuring the existing repeat phase.
 const x=Math.floor(grid.width*.035),y=Math.floor(grid.height*.035);
 const period=repeatingPeriod(grid,horizontal,x,x,y,y);
 if(!period||period<length/12)return 0;
 const covered=period*Math.round(length/period);
 const difference=Math.abs(length-covered);
 // Small dimension errors can be corrected by a whole-cell crop. Large
 // changes would visibly alter motif proportions or spacing.
 return difference>2&&difference/length<.07?period:0;
}

async function rebuildRepeat(grid:PixelGrid,mode:string):Promise<WorkflowImage|undefined>{
 const {width,height,data}=grid;
 const x=mode!=='二方连续（纵）',y=mode!=='二方连续（横）';
 const left=x?clippedMargin(grid,true,false):0,right=x?clippedMargin(grid,true,true):0;
 const top=y?clippedMargin(grid,false,false):0,bottom=y?clippedMargin(grid,false,true):0;
 const framedX=left>0&&right>0,framedY=top>0&&bottom>0;
 const periodX=framedX?repeatingPeriod(grid,true,left,right,top,bottom):x?fittedRepeatPeriod(grid,true):0;
 const periodY=framedY?repeatingPeriod(grid,false,left,right,top,bottom):y?fittedRepeatPeriod(grid,false):0;
 if((framedX&&!periodX)||(framedY&&!periodY))
  throw Object.assign(new Error('边框遮断纹样且无法确认连续周期'),{code:'PATTERN_REPEAT_DISCONTINUITY'});
 if(!periodX&&!periodY)return;
 const cellW=periodX||width,cellH=periodY||height;
 const cell=await sharp(data,{raw:{width,height,channels:4}}).extract({left:Math.floor((width-cellW)/2),top:Math.floor((height-cellH)/2),width:cellW,height:cellH}).png().toBuffer();
 const canvasW=cellW*Math.max(1,Math.round(width/cellW)),canvasH=cellH*Math.max(1,Math.round(height/cellH));
 const tiled=await sharp({create:{width:canvasW,height:canvasH,channels:4,background:'#00000000'}}).composite([{input:cell,tile:true,gravity:'northwest'}]).png().toBuffer();
 return {mime:'image/png',bytes:await sharp(tiled).resize(width,height,{fit:'fill'}).png().toBuffer()};
}

export async function closeRepeatEdges(candidate:WorkflowImage,mode:string,checkFrame=true):Promise<WorkflowImage>{
 const {data,info:{width,height,channels}}=await sharp(candidate.bytes).rotate().toColourspace('srgb').ensureAlpha().raw().toBuffer({resolveWithObject:true});
 if(checkFrame){
  const repaired=await rebuildRepeat({data,width,height},mode);
  if(repaired)return closeRepeatEdges(repaired,mode,false);
 }
 const soften=(axis:'x'|'y')=>{
  const length=axis==='x'?width:height, rows=axis==='x'?height:width;
  const band=Math.min(16,Math.floor(length/2),Math.max(1,Math.round(length*.01)));
  let broken=0;
  for(let row=0;row<rows;row++){
   const pixel=(pos:number)=>(axis==='x'?row*width+pos:pos*width+row)*channels;
   const distance=(a:number,b:number)=>visibleDifference(data,a,b);
   const start=pixel(0),end=pixel(length-1);
   const adjacent=length>1?(distance(start,pixel(1))+distance(end,pixel(length-2)))/2:0;
   if(distance(start,end)>Math.max(40,adjacent*2.5))broken++;
  }
  // A broad jump across opposite edges cuts motifs in half. Blending a narrow
  // strip cannot reconstruct their missing half; reject before settlement.
  if(broken/rows>.035){
   // A correct diagonal crosses the seam at its natural one-pixel edge.
   // Compare the boundary with representative one-pixel steps inside the tile.
   const interior:number[]=[];
   for(let k=1;k<=15&&length>2;k++){
    const pos=Math.min(length-2,Math.floor(k*length/16));let jumps=0,count=0;
    for(let row=0;row<rows;row+=Math.max(1,Math.floor(rows/192))){
     const a=(axis==='x'?row*width+pos:pos*width+row)*channels;
     const b=a+(axis==='x'?channels:width*channels);
     if(visibleDifference(data,a,b)>40)jumps++;
     count++;
    }
    interior.push(jumps/count);
   }
   interior.sort((a,b)=>a-b);
   const typical=interior[Math.floor(interior.length/2)]??0;
   const period=checkFrame?repeatingPeriod({width,height,data},axis==='x',0,0,0,0):0;
   const verifiedCycle=!checkFrame||period>0&&Math.abs(length-Math.round(length/period)*period)<=2;
   if(!verifiedCycle||broken/rows>Math.max(.035,typical*1.35+.015))
    throw Object.assign(new Error('循环边缘存在明显断花'),{code:'PATTERN_REPEAT_DISCONTINUITY'});
  }
  for(let row=0;row<rows;row++){
   const pixel=(pos:number)=>(axis==='x'?row*width+pos:pos*width+row)*channels;
   for(let d=0;d<band;d++){
    const weight=0.5*(1+Math.cos(Math.PI*d/band));
    const a=pixel(d),b=pixel(length-1-d);
    // A motif crossing a valid seam can naturally change from ink to ground.
    // Leave those transitions intact instead of blending its silhouette.
    if(visibleDifference(data,a,b)>32)continue;
    const share=weight/2,alphaA=data[a+3]!,alphaB=data[b+3]!;
    const outAlphaA=(1-share)*alphaA+share*alphaB,outAlphaB=(1-share)*alphaB+share*alphaA;
    for(let c=0;c<3;c++){
     const first=data[a+c]!*alphaA,last=data[b+c]!*alphaB;
     data[a+c]=outAlphaA?Math.round(((1-share)*first+share*last)/outAlphaA):0;
     data[b+c]=outAlphaB?Math.round(((1-share)*last+share*first)/outAlphaB):0;
    }
    data[a+3]=Math.round(outAlphaA);data[b+3]=Math.round(outAlphaB);
   }
  }
 };
 if(mode!=='二方连续（纵）')soften('x');
 if(mode!=='二方连续（横）')soften('y');
 return losslessDelivery(sharp(data,{raw:{width,height,channels}}));
}

export function exactInkPairs(value:string):Map<number,number>{
 const pairs=new Map<number,number>();
 const lines=value.trim().split(/[\n,，;；]+/).map(s=>s.trim()).filter(Boolean);
 if(!lines.length||lines.length>24)throw new Error('请填写 1–24 组原色与目标色');
 for(const line of lines){
  const match=line.match(/^#([a-f0-9]{6})\s*(?:→|->)\s*#([a-f0-9]{6})$/i);
  if(!match)throw new Error('颜色映射格式为 #原色 → #目标色，每组单独一行');
  const original=parseInt(match[1]!,16),target=parseInt(match[2]!,16);
  if(pairs.has(original))throw new Error('同一原色只能指定一组目标色');
  pairs.set(original,target);
 }
 return pairs;
}

export async function replaceExactInks(source:WorkflowImage,pairs:Map<number,number>,edgeTolerance=0):Promise<WorkflowImage>{
 const {data,info:{width,height}}=await sharp(source.bytes).rotate().toColourspace('srgb').ensureAlpha().raw().toBuffer({resolveWithObject:true});
 const found=new Set<number>();
 for(let i=0;i<data.length;i+=4){
  if(!data[i+3])continue;
  const original=(data[i]!<<16)|(data[i+1]!<<8)|data[i+2]!;
  let target=pairs.get(original);
  if(target!==undefined)found.add(original);
  else if(edgeTolerance>0&&data[i+3]!<255){
   let best=Infinity;
   for(const [ink,replacement] of pairs){
    const dr=Math.abs(data[i]!-(ink>>>16)),dg=Math.abs(data[i+1]!-((ink>>>8)&255)),db=Math.abs(data[i+2]!-(ink&255));
    if(Math.max(dr,dg,db)>edgeTolerance)continue;
    const distance=dr*dr+dg*dg+db*db;
    if(distance<best){target=replacement;best=distance;}
    else if(distance===best&&replacement!==target)target=undefined;
   }
  }
  if(target===undefined)continue;
  data[i]=target>>>16;data[i+1]=(target>>>8)&255;data[i+2]=target&255;
 }
 if(found.size!==pairs.size)throw Object.assign(new Error('图片中找不到部分原色'),{code:'PATTERN_SOURCE_COLOR_MISSING'});
 return losslessDelivery(sharp(data,{raw:{width,height,channels:4}}));
}
