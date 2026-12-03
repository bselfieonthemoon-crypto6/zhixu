import {readFileSync} from 'node:fs';
import {readFile} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import {join} from 'node:path';
import {z} from 'zod';
import {ApiError} from '@zhixu/contracts';

// The API and generation worker resolve the same version of the catalogue.
const root = process.env.ZHIXU_POSE_LIBRARY_DIR || fileURLToPath(new URL('../assets/poses/',import.meta.url));
const text = z.string().min(1).max(120);
const id = z.string().regex(/^[A-Za-z0-9_-]{1,90}$/);
const schema = z.array(z.object({id, name:text, category:text, angle:text, series:text,
  imageVersion:z.string().regex(/^[a-f0-9]{16}$/).optional(),
  thumbnail:z.string().regex(/^thumbs\/[A-Za-z0-9_-]+\.(jpg|webp|png)$/i),
  original:z.string().regex(/^img\/[A-Za-z0-9_-]+\.(png|webp|jpe?g)$/i)}));
export type LibraryPose = z.infer<typeof schema>[number];
let index:Map<string,LibraryPose> | undefined;
function catalog(){
  if (!index) {
    const path=join(root,'catalog.json');
    const poses=schema.parse(JSON.parse(readFileSync(path,'utf8')));
    const entries=new Map(poses.map(p=>[p.id,p]));
    if(entries.size!==poses.length)throw new Error('Duplicate pose IDs');
    index=entries;
  }
  return index;
}
export function libraryPose(value:unknown){
  const pose=typeof value==='string'?catalog().get(value):undefined;
  if(!pose)throw new ApiError('POSE_NOT_FOUND','所选姿势已不可用，请重新选择',404);
  return pose;
}
export function poseSummary(p:LibraryPose){
  return {id:p.id,name:p.name,category:p.category,angle:p.angle,series:p.series,imageVersion:p.imageVersion};
}
export function listLibraryPoses(q:string,category:string,angle:string,series:string,page:number){
  const all=[...catalog().values()];
  const tokens=q.trim().toLowerCase().split(/\s+/).filter(Boolean);
  const hits=all.filter(p=>(!category||p.category===category)&&(!angle||p.angle===angle)&&(!series||p.series===series)
    &&tokens.every(word=>[p.id,p.name,p.category,p.angle,p.series].join(' ').toLowerCase().includes(word)));
  const facets=(key:'category'|'angle'|'series')=>[...new Set(all.map(p=>p[key]))];
  return {items:hits.slice((page-1)*20,page*20).map(poseSummary),page,total:hits.length,
    categories:facets('category'),angles:facets('angle'),series:facets('series')};
}
export async function poseImage(pose:LibraryPose,preview=false){
  const file=preview?pose.thumbnail:pose.original;
  const bytes=await readFile(join(root,file));
  return {bytes,mime:file.endsWith('.png')?'image/png':file.endsWith('.webp')?'image/webp':'image/jpeg'};
}
