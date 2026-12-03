import sharp from 'sharp';

// A thumbnail is optional. The validated original remains the deliverable.
export async function previewImage(bytes:Uint8Array){
 try{
  return await sharp(bytes,{limitInputPixels:40_000_000}).rotate()
   .resize({width:384,height:384,fit:'inside',withoutEnlargement:true})
   .webp({quality:76}).toBuffer();
 }catch{return null;}
}
