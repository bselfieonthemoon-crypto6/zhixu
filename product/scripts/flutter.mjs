// Both roles use their own web origin and entry point; the API is proxied at /api/v1.
import {spawnSync} from 'node:child_process';
import {existsSync} from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
const app=fileURLToPath(new URL('../apps/flutter/',import.meta.url));
const bundled=path.join(os.homedir(),'.local/share/zhixu-sdk/release/flutter/bin/flutter');
const sdk=process.env.FLUTTER_ROOT?path.join(process.env.FLUTTER_ROOT,'bin','flutter'):existsSync(bundled)?bundled:'flutter';
const [operation,role='client']=process.argv.slice(2);
if(!['client','admin','both'].includes(role)||!['build','dev','test','analyze'].includes(operation))throw Error('Expected build/dev/test/analyze and client/admin/both');
function run(args){
 const r=spawnSync(process.platform==='win32'?'cmd.exe':sdk,process.platform==='win32'?['/d','/c',sdk,...args]:args,{cwd:app,stdio:'inherit'});
 if(r.error)throw r.error;
 if(r.status!==0)process.exit(r.status??1);
}
if(operation==='test'||operation==='analyze')run(['--no-version-check',operation]);
else for(const current of role==='both'?['client','admin']:[role]){
 const entry=current==='admin'?'lib/admin_main.dart':'lib/main.dart';
 if(operation==='build')run(['--no-version-check','build','web','--release','--csp','--no-web-resources-cdn','--target',entry,'--output','build/web-'+current]);
 else run(['--no-version-check','run','-d','chrome','--web-hostname','127.0.0.1','--web-port',current==='admin'?'4182':'4181','--dart-define=ZHIXU_API_BASE=http://127.0.0.1:4180/api/v1','--target',entry]);
}
