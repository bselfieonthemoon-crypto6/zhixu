import sharp from 'sharp';
import type {TaskSpec} from '@zhixu/contracts';
import {STUDIO_COLOR_PRESETS} from '@zhixu/contracts';
import type {WorkflowImage} from './index';

type RGB = [number, number, number];
const clamp = (n: number, low: number, high: number) => Math.max(low, Math.min(high, n));

function describeColor(label: string, rgb: RGB) {
  const peak = Math.max(...rgb);
  const cmyk = [...rgb.map(channel => peak ? Math.round(100 * (1 - channel / peak)) : 0), Math.round(100 * (1 - peak / 255))];
  return {label, hex: '#' + rgb.map(x => x.toString(16).padStart(2,'0')).join('').toUpperCase(), rgb, cmyk};
}

function related(rgb: RGB, scheme: string) {
  const [r,g,b] = rgb.map(x => x / 255);
  const max = Math.max(r,g,b), min = Math.min(r,g,b), delta = max - min;
  const light = (max + min) / 2;
  const saturation = delta ? delta / (1 - Math.abs(2 * light - 1)) : 0;
  const hue = !delta ? 0 : 60 * (max === r ? (g-b)/delta : max === g ? 2+(b-r)/delta : 4+(r-g)/delta);
  const offsets = scheme === '互补色' ? [180] : scheme === '邻近色' ? [30,-30] : [15,-15];
  return offsets.map(offset => {
    const l = scheme === '同色系' ? clamp(light+offset/100, .1, .95) : Math.min(light,.8);
    const s = scheme === '同色系' ? saturation : Math.max(saturation,.3);
    const a = s*Math.min(l,1-l);
    const channels = [0,8,4].map(n => {
      const k = (n + (hue+(scheme==='同色系'?0:offset)+720)%360 / 30)%12;
      return Math.round(255*(l-a*Math.max(-1, Math.min(k-3,9-k,1))));
    }) as RGB;
    return describeColor(scheme, channels);
  });
}

// A uniform studio backdrop typically connects to the outer frame. Only discard
// that connected region; swatches entirely filled by one tone must retain it.
function studioBackground(data:Buffer,width:number,height:number):Uint8Array|undefined {
  if(width<3 || height<3)return;
  const edge:number[]=[];
  for(let x=0;x<width;x++)edge.push(x,(height-1)*width+x);
  for(let y=1;y<height-1;y++)edge.push(y*width,y*width+width-1);
  const median=(channel:number)=>edge.map(pixel=>data[pixel*4+channel]!).sort((a,b)=>a-b)[Math.floor(edge.length/2)]!;
  const key=[median(0),median(1),median(2)];
  const matches=(pixel:number)=>data[pixel*4+3]!>=245 && key.every((v,c)=>Math.abs(data[pixel*4+c]!-v)<=15);
  const seeds=edge.filter(matches);
  if(seeds.length<edge.length*.75)return;
  const pixels=width*height,seen=new Uint8Array(pixels),queue:number[]=[];
  const visit=(pixel:number)=>{if(!seen[pixel]&&matches(pixel)){seen[pixel]=1;queue.push(pixel);}};
  seeds.forEach(visit);
  for(let i=0;i<queue.length;i++){
    const pixel=queue[i]!;
    if(pixel%width>0)visit(pixel-1);
    if(pixel%width<width-1)visit(pixel+1);
    if(pixel>=width)visit(pixel-width);
    if(pixel+width<pixels)visit(pixel+width);
  }
  if(queue.length>=pixels*.98 || queue.length<pixels*.08)return;
  return seen;
}

