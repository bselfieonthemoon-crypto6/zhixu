import sharp from 'sharp';
import {originalImage,type OriginalImage} from './original-runtime';

// Browser Image decodes EXIF orientation before drawing to canvas.
async function oriented(image:OriginalImage){
 const input=Buffer.from(image.data,'base64');
 const metadata=await sharp(input,{limitInputPixels:40_000_000}).metadata();
 const size=metadata.autoOrient;
 if(!size?.width||!size.height)throw new Error('图片尺寸无效');
 return {input,width:size.width,height:size.height};
}
function scaled(width:number,height:number){const scale=Math.min(1,2048/Math.max(width,height));return {width:Math.max(1,Math.round(width*scale)),height:Math.max(1,Math.round(height*scale))};}
export async function photoReference(image:OriginalImage):Promise<OriginalImage>{
 const {input,width,height}=await oriented(image),size=scaled(width,height);
 const bytes=await sharp(input,{limitInputPixels:40_000_000}).rotate().resize(size.width,size.height,{fit:'fill'}).flatten({background:'#ffffff'}).jpeg({quality:94}).toBuffer();
 return originalImage(bytes,'image/jpeg',image.id);
}
export async function photoCrop(image:OriginalImage,box:unknown,regionPixels:(box:unknown,width:number,height:number)=>{x:number;y:number;width:number;height:number}):Promise<OriginalImage>{
 const {input,width,height}=await oriented(image),r=regionPixels(box,width,height),size=scaled(r.width,r.height);
 // Extract from the oriented original, before resizing the crop.
 const original=await sharp(input,{limitInputPixels:40_000_000}).rotate().png().toBuffer();
 const bytes=await sharp(original,{limitInputPixels:40_000_000}).extract({left:r.x,top:r.y,width:r.width,height:r.height}).resize(size.width,size.height,{fit:'fill'}).png().toBuffer();
 return originalImage(bytes,'image/png',image.id);
}
