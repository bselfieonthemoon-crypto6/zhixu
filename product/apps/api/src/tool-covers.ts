import {createHash} from 'node:crypto';
import {readdirSync,readFileSync} from 'node:fs';
import sharp from 'sharp';
import {pool,type DB} from '@zhixu/db';
import {fail} from './security.js';

const bundled = new Map<string,Buffer>();
export const defaultCovers:Record<string,string> = {};
const coverDirectory = new URL('../assets/tool-covers/',import.meta.url);
for (const entry of readdirSync(coverDirectory,{withFileTypes:true})) {
 if(!entry.isFile()||!/^[a-z0-9-]+\.webp$/.test(entry.name))continue;
 const id=entry.name.slice(0,-'.webp'.length);
 const bytes=readFileSync(new URL(entry.name,coverDirectory));
 const hash=createHash('sha256').update(bytes).digest('hex');
 defaultCovers[id]=hash;
 bundled.set(hash,bytes);
}
export async function readToolCover(hash:string) {
 if(!/^[a-f0-9]{64}$/.test(hash))fail('NOT_FOUND',404);
 const file=bundled.get(hash);
 if(file)return file;
 const data=(await pool.query('SELECT config FROM runtime_settings WHERE key=$1',['tool-cover:'+hash])).rows[0]?.config;
 if(typeof data!=='string')fail('NOT_FOUND',404);
 return Buffer.from(data,'base64');
}
export async function storeToolCover(db:DB,encoded:string){
 let bytes:Buffer;
 try{
  const source=sharp(Buffer.from(encoded,'base64'),{limitInputPixels:24_000_000,failOn:'warning'});
  const {format}=await source.metadata();
  if(!['jpeg','png','webp'].includes(String(format)))throw Error();
  bytes=await source.rotate().resize(720,480,{fit:'cover'}).flatten({background:'#ffffff'}).webp({quality:76}).toBuffer();
 }catch{ return fail('INVALID_COVER',400,'请选择可读取的 JPG、PNG 或 WebP 图片'); }
 const hash=createHash('sha256').update(bytes).digest('hex');
 await db.query('INSERT INTO runtime_settings(key,config) VALUES($1,$2::jsonb) ON CONFLICT DO NOTHING',['tool-cover:'+hash,JSON.stringify(bytes.toString('base64'))]);
 return hash;
}
