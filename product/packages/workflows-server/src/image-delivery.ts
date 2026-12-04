import sharp,{type Sharp} from 'sharp';
import {MAX_IMAGE,MAX_OUTPUT_IMAGE} from '@zhixu/providers-server';
import type {WorkflowImage} from './index.js';

export async function encodeLossless(image:Sharp,limitCode:string):Promise<WorkflowImage>{
 const png=await image.png().toBuffer();
 if(png.length<=MAX_IMAGE)return {mime:'image/png',bytes:png};
 const webp=await sharp(png).webp({lossless:true}).toBuffer();
 if(webp.length<=MAX_OUTPUT_IMAGE&&webp.length<png.length)return {mime:'image/webp',bytes:webp};
 if(png.length<=MAX_OUTPUT_IMAGE)return {mime:'image/png',bytes:png};
 throw Object.assign(new Error('无损交付超过图片大小上限'),{code:limitCode});
}
