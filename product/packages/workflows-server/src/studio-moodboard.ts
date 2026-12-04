import {fileURLToPath} from 'node:url';
import sharp from 'sharp';
import type {WorkflowImage} from './index.js';
import {encodeLossless} from './image-delivery.js';

const boardFont=fileURLToPath(new URL('./board-font/ZhixuBoard.ttf',import.meta.url));
const themes:Record<string,string>={
 色彩趋势:'Color Trends',
 面料组合:'Fabric Combinations',
 风格主题:'Style Themes',
 季节灵感:'Seasonal Inspiration',
};

export async function titleMoodboard(artwork:WorkflowImage,theme:string,language:string):Promise<WorkflowImage>{
 const {width,height}=(await sharp(artwork.bytes).metadata()).autoOrient;
 const english=themes[theme]??themes.色彩趋势!;
 const chinese=Object.hasOwn(themes,theme)?theme:'色彩趋势';
 const title=language==='英文'?english:language==='中英文'?chinese+' / '+english:chinese;
 const edge=Math.min(width,height);
 const margin=Math.max(1,Math.round(edge*.05));
 const header=Math.max(1,Math.round(edge*.13));
 if(header<8||height<=header||width<=margin*2)return artwork;
 const availableWidth=width-margin*2;
 const fontSize=Math.max(1,Math.round(edge*.055));
 const text=await sharp({text:{
  text:'<span foreground="#263126">'+title+'</span>',
  font:'Zhixu Board '+fontSize,
  fontfile:boardFont,rgba:true,dpi:72,
 }}).png().toBuffer();
 const label=await sharp(text).resize({
  width:availableWidth,height:Math.round(header*.56),fit:'inside',withoutEnlargement:true,
 }).png().toBuffer({resolveWithObject:true});
 const graphic=await sharp(artwork.bytes).rotate().flatten({background:'#fff'})
  .resize(width,Math.max(1,height-header),{fit:'contain',background:'#fff'}).png().toBuffer();
 return encodeLossless(sharp({create:{width,height,channels:3,background:'#fff'}}).composite([
  {input:graphic,left:0,top:header},
  {input:label.data,left:margin,top:Math.floor((header-label.info.height)/2)},
 ]),'MOODBOARD_OUTPUT_TOO_LARGE');
}
