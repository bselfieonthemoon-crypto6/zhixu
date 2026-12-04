import {ApiError, type TaskSpec} from '@zhixu/contracts';
import {z} from 'zod';
import {weaveGuide} from './weave-guide';
import type {WorkflowImage, WorkflowPart, WorkflowRequest} from './index';

const yarn = z.object({
  id:z.string().min(1).max(100), role:z.enum(['经纬共用','经纱','纬纱','主纱','伴纱','点缀纱']),
  stripeRows:z.number().int().min(1).max(100).optional(), thickness:z.enum(['按来纱','细线','中等','粗线']), ends:z.number().int().min(1).max(3)
}).strict();
const recipeSchema = z.object({
  method:z.enum(['针织','梭织']), structure:z.string(), pattern:z.string(),
  stitchesPer10Cm:z.number().positive().max(1000).optional(),
  rowsPer10Cm:z.number().positive().max(1000).optional(),
  warpDensity:z.number().positive().max(1000).optional(),
  weftDensity:z.number().positive().max(1000).optional(),
  yarns:z.array(yarn).min(1).max(6)
}).strict();
const weaves = {
  '平纹':'1/1一上一下，相邻经纱错开一个组织点。',
  '斜纹':'2/2斜纹，每纬错移一个组织点，细密交织点错位构成对角纹路。所有单根经纬纱仍是竖直或水平；禁止把斜线画成独立的粗辫子。',
  '经面缎纹':'五枚经面缎纹，纵向长经浮线覆盖正面，多数面积显经色，纬色只在分散交织点显露。'
};
const knits = {
  '平针':'正面沿纵向排列 V 形线圈。',
  '1×1 罗纹':'每列正针与一列反针交替，形成细窄纵棱。',
  '2×2 罗纹':'两列正针交替两列反针，沟槽与凸棱成对。',
  '桂花针':'正反针逐针、逐行交替错位，形成均匀颗粒。',
  '绞花':'在反针底上，成组线圈周期性交叉，绞花保持连续。'
};
const warpRoles = ['经纱','经纬共用'], weftRoles = ['纬纱','经纬共用'];
function invalid(reason:string):never { throw new ApiError('INVALID_PARAMETERS',reason,400); }
export function fabricRecipe(spec:TaskSpec) {
  let raw:unknown;
  try {raw=JSON.parse(String(spec.parameters.fabricRecipe));} catch {invalid('布片配方格式无效');}
  const result=recipeSchema.safeParse(raw);
  if(!result.success) invalid('请检查配纱、股数和密度');
  const r=result.data;
  const ids=new Set(r.yarns.map(y=>y.id));
  if(ids.size!==r.yarns.length || spec.inputs.length!==ids.size || spec.inputs.some(i=>i.role!=='yarns'||!ids.has(i.inputId)) || new Set(spec.inputs.map(i=>i.inputId)).size!==ids.size) invalid('配方必须与来纱图片一一对应');
  if(r.pattern!=='分色条纹' && r.yarns.some(y=>y.stripeRows!==undefined)) invalid('换色行数仅用于分色条纹');
  if(r.method==='梭织'){
    if(r.stitchesPer10Cm||r.rowsPer10Cm)invalid('针数与行数仅用于针织');
    if(!Object.prototype.hasOwnProperty.call(weaves,r.structure)||!['交织','经向条纹','纬向条纹','色织格纹'].includes(r.pattern)) invalid('请选择梭织组织和配色方式');
    const warp=r.yarns.filter(y=>warpRoles.includes(y.role)).length, weft=r.yarns.filter(y=>weftRoles.includes(y.role)).length;
    if(!warp||!weft||r.yarns.some(y=>!warpRoles.includes(y.role)&&!weftRoles.includes(y.role))) invalid('经向和纬向都需要分配纱线');
    if((['经向条纹','色织格纹'].includes(r.pattern)&&warp<2)||(['纬向条纹','色织格纹'].includes(r.pattern)&&weft<2)) invalid('形成色条的方向至少需要两种纱，可选经纬共用');
  }else{
    if(!Object.prototype.hasOwnProperty.call(knits,r.structure)||!['一起织','分色条纹','局部点缀'].includes(r.pattern)||r.warpDensity||r.weftDensity) invalid('针织配方无效');
    if(!r.yarns.some(y=>y.role==='主纱')||r.yarns.some(y=>!['主纱','伴纱','点缀纱'].includes(y.role))) invalid('至少指定一种主纱');
    if(r.pattern==='分色条纹'&&ids.size<2) invalid('分色条纹至少需要两种纱');
    if((r.pattern==='局部点缀')!==r.yarns.some(y=>y.role==='点缀纱')) invalid('局部点缀需要指定点缀纱');
  }
  return r;
}

