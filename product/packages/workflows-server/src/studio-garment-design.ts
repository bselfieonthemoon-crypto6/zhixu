import type {TaskSpec} from '@zhixu/contracts';
import {ApiError} from '@zhixu/contracts';

export function seriesItemBriefs(parameters:TaskSpec['parameters']) {
  const briefs = new Map<string,string>();
  const selected = String(parameters.garments ?? '').split(',');
  for (const row of String(parameters.itemBriefs ?? '').split('\n').map(s => s.trim()).filter(Boolean)) {
    const match = /^([^：:]+)[：:](.+)$/u.exec(row);
    const garment = match?.[1]?.trim();
    const brief = match?.[2]?.trim();
    if (!garment || !selected.includes(garment) || !brief || brief.length > 300 || briefs.has(garment)) {
      throw new ApiError('INVALID_WORKFLOW','逐款要求须对应已选单品，每款最多填写一条、300字以内',400);
    }
    briefs.set(garment,brief);
  }
  return briefs;
}

const boardThemes:Record<string,string> = {
  色彩趋势:'让色卡占主要区域，按主色、辅色、点缀色排序，搭配一个体现用色比例的造型。',
  面料组合:'让面料小样占主要区域，用不同尺度表现表面肌理，旁边展示它对应的服装部位。',
  风格主题:'围绕一张主题主图，排列与之呼应的服装廓形、局部造型和用色依据。',
  季节灵感:'从季节场景发展出层搭与廓形，再用面料外观和色卡解释搭配关系。',
};
const blends:Record<string,string> = {
  结构嫁接:'提取参考款一处裁片或部件结构，对齐主体相应的接缝、开合和活动位置。',
  面料置换:'只转移参考的表面肌理、光泽和垂感，按主体的衣片边界改变材质。',
  元素点缀:'只取一个可辨识的装饰元素，控制大小和朝向，表现它与衣面的固定方式。',
  风格融合:'将参考款的比例节奏与造型语言转译到主体，维持单一视觉重点。',
};

export function garmentDesignDirections(s:TaskSpec, label:string):string[] {
  const p = s.parameters;
  switch (s.toolId) {
    case 'moodboard':
      return [boardThemes[String(p.theme)]!,
        ...s.inputs.filter(i => ['paletteReference','materialReference'].includes(i.role)).map(input =>
          '图'+(s.inputs.indexOf(input)+1)+(input.role==='paletteReference'?'只作配色依据，提取可见色彩应用于造型。':'只作面料外观依据，取纹理小样并联系适用衣片。'))];
    case 'category-transfer':
      return ['先构建所选目标单品的穿脱、受力与活动结构。指定源元素在目标上缺少同名部位时，转译其形状、分割或收边到对应功能部位。只展示目标单品。',
        ...(s.inputs.some(i=>i.role==='targetBlock')?['目标基础款决定轮廓与开合，设计源图只提供选定的迁移元素。']:[])];
    case 'style-blend':
      return [blends[String(p.blendMode)]!, ...(p.blendScope && p.blendScope!=='按融合方式决定'?
        ['只在'+p.blendScope+'执行指定融合，其余衣片沿用主体款。']:[])];
    case 'series-design': {
      const brief=seriesItemBriefs(p).get(label);
      return brief?['本款专属要求：'+brief]:[];
    }
    case 'inspiration':
      return p.developmentAxis && p.developmentAxis!=='按创作描述'?
        ['重点探索'+p.developmentAxis+'；在该方向仅改变未锁定部分，已锁定部位以其邻接衣片呼应。']:[];
    case 'lineart-extract':
      if(p.lineDetail==='仅外轮廓')return ['只描最外侧边界，各闭合衣件分别成形。省略内部接缝、扣件、纹样和明线。'];
      if(p.lineDetail==='含可见明线与辅料')return ['外轮廓用较粗实线，结构线用细实线，能辨认的明线用短虚线，辅料按实图位置和数量绘制。'];
  }
  return [];
}
