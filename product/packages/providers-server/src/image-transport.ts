type ImageRoute = {baseUrl:string; imageTransport?:string};
const hosts = new Map<string,string>([
  ...['toapis.cn','toapis.com','api.toapis.cn','api.toapis.com'].map(host => [host,'toapis-async'] as const),
  ...['api.berthrelay.online','api.gptcoming.cn'].map(host => [host,'br-async'] as const),
]);

export function imageTransport(config:ImageRoute):string {
  if (config.imageTransport && config.imageTransport !== 'auto') return config.imageTransport;
  try { return hosts.get(new URL(config.baseUrl).hostname) ?? 'openai-images'; }
  catch { return 'openai-images'; }
}

// BR documents pixel dimensions for GPT Image. Keep each edge divisible by 16
// and fit the selected tier inside the provider's 8,294,400 pixel budget.
export function brImageSize(ratio:string,resolution:string):string {
  const [w,h] = ratio.split(':').map(Number);
  const tier = ({'1K':1024,'2K':2048,'4K':3840} as Record<string,number>)[resolution];
  if (!/^\d{1,5}:\d{1,5}$/.test(ratio) || !w || !h || !tier || Math.max(w/h,h/w)>3)
    throw Object.assign(new Error('IMAGE_MODEL_SETTING_UNSUPPORTED'),{code:'IMAGE_MODEL_SETTING_UNSUPPORTED',diagnostic:{dispatch:'not_sent',stage:'image_request'}});
  const aspect = Math.max(w/h,h/w);
  let long = Math.floor(Math.min(Math.max(tier, Math.sqrt(655360*aspect)),Math.sqrt(8294400*aspect))/16)*16;
  let short = Math.round(long/aspect/16)*16;
  if (short*long>8294400) short-=16;
  if (short*long<655360) { long+=16; short=Math.round(long/aspect/16)*16; }
  return w>=h ? long+'x'+short : short+'x'+long;
}
