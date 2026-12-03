import sharp from 'sharp';
import {originalImage,type OriginalImage} from './original-runtime';

// Only original upload roles are processed. Generated bases and history stay untouched.
const roles:Record<string,readonly string[]>={
 revision:['refImage','styleImage','materialImage'], knit:['refImage','styleImage','materialImage'],
 elements:['originalImage'], swatch:['yarns'], outfit:['source'],
 look:['garmentFront','garmentBack','garmentDetail','detailReferences','modelImage','sceneImage'], production:['image','back']
};
export async function uploadInput(tool:string,role:string,image:OriginalImage):Promise<OriginalImage>{
 if(!roles[tool]?.includes(role))return image;
 const input=Buffer.from(image.data,'base64');
 const meta=await sharp(input,{limitInputPixels:40_000_000}).metadata();
 const {width,height}=meta.autoOrient||{};if(!width||!height)throw new Error('图片尺寸无效');
 const limit=tool==='swatch'?1600:tool==='outfit'?2048:tool==='production'?1800:1024;
 const scale=Math.min(1,limit/(tool==='look'?width:Math.max(width,height)));
 const w=Math.max(1,Math.round(width*scale)),h=Math.max(1,Math.round(height*scale));
 let pipeline=sharp(input,{limitInputPixels:40_000_000}).rotate().resize(w,h,{fit:'fill'});
 let mime:string;
 if(['revision','knit','elements'].includes(tool)){mime='image/png';pipeline=pipeline.png();}
 else if(tool==='outfit'&&image.mimeType==='image/png'){mime='image/png';pipeline=pipeline.png();}
 else if(tool==='outfit'&&image.mimeType==='image/webp'){mime='image/webp';pipeline=pipeline.webp({quality:92});}
 else {mime='image/jpeg';pipeline=pipeline.flatten({background:tool==='look'||tool==='outfit'?'#000000':'#ffffff'}).jpeg({quality:tool==='look'?85:tool==='production'?88:92});}
 return originalImage(await pipeline.toBuffer(),mime,image.id);
}
