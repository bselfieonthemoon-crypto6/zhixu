import sharp from 'sharp';
export async function visionImage(model:string,image:{bytes:Uint8Array;mime:string}){
 const encoding=process.env.PROVIDER_DEEPSEEK_IMAGE_ENCODING;
 if(!/^deepseek(?:[-/]|$)/i.test(model)||encoding===undefined||encoding==='original')return image;
 if(encoding!=='jpeg95-444')throw new Error('INVALID_VISION_IMAGE_CONFIG');
 // Analysis transport only: retain dimensions and full color resolution. Original
 // upload, local file and image-generation references are never overwritten.
 const bytes=await sharp(image.bytes,{limitInputPixels:40_000_000}).flatten({background:'#fff'}).jpeg({quality:95,chromaSubsampling:'4:4:4'}).toBuffer();
 return {bytes,mime:'image/jpeg'};
}
