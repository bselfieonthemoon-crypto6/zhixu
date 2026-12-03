import sharp from 'sharp';
import {randomUUID} from 'node:crypto';
import {setReferenceBroker} from './provider-references.js';
const pending=new Map<string,(url?:string)=>void>();
setReferenceBroker({
 create(image,deadline,attempt){
  return new Promise((resolve,reject)=>{
   const request=randomUUID();
   const finish=(url?:string)=>{
    if(!pending.delete(request))return;
    clearTimeout(timer);
    if(url)resolve(url);
    else reject(Object.assign(new Error('PROVIDER_REFERENCE_UNAVAILABLE'),{code:'PROVIDER_REFERENCE_UNAVAILABLE'}));
   };
   const timer=setTimeout(finish,15000);
   pending.set(request,finish);
   process.send!({type:'reference-create',request,image,deadline:deadline.getTime(),attempt},(err:Error|null)=>{if(err)finish();});
  });
 },
 release(attempt){if(process.connected)process.send!({type:'reference-release',attempt});}
});
sharp.cache({memory:16,files:0,items:16});sharp.concurrency(1);
// One job per child process: expensive image decoding/compositing never runs on the API event loop.
import {arena,put,putRecognition,run,setRecognitionSink,abortExecution} from './jobs.js';
import {pool} from '@zhixu/db';
let jobId='',owner='';
setRecognitionSink((job,recognition)=>{process.send?.({type:'recognition',job,recognition});});
process.on('message',async(message:any)=>{
 if(message.type==='reference-result'){pending.get(message.request)?.(message.url);return;}
 if(message.type==='cancel'){abortExecution(jobId,owner);return;}
 if(message.type!=='start'||jobId)return;
 jobId=message.job;owner=message.owner;
 try{for(const [key,image]of message.inputs)put(jobId,key,image);if(message.recognition)putRecognition(jobId,message.recognition);await run(jobId);process.send?.({type:'done'});}
 catch{process.send?.({type:'error',code:'WORKER_EXECUTION_FAILED'});}
 finally{arena.clear();await pool.end();process.disconnect();}
});
process.on('disconnect',()=>{if(jobId)abortExecution(jobId,owner);setTimeout(()=>process.exit(1),1000).unref();});
