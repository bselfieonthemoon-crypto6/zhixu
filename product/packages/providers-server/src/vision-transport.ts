/** Select only formats supported by this Chat Completions model family. */
export function visionResponseFormat(model:string,schema:any,jsonRequested:boolean){
 if(/^deepseek(?:[-/]|$)/i.test(model)){
  return schema||jsonRequested?{type:'json_object'}:undefined;
 }
 return schema?{type:'json_schema',json_schema:{name:'workflow_analysis',strict:false,schema}}:jsonRequested?{type:'json_object'}:undefined;
}

/** Safe structure only: never persist upstream messages, content, URLs or credentials. */
export function visionResponseDiagnostic(parsed:any){
 const message=parsed?.choices?.[0]?.message,content=message?.content;
 const finish=parsed?.choices?.[0]?.finish_reason;
 return {stage:'vision_response',choiceCount:Array.isArray(parsed?.choices)?parsed.choices.length:0,
  contentType:content===null?'null':Array.isArray(content)?'array':typeof content,
  finishReason:['stop','length','content_filter','tool_calls','function_call'].includes(finish)?finish:'other',
  hasProviderError:!!parsed?.error};
}
export function visionText(parsed:any):string|undefined{
 if(parsed?.error)return undefined;
 const content=parsed?.choices?.[0]?.message?.content;
 if(typeof content==='string')return content.trim()?content:undefined;
 if(Array.isArray(content)&&content.length&&content.every(p=>p?.type==='text'&&typeof p.text==='string')){
  const text=content.map(p=>p.text).join('');return text.trim()?text:undefined;
 }
 return undefined;
}

/** An object envelope adapts array-root contracts to JSON-object-only providers. */
export function visionEnvelopeSchema(model:string,schema:any){
 return /^deepseek(?:[-/]|$)/i.test(model)&&schema?.type==='array'
  ?{type:'object',properties:{result:schema},required:['result'],additionalProperties:false}:undefined;
}

/** Explicit operator policy; absent configuration keeps the provider's reasoning default. */
export function visionRuntimeControls(model:string,explicitMaxTokens:unknown){
 if(!/^deepseek(?:[-/]|$)/i.test(model))return {};
 const effort=process.env.PROVIDER_DEEPSEEK_REASONING_EFFORT;
 if(effort!==undefined&&!['none','low','high','max','provider_default'].includes(effort))throw new Error('INVALID_VISION_REASONING_CONFIG');
 const raw=process.env.PROVIDER_DEEPSEEK_MAX_TOKENS;
 const cap=raw===undefined?undefined:Number(raw);
 if(cap!==undefined&&(!Number.isSafeInteger(cap)||cap<256||cap>65536))throw new Error('INVALID_VISION_TOKEN_CONFIG');
 return {...(effort&&effort!=='provider_default'?{reasoning_effort:effort}:{}),...(explicitMaxTokens===undefined&&cap!==undefined?{max_tokens:cap}:{})};
}

export function visionStreamEnabled(model:string){
 const value=process.env.PROVIDER_DEEPSEEK_STREAM;
 if(value!==undefined&&value!=='true'&&value!=='false')throw new Error('INVALID_VISION_STREAM_CONFIG');
 return /^deepseek(?:[-/]|$)/i.test(model)&&value==='true';
}

/** Accept one complete Markdown JSON fence, never prose, partial JSON or repaired data. */
export function normalizeVisionJson(text:string):string {
 const trimmed=text.replace(/^\uFEFF/,'').trim();
 const fence=/^```(?:json)?[ \t]*\r?\n([\s\S]*?)\r?\n```$/i.exec(trimmed);
 return fence?fence[1].trim():trimmed;
}
