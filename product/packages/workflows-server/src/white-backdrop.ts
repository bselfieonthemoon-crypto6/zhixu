import sharp from 'sharp';
import type {WorkflowImage} from './index';

// Model renders often put 253–254 in a requested digital-white background.
// Only correct near-white pixels connected to the frame. Interior fabric
// highlights and the garment's shadows must survive the correction.
export async function finishWhiteBackdrop(image: WorkflowImage): Promise<WorkflowImage> {
  const {data, info} = await sharp(image.bytes, {limitInputPixels: 40_000_000})
    .rotate().flatten({background: '#ffffff'}).toColourspace('srgb').removeAlpha()
    .raw().toBuffer({resolveWithObject: true});
  const {width, height} = info;
  const available = new Uint8Array(width * height);
  for (let i = 0; i < available.length; i++) {
    const offset = i * 3;
    if (Math.min(data[offset]!, data[offset + 1]!, data[offset + 2]!) >= 251) available[i] = 1;
  }

  // Queue horizontal runs instead of all pixels of a large studio backdrop.
  const seeds: number[] = [];
  for (let x = 0; x < width; x++) seeds.push(x, (height - 1) * width + x);
  for (let y = 1; y < height - 1; y++) seeds.push(y * width, (y + 1) * width - 1);
  let changed = false;
  while (seeds.length) {
    const seed = seeds.pop()!;
    if (!available[seed]) continue;
    const row = Math.floor(seed / width) * width;
    let left = seed;
    while (left > row && available[left - 1]) left--;
    let above = false, below = false;
    for (let p = left; p < row + width && available[p]; p++) {
      available[p] = 0;
      const offset = p * 3;
      if (data[offset] !== 255 || data[offset + 1] !== 255 || data[offset + 2] !== 255) {
        data.fill(255, offset, offset + 3);
        changed = true;
      }
      const hasAbove = Boolean(available[p - width]);
      const hasBelow = Boolean(available[p + width]);
      if (hasAbove && !above) seeds.push(p - width);
      if (hasBelow && !below) seeds.push(p + width);
      above = hasAbove;
      below = hasBelow;
    }
  }
  // Transparent backgrounds also need a real, opaque white surface for export.
  if (!changed && !(await sharp(image.bytes).metadata()).hasAlpha) return image;
  const bytes = await sharp(data, {raw: {width, height, channels: 3}}).png().toBuffer();
  return {...image, bytes, mime: 'image/png'};
}
