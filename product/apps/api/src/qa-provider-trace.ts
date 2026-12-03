import {constants,openSync,closeSync,fstatSync,writeSync} from 'node:fs';
import type {ProviderTrace} from '@zhixu/providers-server';
// This hook is deliberately opt-in and scoped to one exact user.
export function qaProviderTrace(userId:string,env:NodeJS.ProcessEnv=process.env,jobId?:string):((trace:ProviderTrace)=>void)|undefined{
 const user=env.QA_PROVIDER_TRACE_USER,file=env.QA_PROVIDER_TRACE_FILE;
 if(!user||!file||user!==userId)return undefined;
 return trace=>{let fd:number|undefined;try{
  fd=openSync(file,constants.O_WRONLY|constants.O_APPEND|constants.O_CREAT|constants.O_NOFOLLOW,0o600);
  const stat=fstatSync(fd);if(!stat.isFile()||(stat.mode&0o077)!==0)throw new Error('unsafe trace file');
  writeSync(fd,JSON.stringify({...trace,at:new Date().toISOString(),...(jobId&&/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(jobId)?{jobId}:{})})+'\n');
 }catch{process.stderr.write('QA provider trace write failed\n');}finally{if(fd!==undefined)try{closeSync(fd);}catch{}}
 };
}
