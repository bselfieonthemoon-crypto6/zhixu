// These directions apply to companion pieces. The uploaded garment remains the colour reference.
const directions = {
  '同色层次': '从原款主色取同一色相，配套主件用一深一浅建立层次，靠织物质感分开相邻色块。',
  '邻近配色': '配套主件采用与原款相邻的色相，大面积保持相近饱和度。中性色原款可搭配一组彼此相邻的低饱和色。',
  '明暗对比': '让配套主件与原款形成清楚的明度对比。浅色原款搭深调，深色原款搭浅调，以成套轮廓读出对比。',
  '局部点色': '配套主件以中性中间调衬托原款，在一个小面积配件上使用明确的点色，使视觉重点集中。',
} as const;

export const outfitPaletteOptions = ['四组配色比较', ...Object.keys(directions)];

type StylingPlan = {sequence:number; title:string; brief:string; outfitBrief?:string};

export function applyOutfitPalette<T extends StylingPlan>(plan:T, choice:unknown, mode:string, locks:readonly string[], originalPalette:readonly string[]):T {
  if (typeof choice !== 'string' || !outfitPaletteOptions.includes(choice)) return plan;
  const names = Object.keys(directions) as (keyof typeof directions)[];
  const name = choice === '四组配色比较' ? names[(plan.sequence - 1) % names.length] : choice as keyof typeof directions;
  const series=mode==='series';
  const subject=series && !locks.includes('配色') ? '延展的新主件及配套' : '配套主件';
  const intent=series
    ? '以原款设计语言发展用户指定品类的新主件。'+(locks.includes('配色')?'新主件沿用原款配色，将本方向落实到新款的配套。':'将本方向落实到新款与配套。')
    : '原款外观保持不变，将本方向落实到用户指定的配套品类和鞋包。';
  const constraint=(series?'系列配色方向':'配套配色方向')+'「'+name+'」。'+intent+directions[name].replace('配套主件',subject)+'尊重用户指定颜色、风格、季节和锁定特征。';
  function apply(brief:string):string {
    const existing=originalPalette.find(value=>brief.includes(value));
    return existing ? brief.replace(existing,constraint) : brief+'\n'+constraint;
  }
  return {...plan, title:plan.title+' · '+name, brief:apply(plan.brief),
    ...(plan.outfitBrief ? {outfitBrief:apply(plan.outfitBrief)} : {})};
}
