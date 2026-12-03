import {build} from './server.js';
import {pool} from '@zhixu/db';
import {requireProductionMasterKey} from './security.js';
requireProductionMasterKey();
const app=await build({migrateSchema:process.env.NODE_ENV!=='production'});
await app.listen({host:process.env.API_HOST??'127.0.0.1',port:Number(process.env.API_PORT??4180)});
console.log('API ready on configured listener');
let closing=false;
for(const signal of ['SIGTERM','SIGINT'] as const)process.on(signal,()=>{if(closing)return;closing=true;void (async()=>{try{await (app as any).prepareShutdown();}finally{try{await app.close();}finally{await pool.end();}}})().catch(()=>{console.error(JSON.stringify({event:'shutdown_failed'}));process.exitCode=1;});});
