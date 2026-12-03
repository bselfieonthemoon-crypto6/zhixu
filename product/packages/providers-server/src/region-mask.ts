import sharp from'sharp';
import{createHash}from'node:crypto';
export const REGION_MASK_CAPABILITY='image-edit-mask-region-v1';
export const REGION_MASK_PROFILE='region-mask-v1';
const MAX_MASK=4*1024*1024,MAX_SOURCE=12*1024*1024,MAX_PIXELS=40_000_000;
type Image={bytes:Uint8Array;mime:string};export type MaskROI={x:number;y:number;width:number;height:number};
export type RegionMaskTransport={profile:typeof REGION_MASK_PROFILE;tool:'region';mime:'image/png';bytes:Uint8Array;roi:MaskROI;firstImageSha256:string};
export class RegionMaskError extends Error{readonly code='PROVIDER_MASK_INVALID';constructor(reason:string){super('PROVIDER_MASK_INVALID');this.diagnostic={reason};}readonly diagnostic:{reason:string};}
const invalid=(reason:string):never=>{throw new RegionMaskError(reason);};
const digest=(bytes:Uint8Array)=>createHash('sha256').update(bytes).digest('hex');
export function maskBounds(roi:MaskROI,width:number,height:number){
 if(!roi||![roi.x,roi.y,roi.width,roi.height].every(Number.isFinite)||roi.x<0||roi.y<0||roi.width<=0||roi.height<=0||roi.x+roi.width>1||roi.y+roi.height>1)invalid('invalid_roi');
 const x0=Math.ceil(roi.x*width),y0=Math.ceil(roi.y*height),x1=Math.floor((roi.x+roi.width)*width),y1=Math.floor((roi.y+roi.height)*height),transparentPixels=(x1-x0)*(y1-y0);
 if(x1<=x0||y1<=y0)invalid('empty_roi');if(transparentPixels>=width*height)invalid('full_image_roi');return{x0,y0,x1,y1,transparentPixels};
}
async function sourceMeta(image:Image){
 if(image?.bytes instanceof Uint8Array&&image.bytes.length>MAX_SOURCE)invalid('source_limits');
 if(!image||image.mime!=='image/png'||!(image.bytes instanceof Uint8Array)||image.bytes.length<12||!Buffer.from(image.bytes).subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10])))invalid('source_not_png');
 let meta;try{meta=await sharp(image.bytes,{limitInputPixels:MAX_PIXELS}).metadata();}catch{invalid('invalid_source');}
 if(!meta!.width||!meta!.height||meta!.width*meta!.height>MAX_PIXELS||meta!.pages&&meta!.pages>1)invalid('source_limits');return{width:meta!.width!,height:meta!.height!};
}
export async function createRegionMask(image:Image,roi:MaskROI):Promise<RegionMaskTransport>{
 const{width,height}=await sourceMeta(image),bounds=maskBounds(roi,width,height),pixels=Buffer.alloc(width*height*4,255);for(let y=bounds.y0;y<bounds.y1;y++)for(let x=bounds.x0;x<bounds.x1;x++)pixels[(y*width+x)*4+3]=0;
 const bytes=await sharp(pixels,{raw:{width,height,channels:4}}).png().toBuffer();if(bytes.length>MAX_MASK)invalid('mask_limits');return{profile:REGION_MASK_PROFILE,tool:'region',mime:'image/png',bytes,roi:{...roi},firstImageSha256:digest(image.bytes)};
}
export async function validateRegionMask(mask:RegionMaskTransport,image:Image,capabilities:readonly string[]){
 if(!capabilities.includes(REGION_MASK_CAPABILITY))invalid('capability_disabled');if(!mask||mask.profile!==REGION_MASK_PROFILE||mask.tool!=='region')invalid('untrusted_profile');
 const{width,height}=await sourceMeta(image),bounds=maskBounds(mask.roi,width,height);if(mask.firstImageSha256!==digest(image.bytes))invalid('first_image_mismatch');
 if(mask.bytes instanceof Uint8Array&&mask.bytes.length>MAX_MASK)invalid('mask_limits');
 if(mask.mime!=='image/png'||!(mask.bytes instanceof Uint8Array)||mask.bytes.length<12||!Buffer.from(mask.bytes).subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10])))invalid('mask_not_png');
 let maskMeta;try{maskMeta=await sharp(mask.bytes,{limitInputPixels:MAX_PIXELS}).metadata();}catch{invalid('invalid_mask');}if(maskMeta!.format!=='png'||!maskMeta!.hasAlpha||maskMeta!.pages&&maskMeta!.pages>1)invalid('mask_not_rgba_png');
 let decoded;try{decoded=await sharp(mask.bytes,{limitInputPixels:MAX_PIXELS}).ensureAlpha().raw().toBuffer({resolveWithObject:true});}catch{invalid('invalid_mask');}const data=decoded!.data,info=decoded!.info;if(info.width!==width||info.height!==height||info.channels!==4)invalid('mask_size_mismatch');
 // RGB carries no source pixels. Only exact binary alpha selects the ROI.
 for(let y=0;y<height;y++)for(let x=0;x<width;x++){const i=(y*width+x)*4,alpha=x>=bounds.x0&&x<bounds.x1&&y>=bounds.y0&&y<bounds.y1?0:255;if(data[i+3]!==alpha)invalid('mask_alpha_mismatch');if(data[i]!==255||data[i+1]!==255||data[i+2]!==255)invalid('mask_rgb_not_constant');}
 return{profile:REGION_MASK_PROFILE,applied:true,phase:'local_validation',reason:'single_png_roi',width,height,maskSha256:digest(mask.bytes),firstImageSha256:digest(image.bytes),transparentPixels:bounds.transparentPixels,bounds:{x0:bounds.x0,y0:bounds.y0,x1:bounds.x1,y1:bounds.y1}};
}
