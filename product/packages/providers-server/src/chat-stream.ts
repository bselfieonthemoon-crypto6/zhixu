import {StringDecoder} from 'node:string_decoder';
export class ChatStreamError extends Error{
 readonly code='PROVIDER_INVALID_RESPONSE';readonly diagnostic:Record<string,unknown>;
 constructor(reason:string){super('PROVIDER_INVALID_RESPONSE');this.diagnostic={stage:'vision_stream',reason};}
}
/** Incremental SSE decoder. Retains final answer text only, never reasoning content. */
export class ChatCompletionStream{
 private decoder=new StringDecoder('utf8');private pending='';private data:string[]=[];private text='';private finishReason:string|undefined;private complete=false;
 push(bytes:Buffer){if(this.complete)return true;this.pending+=this.decoder.write(bytes);let newline:number;
  while(!this.complete&&(newline=this.pending.indexOf('\n'))>=0){const line=this.pending.slice(0,newline).replace(/\r$/,'');this.pending=this.pending.slice(newline+1);if(line==='')this.event();else if(line.startsWith('data:'))this.data.push(line.slice(5).replace(/^ /,''));}
  return this.complete;
 }
 private event(){if(!this.data.length)return;const data=this.data.join('\n');this.data=[];if(data==='[DONE]'){if(this.finishReason!=='stop'||!this.text.trim())throw new ChatStreamError('incomplete_answer');this.complete=true;return;}
  let frame:any;try{frame=JSON.parse(data);}catch{throw new ChatStreamError('invalid_event_json');}
  if(frame?.error)throw new ChatStreamError('provider_error_event');
  if(!Array.isArray(frame?.choices))throw new ChatStreamError('invalid_event_shape');
  for(const choice of frame.choices){if(choice.index!==undefined&&choice.index!==0)continue;const content=choice.delta?.content;if(typeof content==='string')this.text+=content;else if(content!==undefined&&content!==null)throw new ChatStreamError('invalid_content');if(choice.finish_reason!==undefined&&choice.finish_reason!==null)this.finishReason=choice.finish_reason;}
 }
 result(){if(!this.complete)throw new ChatStreamError('stream_ended_before_done');return {choices:[{message:{role:'assistant',content:this.text},finish_reason:this.finishReason}]};}
}
