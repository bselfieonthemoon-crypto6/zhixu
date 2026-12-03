import {defaultCovers,storeToolCover} from './tool-covers.js';
import {STUDIO_TOOL_PAGES} from '@zhixu/contracts';
import {pool,tx,type DB} from '@zhixu/db';
import {z} from 'zod';
import {audit,fail} from './security.js';

const text = (max:number) => z.string().trim().min(1).max(max);
const entrySchema = z.object({cover:z.string().regex(/^[a-f0-9]{64}$/).nullable().optional(),coverUpload:z.string().min(1).max(2800000).optional(),id:text(64),name:text(60),summary:text(160),description:text(1000),searchAliases:z.array(text(60)).max(80).optional()}).strict();
const categorySchema = z.object({id:text(80),name:text(60),tools:z.array(entrySchema).max(250)}).strict();
type Category = z.infer<typeof categorySchema>;
type Entry = z.infer<typeof entrySchema>;
const changeSchema = z.object({revision:z.number().int().nonnegative(),categories:z.array(categorySchema).min(1).max(100)}).strict();
export const directoryParents:Readonly<Record<string,string>> = {knit:'revision','local-redesign':'region','angle-display':'photo','virtual-fitting':'dynamic-tryon'};
const key = 'creation-tool-directory';

const originalTools: (Entry & {category:string})[] = [
  {id:'revision',category:'设计与改款',name:'服装改款',summary:'全品类 / 毛织改款',description:'上传原款并按改款方向延展多种设计方案。'},
  {id:'sketch',category:'设计与改款',name:'手绘融合',summary:'手绘稿 → 面料效果图',description:'从服装线稿生成成衣效果，可搭配面料与模特参考。'},
  {id:'recolor',category:'设计与改款',name:'改色',summary:'款式图 → 配色方案',description:'按色系、智能搭配或吸管取色替换指定衣物颜色。'},
  {id:'elements',category:'设计与改款',name:'服装加元素',summary:'原款 → 元素改款图',description:'在原款结构上增加指定服装元素并保持整体版型。'},
  {id:'region',category:'设计与改款',name:'局部改款',summary:'选区 → 局部修改图',description:'在生成结果上框选区域并提交局部修改要求。'},
  {id:'swatch',category:'面料打样',name:'纱线织样',summary:'纱线 → 针织与梭织小样',description:'按来纱探索针织组合，或指定针织、梭织配方生成布片小样。'},
  {id:'tryon',category:'面料打样',name:'面料试穿',summary:'款式＋布样 → 上身图',description:'将布片小样贴合到服装原图，呈现上身效果。'},
  {id:'outfit',category:'商品搭配与拍摄',name:'单品搭配',summary:'单品 → 成套搭配图',description:'从原始单品生成成套搭配或同系列扩款。'},
  {id:'look',category:'商品搭配与拍摄',name:'模特LOOK',summary:'单品 → 模特图集',description:'将单品放置到模特、姿态和场景中，生成单张或整套Lookbook。'},
  {id:'white',category:'商品搭配与拍摄',name:'3D白底图',summary:'服装照 → 立体白底图',description:'从服装照片还原廓形、纹理和自然立体感，生成白底图。'},
  {id:'photo',category:'商品搭配与拍摄',name:'商品多视角拍摄',summary:'正背面 → 多视角图',description:'用正面、背面和细节参考图补齐商品实拍视角。'},
  {id:'production',category:'生产交付',name:'服装制单',summary:'款式图 → 打样单与生产单',description:'根据款式图整理尺码与工艺要求，核对后导出打样单和生产单。'},
];
const formerNames:Record<string,string[]> = {
 swatch:['布片小样'],tryon:['小样上身'],'dynamic-tryon':['动态试衣'],production:['板单与生产单','版单与生产单'],
};
const searchDefaults:Record<string,string[]> = {
 'revision':["设计师", "原款开发", "版型", "廓形", "设计提案", "颜色", "工艺", "全品类改款", "毛织改款", "毛衫", "针织设计", "组织", "纱线", "材质"],
 'sketch':["设计师", "草图", "线稿", "面料融合", "花型", "配色"],
 'recolor':["商品企划", "色卡", "换色", "撞色", "系列配色"],
 'elements':["设计师", "贴布", "口袋", "绣花", "纽扣", "元素部位"],
 'region':["局部改款", "框选修改", "局部重绘", "蒙版", "修改", "修图", "框选", "批注"],
 'swatch':["布片小样", "纱线", "针织横机", "梭织", "经纱", "纬纱", "编织", "布样", "打样师", "组织", "密度", "织片", "配纱", "工艺"],
 'tryon':["小样上身", "面料替换", "面料贴图", "换面料", "试布", "花型", "缩放", "上身", "设计师"],
 'outfit':["造型师", "买手", "陈列", "商品企划", "配套", "配色"],
 'look':["拍摄", "模特穿搭", "电商摄影", "型录", "lookbook", "造型师"],
 'white':["电商主图", "商品图", "静物", "3d", "立体", "去背景"],
 'photo':["多角度展示", "一键实拍图", "多视角拍摄", "电商摄影", "细节图", "实拍", "商品详情", "商品摄影"],
 'dynamic-tryon':['动态试衣','试穿','模特上身','服装上身','虚拟试衣','整套穿搭'],
 'production':["板单与生产单","版单与生产单","打样单","版单", "板单", "制单", "版师", "跟单", "工厂", "尺码表", "尺寸表", "技术包", "tech", "pack", "techpack", "POM", "工艺单", "订单"],
 'series-design':["系列扩款"],
};
function defaultCategories():Category[] {
 const groups = new Map<string,Category>();
 for(const {id,category,name,summary,description} of [...originalTools,...STUDIO_TOOL_PAGES]){
  if(directoryParents[id]) continue;
  const group = groups.get(category) ?? {id:'group-'+category,name:category,tools:[]};
  group.tools.push({...(defaultCovers[id]?{cover:defaultCovers[id]}:{}),id,name,summary,description,searchAliases:[...new Set(searchDefaults[id]??[])]});
  groups.set(category,group);
 }
 return [...groups.values()];
}
export const defaultDirectory = {revision:0,categories:defaultCategories()};
const defaults = defaultDirectory.categories;
const defaultEntries=directoryEntries(defaults);
const known = new Set(defaultEntries.keys());

