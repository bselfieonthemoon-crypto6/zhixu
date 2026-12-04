import {STUDIO_TOOL_PAGES,type PriceRule,type ToolId} from '@zhixu/contracts';
import {operationRegistry,outputKind} from '@zhixu/workflows-server';

type RuleSource = 'explicit' | 'default' | 'legacy' | 'missing';

// Older price versions predate the separate gallery edit operation. Keep that
// lookup ahead of the tool default so quotes made from those versions agree.
export function resolveToolPrice(tool:ToolId,operation:string,rules:readonly PriceRule[]): {rule?:PriceRule;source:RuleSource} {
  const byOperation = (key:string) => rules.find(r => r.toolId===tool && r.operation===key);
  const exact = byOperation(operation);
  if (exact) return {rule:exact,source:'explicit'};
  if (tool==='elements' && operation==='preview_edit') {
    const previous = byOperation('preview_hd');
    if (previous) return {rule:previous,source:'legacy'};
  }
  if (operation==='retry' && STUDIO_TOOL_PAGES.some(page=>page.id===tool)) {
    const generation = byOperation('generate');
    if (generation) return {rule:generation,source:'legacy'};
  }
  const fallback = byOperation('*');
  return fallback ? {rule:fallback,source:'default'} : {source:'missing'};
}

export function customerPriceRules(rules:readonly PriceRule[]):PriceRule[] {
  return rules.map(rule=>outputKind(rule.toolId,rule.operation)==='analysis' && rule.unitPrice!=='0'
    ? {...rule,unitPrice:'0'} : rule);
}

const commonNames:Record<string,string> = {
  generate:'生成图片',append:'追加一批',retry:'重试此项',replace:'重新生成',redraw:'按说明重绘',
  analyze:'识别分析',refresh:'刷新设计建议',hd:'高清重绘',preview_hd:'生成记录 · 高清重绘',
  preview_edit:'生成记录 · 指令编辑',pose:'指定姿态',extend:'延展姿态',fill:'补齐缺项',
};

const generateNames:Record<string,string> = {
  ...Object.fromEntries(STUDIO_TOOL_PAGES.map(page=>[page.id,page.outputLabel])),
  revision:'生成改款方案',knit:'生成毛织改款',sketch:'生成手绘融合图',recolor:'生成改色图',
  elements:'生成元素改款图',region:'生成局部改款图',swatch:'生成布片小样',tryon:'生成小样上身图',
  white:'生成白底图',photo:'生成实拍图',look:'生成模特图',outfit:'生成搭配图',production:'生成单据分析草稿',
};

export function toolPricing(tool:ToolId,rules:readonly PriceRule[]) {
  return operationRegistry[tool].map(operation=>{
    const label = operation==='generate' ? generateNames[tool] : commonNames[operation] ?? operation;
    const unit = operation==='analyze' || operation==='refresh' ? '次' : outputKind(tool,operation)==='analysis' ? '份' : '张';
    const {rule,source}=resolveToolPrice(tool,operation,rules);
    const analysisOnly=outputKind(tool,operation)==='analysis';
    return {operation,label,unit,analysisOnly,unitPrice:rule && analysisOnly ? '0' : rule?.unitPrice??null,enabled:rule?.enabled??false,source};
  });
}
