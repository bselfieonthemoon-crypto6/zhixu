import type {WorkflowPart,WorkflowRequest} from './index';
import type {OriginalImage} from './original-runtime';

export function revisionFabricRequest(
 garment:OriginalImage, style:OriginalImage|undefined, fabric:OriginalImage, brief:string, strictSources=false,
):WorkflowRequest {
 const references=[
  {input:garment,caption:style
   ? 'IMAGE 1 — ORIGINAL GARMENT. Use it as the garment being revised; image 2 determines the new construction and image 3 determines the fabric.'
   : 'IMAGE 1 — GARMENT STYLE AND CONSTRUCTION. Preserve its garment type, silhouette, neckline, sleeves, lengths, cutting, panel layout, seams and closures exactly.'},
  ...(style?[{input:style,caption:'IMAGE 2 — TARGET GARMENT STYLE ONLY. Follow its silhouette, proportions, collar, sleeve shape, panels and closures. Ignore its colors, prints, fiber appearance, person and setting.'}]:[]),
  {input:fabric,caption:`IMAGE ${style?3:2} — FIXED FABRIC. Match the visible swatch ground color, print colors, motif shape, repeat scale and orientation, weave or knit structure, surface texture, sheen, thickness and drape. Use this material for the garment fabric; ignore any garment shape, swatch edges, background or objects in this image.`},
 ];
 const instruction='Produce a single finished garment photograph in clean fashion-catalog lighting. Apply the fixed fabric over the garment panels, following their seams, grain and folds. Keep trims and hardware distinct from the fabric. Show only the finished garment.';
 const images=references.map(({input})=>({mime:input.mimeType,bytes:Buffer.from(input.data,'base64')}));
 const parts:WorkflowPart[]=[{text:instruction}];
 references.forEach(({caption},index)=>parts.push({text:caption},{image:images[index]}));
 if(brief)parts.push({text:(strictSources?'工艺与保留要求只补充未被参考图指定的细节，不能覆盖款式结构、面料颜色或织纹来源：':'本次改款的工艺与保留要求：')+brief+'。在上述版型与固定面料的分工内落实，输出图中不绘制说明文字。'});
 return {
  prompt:parts.flatMap(part=>'text' in part?[part.text]:[]).join('\n'),
  parts,images,generationConfig:{responseModalities:['TEXT','IMAGE']},
 };
}
