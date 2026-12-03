import sharp from 'sharp';
import {z} from 'zod';
import {ApiError,type TaskSpec} from '@zhixu/contracts';
import {originalImage,type OriginalImage} from './original-runtime';

const fraction=z.number().finite().min(0).max(1);
const garmentRegion=z.object({
 imageId:z.string().min(1).max(100),x:fraction,y:fraction,
 width:fraction.positive(),height:fraction.positive(),
}).strict().refine(r=>r.x+r.width<=1.00001&&r.y+r.height<=1.00001);
type Box={x:number;y:number;width:number;height:number};

const bounds=z.object({x:fraction,y:fraction,width:fraction.positive(),height:fraction.positive()}).strict().refine(r=>r.x+r.width<=1.00001&&r.y+r.height<=1.00001);
const measurement=z.object({imageId:z.string().min(1).max(100),widthCm:z.number().positive().max(1000),heightCm:z.number().positive().max(1000),bounds:bounds.optional()}).strict();
type Measurement=z.infer<typeof measurement>;
const full={x:0,y:0,width:1,height:1};
export function validateTryonTarget(spec:TaskSpec) {
 if(spec.toolId!=='tryon')return;
 const p=spec.parameters, imageId=(role:string)=>spec.inputs.find(i=>i.role===role)?.inputId;
 if(p.garmentRegion!=null){
  if(p.scope!=='指定部位')delete p.garmentRegion;
  else try{
   const r=garmentRegion.parse(JSON.parse(String(p.garmentRegion)));
   if(r.imageId!==imageId('garment'))throw Error();
   p.garmentRegion=JSON.stringify(r);
  }catch{throw new ApiError('INVALID_PARAMETERS','应用位置需绑定到当前款式图',400);}
 }
 if(p.swatchMeasurement!=null){
  try{
   const m=measurement.parse(JSON.parse(String(p.swatchMeasurement)));
   if(m.imageId!==imageId('swatch'))throw Error();
   if(p.uncroppedSwatchId)throw Error();
   const rect=m.bounds??full;
   if(p.swatchCrop){
    const r=JSON.parse(String(p.swatchCrop)),w=r.width??r.w,h=r.height??r.h;
    if(r.x<rect.x-0.00001||r.y<rect.y-0.00001||r.x+w>rect.x+rect.width+0.00001||r.y+h>rect.y+rect.height+0.00001)throw Error();
   } else if(m.bounds) p.swatchCrop=JSON.stringify(rect);
   p.swatchMeasurement=JSON.stringify(m);
  }catch{throw new ApiError('INVALID_PARAMETERS','实测长宽须对应当前小样，取样区应位于实物边界内',400);}
 }
}

export function measuredPrompt(text:string,m:Measurement,w:Box|undefined,scale:number) {
 const bound=m.bounds??full,view=w??bound;
 const width=m.widthCm*view.width/bound.width,height=m.heightCm*view.height/bound.height;
 const cm=(n:number)=>Number(n.toFixed(3));
 const calibration=`【实测小样标定】实物边界的实测横宽为 ${cm(m.widthCm)}cm、纵高为 ${cm(m.heightCm)}cm。图2此取样区对应宽 ${cm(width)}cm、高 ${cm(height)}cm。仅以布面组织和花型为参考，排除边针、尺子和背景。
【花型比例微调】按 ${scale}% 使用图2的组织，等效覆盖尺寸为宽 ${cm(width*scale/100)}cm、高 ${cm(height*scale/100)}cm。缩放保留宽高比例，沿裁片纹理方向铺排。
`;
 return text.replace(/【小样尺寸标定[^\n]*\n【花型比例微调】[^\n]*\n/,calibration);
}

function pixelBox(r:Box,width:number,height:number){
 const left=Math.min(width-1,Math.floor(r.x*width)),top=Math.min(height-1,Math.floor(r.y*height));
 return {left,top,width:Math.max(1,Math.min(width-left,Math.round(r.width*width))),height:Math.max(1,Math.min(height-top,Math.round(r.height*height)))};
}

// The Flutter picker and the original browser canvas both display the oriented
// image. Extract in that coordinate system before bounding the provider image.
export async function tryonInput(image:OriginalImage,crop?:Box):Promise<OriginalImage>{
 const source=Buffer.from(image.data,'base64');
 const {autoOrient}=await sharp(source,{limitInputPixels:40_000_000}).metadata();
 if(!autoOrient?.width||!autoOrient.height)throw new Error('图片尺寸无效');
 const r=crop?pixelBox(crop,autoOrient.width,autoOrient.height):undefined;
 const w=r?.width??autoOrient.width,h=r?.height??autoOrient.height,factor=Math.min(1,2048/Math.max(w,h));
 let pipeline=sharp(source,{limitInputPixels:40_000_000}).rotate();
 if(r)pipeline=pipeline.extract(r);
 const bytes=await pipeline.resize(Math.max(1,Math.round(w*factor)),Math.max(1,Math.round(h*factor)),{fit:'fill'}).flatten({background:'#ffffff'}).jpeg({quality:94}).toBuffer();
 return originalImage(bytes,'image/jpeg',image.id);
}

export async function tryonTargetGuide(garment:OriginalImage,region:Box) {
 const source=Buffer.from(garment.data,'base64');
 const thumb=await sharp(source,{limitInputPixels:40_000_000}).rotate().resize({width:720,height:720,fit:'inside',withoutEnlargement:true}).jpeg().toBuffer({resolveWithObject:true});
 const r=pixelBox(region,thumb.info.width,thumb.info.height);
 const stroke=Math.max(2,Math.round(Math.max(thumb.info.width,thumb.info.height)/170));
 const overlay=Buffer.from(`<svg width="${thumb.info.width}" height="${thumb.info.height}"><rect x="${r.left}" y="${r.top}" width="${r.width}" height="${r.height}" fill="none" stroke="white" stroke-width="${stroke+2}"/><rect x="${r.left}" y="${r.top}" width="${r.width}" height="${r.height}" fill="none" stroke="#be3366" stroke-width="${stroke}"/></svg>`);
 return {bytes:await sharp(thumb.data).composite([{input:overlay}]).jpeg({quality:90}).toBuffer(),mime:'image/jpeg'};
}
