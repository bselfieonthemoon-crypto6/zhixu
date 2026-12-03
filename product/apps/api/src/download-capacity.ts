import {fail} from './security.js';
let active=0;const users=new Map<string,number>();
export function acquireDownload(user:string,reply:any){
 const total=Number(process.env.CONTENT_DOWNLOAD_CONCURRENCY??128),perUser=Number(process.env.CONTENT_USER_DOWNLOAD_CONCURRENCY??4);
 if(!Number.isInteger(total)||total<1||total>10000||!Number.isInteger(perUser)||perUser<1||perUser>total)throw new Error('Invalid content download concurrency');
 if(active>=total||(users.get(user)??0)>=perUser){reply.header('Retry-After','2');fail('DOWNLOAD_BUSY',503,'图片保存连接繁忙，将稍后重试');}
 active++;users.set(user,(users.get(user)??0)+1);let released=false;
 const release=()=>{if(released)return;released=true;active--;const count=(users.get(user)??1)-1;if(count)users.set(user,count);else users.delete(user);};
 reply.raw.once('finish',release);reply.raw.once('close',release);return release;
}