type FabricRecipe = ReturnType<typeof fabricRecipe>;
export type ComparisonSample = {label:string; recipe:FabricRecipe; density:string};

export function comparisonSamples(spec:TaskSpec,strictSources=false):ComparisonSample[] {
  const base=fabricRecipe(spec);
  if(base.method!=='针织') invalid('对照打样仅适用于针织');
  const sample=(label:string, recipe:FabricRecipe, density='适中')=>({label,recipe,density});
  let candidates:ComparisonSample[];
  switch(spec.parameters.compareGoal){
    case '比较织法':
      candidates=['平针','1×1 罗纹','桂花针','2×2 罗纹','绞花'].map(structure=>sample(structure,{...base,structure}));
      break;
    case '比较松紧': {
      const recipe={...base};
      if(strictSources){
        delete recipe.stitchesPer10Cm;
        delete recipe.rowsPer10Cm;
      }
      candidates=['适中','紧密','疏松'].map(density=>sample(base.structure+' · '+density,recipe,density));
      break;
    }
    case '比较配纱': {
      const yarns=base.yarns;
      if(yarns.length<2 || base.pattern!=='一起织') invalid('比较配纱需要至少两种来纱并使用并织方式');
      const mixes:number[][]=[[0],[1],[0,1]];
      for(let i=2;i<yarns.length;i++) mixes.push([i],[0,i]);
      if(yarns.length>2) mixes.push(yarns.map((_,i)=>i));
      candidates=mixes.map(indices=>{
        const names=indices.map(i=>'Y'+(i+1)).join(' + ');
        return sample(names+(indices.length===1?' 单织':' 并织'),{...base,yarns:indices.map((index,i)=>({...yarns[index],role:i===0?'主纱':'伴纱'}))});
      });
      break;
    }
    default: invalid('请选择要比较的内容');
  }
  const offset=spec.parameters.compareOffset??0;
  if(typeof offset!=='number'||!Number.isInteger(offset)||offset<0||offset>=candidates.length) invalid('本组可对照的小样已用完，请切换比较目标');
  return candidates.slice(offset);
}

