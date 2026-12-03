import {imageTransport,brImageSize} from './image-transport.js';
import {imageSize} from './protocol.js';

type Route = {baseUrl:string; imageModel?:string; imageTransport?:string};

function officialImageModel(config:Route):string|undefined {
 if(config.imageTransport==='toapis-async' || !config.imageModel?.startsWith('gpt-image-'))return;
 const url=new URL(config.baseUrl);
 if(url.origin==='https://api.openai.com')return config.imageModel;
}

export function usesNativeImageResponse(config:Route):boolean {
 return officialImageModel(config)!==undefined;
}

function incompatible():never {
 throw Object.assign(new Error('图片模型无法按所选规格交付'),{
  code:'IMAGE_MODEL_SETTING_UNSUPPORTED',diagnostic:{stage:'image_request',dispatch:'not_sent'},
 });
}

export function outputSizeForModel(config:Route,ratio:string,resolution:string):string {
 if(imageTransport(config)==='br-async' && config.imageModel?.startsWith('gpt-image-'))return brImageSize(ratio,resolution);
 const size=imageSize(ratio,resolution),model=officialImageModel(config);
 if(!model)return size;
 if(/^gpt-image-1(?:\.5|-mini)?(?:-\d{4}-\d{2}-\d{2})?$/.test(model)){
  if(!['1024x1024','1536x1024','1024x1536'].includes(size))incompatible();
  return size;
 }
 if(!/^gpt-image-2(?:\.\d+-(?:sunburst|flare))?(?:-\d{4}-\d{2}-\d{2})?$/.test(model))return size;
 const [w,h]=size.split('x').map(Number) as [number,number];
 const [rw,rh]=ratio.split(':').map(Number) as [number,number];
 const aspect=rw/rh;
 if(aspect>3||aspect<1/3||Math.max(w,h)>3840)incompatible();
 const longer=Math.max(w,h),stretch=Math.max(aspect,1/aspect);
 const minimumLong=Math.max(longer,Math.sqrt(655360*stretch));
 for(let edge=Math.ceil(minimumLong/16)*16;edge<=3840;edge+=16){
  const other=Math.max(16,Math.round(edge/stretch/16)*16);
  const pixels=edge*other;
  if(pixels>8294400)break;
  if(pixels<655360 || edge/other>3)continue;
  const width=aspect>=1?edge:other,height=aspect>=1?other:edge;
  if(Math.abs(width/height/aspect-1)<=.02)return width+'x'+height;
 }
 return incompatible();
}

export function supportsQuotedSize(config:Route,settings:{aspectRatio:string;resolution:string}):boolean {
 // On auto the source shape becomes available after upload. The square at
 // quote time only rules out resolution tiers the model cannot deliver at all.
 try{outputSizeForModel(config,settings.aspectRatio==='auto'?'1:1':settings.aspectRatio,settings.resolution);return true;}
 catch(error){if((error as {code?:string}).code==='IMAGE_MODEL_SETTING_UNSUPPORTED')return false;throw error;}
}

export function checkNativeImageInputs(config:Route,prompt:string,referenceCount:number){
 if(officialImageModel(config) && (referenceCount>16 || [...prompt].length>32000))incompatible();
}
