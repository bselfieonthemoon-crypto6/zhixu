import sharp from 'sharp';
import {MAX_IMAGE} from '@zhixu/providers-server';
import type {WorkflowImage} from './index';

/** Keep all four edges when the supplier ignores a square image request. */
export async function squareSwatch(image: WorkflowImage): Promise<WorkflowImage> {
  const metadata = await sharp(image.bytes).metadata();
  if (!metadata.width || !metadata.height) throw new Error('小样图片尺寸无效');
  if (metadata.width === metadata.height) return image;
  const side = Math.min(4096, Math.max(metadata.width, metadata.height));
  const canvas = (size: number) => sharp(image.bytes)
    .autoOrient().flatten({background: '#ffffff'})
    .resize(size, size, {fit: 'contain', position: 'centre', background: '#ffffff'});
  const png=await canvas(side).png().toBuffer();
  if(png.length<=MAX_IMAGE)return {...image,bytes:png,mime:'image/png'};
  // Preserve the selected canvas even when a dense sample needs a compact format.
  const webp=await canvas(side).webp({quality:92}).toBuffer();
  if(webp.length<=MAX_IMAGE)return {...image,bytes:webp,mime:'image/webp'};
  return {...image,bytes:await canvas(side).webp({quality:75}).toBuffer(),mime:'image/webp'};
}