async function extractPalette(input: WorkflowImage, parameters: TaskSpec['parameters']) {
  const {data:bytes,info} = await sharp(input.bytes, {limitInputPixels: 40_000_000}).rotate()
    .resize({width:200, height:200, fit:'inside', withoutEnlargement:true})
    .toColourspace('srgb').ensureAlpha().raw().toBuffer({resolveWithObject:true});
  const background=parameters.samplingArea==='包含整个画面' ? undefined : studioBackground(bytes,info.width,info.height);
  const bins = new Map<number,{count:number,sums:RGB}>();
  for (let i=0; i<bytes.length; i+=4) {
    if (bytes[i+3] < 64 || background?.[i/4]) continue;
    const bin = ((bytes[i]&252)<<16) | ((bytes[i+1]&252)<<8) | (bytes[i+2]&252);
    let bucket = bins.get(bin);
    if (!bucket) { bucket={count:0,sums:[0,0,0]}; bins.set(bin,bucket); }
    bucket.count++;
    for(let k=0;k<3;k++)bucket.sums[k]+=bytes[i+k]!;
  }
  if (!bins.size) throw Error('图片完全透明，请选择有可见颜色的图片');
  const samples = [...bins.values()].sort((a,b) => b.count-a.count)
    .map(({count,sums})=>({count,rgb:sums.map(v=>Math.round(v/count)) as RGB}));
  const ranked = samples.map(sample=>sample.rgb);
  const count = clamp(Number(parameters.colorCount ?? 5),3,12);
  const selected: RGB[] = [];
  for (const rgb of ranked) {
    if (selected.every(other => rgb.reduce((d,v,k) => d+(v-other[k])**2,0) >= 1600)) selected.push(rgb);
    if (selected.length >= count) break;
  }
  for (const rgb of ranked) {
    if (selected.length >= count) break;
    if (!selected.includes(rgb)) selected.push(rgb);
  }
  const counts = selected.map(() => 0);
  let total = 0;
  for (const {rgb,count:frequency} of samples) {
    let nearest = 0, distance = Infinity;
    selected.forEach((color, index) => {
      const candidate = color.reduce((sum, channel, k) => sum + (channel - rgb[k]!) ** 2, 0);
      if (candidate < distance) { distance = candidate; nearest = index; }
    });
    counts[nearest] += frequency;
    total += frequency;
  }
  const colors = selected.map((rgb,i) => ({rgb, count:counts[i]!}))
    .sort((a,b) => b.count-a.count)
    .map(({rgb,count},i) => ({...describeColor(['主色','辅色','点缀色'][i] ?? '色彩 '+(i+1),rgb),
      sharePercent:Math.round(1000*count/total)/10}));

  const scheme = String(parameters.scheme ?? '原图色卡');
  const analysis = {colors, suggestions: scheme === '原图色卡' ? [] : related(colors[0]!.rgb,scheme)};
  return {bytes:Buffer.from(JSON.stringify(analysis)), mime:'application/json', metadata:{analysis}};
}

async function colorAdjust(input: WorkflowImage, parameters: TaskSpec['parameters']) {
  const presets: Record<string, readonly number[]> = STUDIO_COLOR_PRESETS;
  const preset = presets[String(parameters.filter)] ?? [0,0,0,0,0];
  const [brightness,contrast,saturation,hue,temperature] = ['brightness','contrast','saturation','hue','temperature']
    .map((key,i) => clamp(preset[i]+Number(parameters[key] ?? 0),key === 'hue' ? -180 : -100,key === 'hue' ? 180 : 100));
  const angle = hue*Math.PI/180, sat = 1+saturation/100;
  const cos = Math.cos(angle)*sat, sin = Math.sin(angle)*sat, gain = 1+contrast/100;
  const luminance = [.213,.715,.072], rotation = [[-.213,-.715,.928],[.143,.14,-.283],[-.787,.715,.072]];
  const warmth = [1+temperature*.004,1,1-temperature*.004];
  const matrix = rotation.map((row,i) => row.map((coef,j) =>
    (luminance[j]+((i===j ? 1 : 0)-luminance[j])*cos+coef*sin)*gain*(1+brightness/100)*warmth[i]));
  const offset = 127.5*(1-gain);
  const {data,info} = await sharp(input.bytes,{limitInputPixels:40_000_000}).rotate().toColourspace('srgb').ensureAlpha().raw().toBuffer({resolveWithObject:true});
  for (let i=0;i<data.length;i+=4) {
    const r=data[i], g=data[i+1], b=data[i+2];
    for (let channel=0;channel<3;channel++) {
      const m=matrix[channel];
      data[i+channel]=clamp(Math.round(m[0]*r+m[1]*g+m[2]*b+offset),0,255);
    }
  }
  const bytes=await sharp(data,{raw:info}).png().toBuffer();
  return {bytes,mime:'image/png'};
}

export async function runStudioPixelTool(spec: TaskSpec, source: WorkflowImage): Promise<WorkflowImage & {metadata?:Record<string, unknown>}> {
  if (spec.toolId === 'palette-extract') return extractPalette(source,spec.parameters);
  if (spec.toolId === 'color-adjust') return colorAdjust(source,spec.parameters);
  throw Error('不支持的像素处理工具');
}
