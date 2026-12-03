// Protocol v1 derives names and enum values from the unchanged original parser.
const FIELDS=['name','category','fit','sleeve','length','color','material','craft','uncertainties'];
const ENUM_FIELDS=['category','fit','sleeve','length'];
export function productionAnalysisTransport(original:{ANALYSIS_FIELDS:unknown;options:unknown}){
 const fields=original.ANALYSIS_FIELDS,enums=original.options as Record<string,unknown>;
 if(JSON.stringify(fields)!==JSON.stringify(FIELDS)||!enums||JSON.stringify(Object.keys(enums))!==JSON.stringify(ENUM_FIELDS)||Object.values(enums).some(values=>!Array.isArray(values)||!values.length||values.some(v=>typeof v!=='string'||!v)))throw new Error('INVALID_PRODUCTION_TRANSPORT_SCHEMA');
 return{profile:'production-analysis-v1' as const,schema:{type:'OBJECT',properties:Object.fromEntries(FIELDS.map(field=>[field,{type:'STRING',minLength:1,...(enums[field]?{enum:[...(enums[field] as string[])]}:{})}])),required:[...FIELDS],additionalProperties:true}};
}
export function verifyOriginalProductionAnalysis(original:{ANALYSIS_FIELDS:unknown;options:unknown;parseGarmentAnalysis:(text:string)=>unknown},text:string){
 try{original.parseGarmentAnalysis(text);return;}catch{
  let value:any;try{value=JSON.parse(text.trim().replace(/^```(?:json)?\s*/i,'').replace(/\s*```$/,''));}catch{throw Object.assign(new Error('PROVIDER_INVALID_JSON'),{code:'PROVIDER_INVALID_JSON',diagnostic:{stage:'content'}});}
  let path='$',reason='expected_object';
  if(value&&typeof value==='object'&&!Array.isArray(value))for(const field of FIELDS){if(typeof value[field]!=='string'||!value[field].trim()){path+='.'+field;reason=!Object.hasOwn(value,field)?'missing_required_property':typeof value[field]!=='string'?'expected_string':'string_length';break;}}
  if(path==='$'&&value&&typeof value==='object'&&!Array.isArray(value))for(const field of ENUM_FIELDS){if(!(original.options as Record<string,string[]>)[field].includes(String(value[field]).trim())){path+='.'+field;reason='enum_mismatch';break;}}
  throw Object.assign(new Error(`PROVIDER_SCHEMA_MISMATCH at ${path}: ${reason}`),{code:'PROVIDER_SCHEMA_MISMATCH',diagnostic:{transportProfile:'production-analysis-v1',errorPath:path,reason}});
 }
}