export async function fabricRequest(spec:TaskSpec,inputs:Map<string,WorkflowImage>,sample?:ComparisonSample,strictSources=false):Promise<WorkflowRequest>{
  const r=sample?.recipe??fabricRecipe(spec), woven=r.method==='梭织';
  const specs=JSON.parse(String(spec.parameters.yarnSpecs||'{}'));
  const notes=String(spec.parameters.notes||'');
  const sideCm=Number.parseFloat(String(spec.parameters.sampleSize));
  const densityHint=(density:number,axis:string)=>{
    const total=Number.isFinite(sideCm)?Math.round(sideCm*density):0;
    return '目标'+axis+'密 '+density+' 根/cm'+(total?'，整片'+axis+'纱约 '+total+' 根':'')+'；以全幅布片的重复尺度拍摄。';
  };
  const instructions=[
    '纺织打样，俯拍一块完整正面布片，四边入镜，白底均匀侧光，不出现线团、标尺、文字、拼图或服装。',
    '以实际'+spec.parameters.sampleSize+'整片为视野；细线在整片内应有大量细密重复，粗线在同尺寸内重复明显减少，不把细纱画成粗绳。',
    '若来纱照片取自成衣，只提取纱线颜色和表面特征，成衣轮廓、门襟与纽扣均不带入布片。',
    '保留各来纱照片的色相、捻纹和相对粗细；圈圈纱保留不规则纱圈、雪尼尔保留短密绒、扁带保留扁平折转、马海毛保留细毛羽与底层结构。',
    woven?'经纱严格沿画面上至下，纬纱左至右；纱线在交织点上下交错。'+weaves[r.structure as keyof typeof weaves]:'纬编针织，保持连续线圈，明确表现'+r.structure+'：'+knits[r.structure as keyof typeof knits],
    ({交织:'按配方经纬交织，多色同向逐根循环，同一种经纬用纱呈本色。',经向条纹:'经纱分色排列成竖条，纬序均匀。',纬向条纹:'纬纱分色排列成横条，经序均匀。',色织格纹:'经纬各自分色循环，交叠区按组织呈现混色，避免印花格。',一起织:'主纱伴纱同时喂入同一线圈，各股逐圈相伴。',分色条纹:'按来纱顺序循环换色：'+r.yarns.map((y,i)=>'图'+(i+1)+'织'+(y.stripeRows??4)+'行').join('、')+'。横条宽度依行数比例呈现。',局部点缀:'主纱伴纱构成底布；点缀纱仅间隔加入窄条，绝大部分底布保持主色。'} as Record<string,string>)[r.pattern],
    ...(r.stitchesPer10Cm?['目标横密 '+r.stitchesPer10Cm+' 针/10 cm；'+(Number.isFinite(sideCm)?'整片横向约 '+Math.max(1,Math.round(sideCm*r.stitchesPer10Cm/10))+' 针。':'')]:[]),
    ...(r.rowsPer10Cm?['目标纵密 '+r.rowsPer10Cm+' 行/10 cm；'+(Number.isFinite(sideCm)?'整片纵向约 '+Math.max(1,Math.round(sideCm*r.rowsPer10Cm/10))+' 行。':'')]:[]),
    ...(r.warpDensity?[ densityHint(r.warpDensity,'经')]:[]),
    ...(r.weftDensity?[ densityHint(r.weftDensity,'纬')]:[]),
    '设定了密度时，成衣微距参考中的线圈大小与放大倍率均不沿用。布面四周留均匀白边，同一尺寸的布样保持正方比例。',
    '同一材料注明的粗细优先；若未指定，以照片和来纱规格为准。只表现输入材料中存在的纤维特征。',
    ...(sample?[(!strictSources||spec.parameters.compareGoal==='比较松紧'
      ?'同批保持取景、光照、纱线比例和材质一致。布面松紧效果：'+sample.density+'。保持来纱粗细，以线圈长度与间隙表现松紧。'
      :'同批保持取景和光照一致。每张仅表现本方案采用的组织和来纱组合。')]:[]),
    ...(strictSources?[
      '上方配方决定组织、纱线角色与股数、纹样及密度；照片只提供所用来纱的色相和可见纤维表面。材料规格只辅助辨认来纱，不改变明确设定的配方。',
      ...(notes?['补充说明只细化未设定的外观，不更改配方、来纱和对照变量：'+notes]:[]),
    ]:[notes]),
  ].filter(Boolean);
  const parts:WorkflowPart[]=[{text:instructions.join('\n')}];
  const images:WorkflowImage[]=[];
  for(const [i,y] of r.yarns.entries()){
    const im=inputs.get(y.id)!; images.push(im);
    const ticket=specs[y.id];
    parts.push({text:'图'+(i+1)+'：'+[y.role,y.ends+'根',y.thickness,typeof ticket==='string'?ticket:ticket?.spec].filter(Boolean).join('，')},{image:im});
  }
  if(woven && r.warpDensity && r.weftDensity && Number.isFinite(sideCm)){
    const guide=await weaveGuide(r.structure,Math.max(1,Math.round(sideCm*r.warpDensity)),Math.max(1,Math.round(sideCm*r.weftDensity)));
    images.push(guide);
    parts.push({text:'末图是按目标经纬密度计算的全幅组织底图。以它为构图和组织尺度的底板，保持经纬方向、布片四边与微小重复，在此基础上赋予前面来纱的颜色和纤维质感。灰度仅区分经纬。'},{image:guide});
  }
  return {parts,images,prompt:parts.flatMap(p=>'text'in p?[p.text]:[]).join('\n'),aspectRatio:'1:1',outputTransport:'inline-image-v1',generationConfig:{responseModalities:['TEXT','IMAGE'],imageConfig:{aspectRatio:'1:1'}}};
}
