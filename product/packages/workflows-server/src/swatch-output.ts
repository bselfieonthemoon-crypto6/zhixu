import sharp from 'sharp';
import type {WorkflowImage} from './index';

const inputLimit = 12 * 1024 * 1024;

/** Keep all four edges when the supplier ignores a square image request. */
export async function squareSwatch(image: WorkflowImage): Promise<WorkflowImage> {
  const metadata = await sharp(image.bytes).metadata();
  if (!metadata.width || !metadata.height) throw new Error('小样图片尺寸无效');
  if (metadata.width === metadata.height) return image;
  const side = Math.min(4096, Math.max(metadata.width, metadata.height));
  const canvas = (size: number) => sharp(image.bytes)
    .autoOrient().flatten({background: '#ffffff'})
    .resize(size, size, {fit: 'contain', position: 'centre', background: '#ffffff'});
  const png = await canvas(side).png().toBuffer();
  if (png.length <= inputLimit) return {...image, bytes: png, mime: 'image/png'};

  // Large photographic JPEG inputs can expand into multi-megabyte PNGs. Keep
  // the framed result usable in the next workbench's 12 MiB cloud input slot.
  const webp = await canvas(side).webp({quality: 92}).toBuffer();
  if (webp.length <= inputLimit) return {...image, bytes: webp, mime: 'image/webp'};
  const compact = await canvas(Math.min(side, 2048)).webp({quality: 90}).toBuffer();
  return {...image, bytes: compact, mime: 'image/webp'};
}