// Keep published ordering while making newly shipped tools available on upgrades.
export async function readDirectory(db:DB|typeof pool=pool) {
 const {rows}=await db.query('SELECT config FROM runtime_settings WHERE key=$1',[key]);
 const config=rows[0]?.config as z.infer<typeof changeSchema>|undefined;
 if(!config)return {revision:0,categories:defaults};
 const categories:Category[]=config.categories.map(group=>({...group,tools:group.tools.filter(tool=>known.has(tool.id)).map(tool=>{
  const standard=defaultEntries.get(tool.id)!;
  const former=formerNames[tool.id]??[];
  const rename=tool.cover===undefined && former.includes(tool.name);
  if(tool.id==='dynamic-tryon'){
   return {...tool,cover:tool.cover===undefined?standard.cover:tool.cover,
    name:rename?standard.name:tool.name,
    summary:tool.summary==='服装与模特 → 试衣图'?standard.summary:tool.summary,
    description:tool.description==='根据模特体型与合身度生成服装试穿图。'?standard.description:tool.description,
    searchAliases:[...new Set([...(tool.searchAliases??[]),...(standard.searchAliases??[])])]};
  }
  return {...tool,
   ...(tool.cover===undefined && standard.cover ? {cover:standard.cover}:{}),
   name:rename?standard.name:tool.name,
   summary:rename && tool.id==='production' && tool.summary==='款式 → 尺寸单与订单'?standard.summary:tool.summary,
   searchAliases:rename?[...new Set([...(tool.searchAliases??standard.searchAliases??[]),...former])]:tool.searchAliases??standard.searchAliases,
  };
 })}));
 const assigned=new Set(categories.flatMap(g=>g.tools.map(t=>t.id)));
 for(const group of defaults){
  const added=group.tools.filter(t=>!assigned.has(t.id));
  if(!added.length)continue;
  const target=categories.find(g=>g.id===group.id)??categories.find(g=>g.name===group.name);
  if(target)target.tools.push(...added);
  else categories.push({...group,tools:added});
 }
 return {revision:config.revision,categories};
}
export function directoryEntries(categories:Category[]) {
 return new Map(categories.flatMap(g=>g.tools.map(t=>[t.id,{...t,category:g.name}] as const)));
}
export function directoryEntry(entries:ReturnType<typeof directoryEntries>,id:string){
 return entries.get(directoryParents[id]??id);
}
export function publishedDirectory(directory:typeof defaultDirectory, visible:ReadonlySet<string>) {
 const categories=directory.categories.map(group=>({...group,tools:group.tools.flatMap(tool=>{
  const executionIds=[tool.id,...Object.keys(directoryParents).filter(id=>directoryParents[id]===tool.id)];
  const entryId=executionIds.find(id=>visible.has(id));
  return entryId ? [{...tool,entryId}] : [];
 })})).filter(group=>group.tools.length);
 return {revision:directory.revision,aliases:directoryParents,categories};
}
export async function saveDirectory(actor:string, body:unknown){
 const {revision,categories}=changeSchema.parse(body);
 const ids=categories.flatMap(g=>g.tools.map(t=>t.id));
 if(new Set(categories.map(g=>g.id)).size!==categories.length||new Set(categories.map(g=>g.name)).size!==categories.length)
  fail('INVALID_DIRECTORY',400,'类目名称和标识必须唯一');
 if(ids.length!==known.size||new Set(ids).size!==known.size||ids.some(id=>!known.has(id)))
  fail('INVALID_DIRECTORY',400,'每个目录工具必须且只能属于一个类目，请重新加载目录');
 return tx(async c=>{
  await c.query('SELECT pg_advisory_xact_lock(hashtext($1))',[key]);
  const current=await readDirectory(c);
  if(current.revision!==revision)fail('DIRECTORY_CHANGED',409,'工具目录已被其他运营人员更新，请关闭编辑窗口并刷新后重试');
  const prior=directoryEntries(current.categories);
  for(const group of categories)for(const tool of group.tools){
   if(tool.coverUpload){
    tool.cover=await storeToolCover(c,tool.coverUpload);
    delete tool.coverUpload;
   }else if(tool.cover===undefined)tool.cover=prior.get(tool.id)?.cover;
   else if(tool.cover!==null && tool.cover!==prior.get(tool.id)?.cover && tool.cover!==defaultCovers[tool.id])fail('INVALID_COVER',400,'请重新上传工具示例图');
  }
  const next={revision:revision+1,categories:categories.map(g=>({...g,tools:g.tools.map(t=>{
   const previous=prior.get(t.id)!;
   return {...t,searchAliases:t.searchAliases??previous.searchAliases??[]};
  })}))};
  await c.query('INSERT INTO runtime_settings(key,config) VALUES($1,$2) ON CONFLICT(key) DO UPDATE SET config=excluded.config,updated_at=now()',[key,next]);
  await audit(c,actor,'prices.publish',key,'tool-directory','发布创作工具目录');
  return next;
 });
}
