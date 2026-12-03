import {z} from 'zod';
import {tx,type DB} from '@zhixu/db';
import {hash,id,fail} from './security.js';
import {lockCollectionOwner,collectionDetails,collectionName,collectionTags} from './collections.js';

const marker='legacy-restore-initial-metadata';
const text=(max:number)=>z.string().trim().min(1).max(max);
const style=z.object({name:collectionName,role:z.string().max(64),details:collectionDetails}).strict();
const meta=z.object({label:text(100),favorite:z.boolean(),tags:collectionTags,
 pickStatus:z.enum(['pending','selected','revise']),style:style.optional(),
 materials:z.array(z.object({folder:text(100),name:text(100)}).strict()).max(64),
}).strict();

// Only the verified first content insertion can issue this baseline. Ordinary edits
// advance the row version even when the user changes a field back to its default.
export async function reserveRestoreMetadata(c:DB,owner:string,item:string,version:string){
 await c.query(`INSERT INTO idempotency(actor,operation,key,digest,resource_id) VALUES($1,$2,$3,$4,$5)
  ON CONFLICT(actor,operation,key) DO UPDATE SET digest=excluded.digest`,[owner,marker,item,hash(version),item]);
}
export async function hasRestoreMetadata(c:DB,owner:string,item:string){
 return !!(await c.query('SELECT 1 FROM idempotency WHERE actor=$1 AND operation=$2 AND key=$3',[owner,marker,item])).rowCount;
}
async function addMember(c:DB,owner:string,item:string,kind:'style'|'material',folder:string,label:string,role:string,details:object){
 // Match the stable owner/kind/name key. Never replace a cloud folder's details or member labels.
 let parent=(await c.query('SELECT id FROM asset_collections WHERE user_id=$1 AND kind=$2 AND name=$3',[owner,kind,folder])).rows[0];
 if(!parent)parent=(await c.query('INSERT INTO asset_collections(id,user_id,kind,name,details) VALUES($1,$2,$3,$4,$5) RETURNING id',[id(),owner,kind,folder,details])).rows[0];
 await c.query('INSERT INTO asset_members(id,user_id,collection_id,name,role,item_id) VALUES($1,$2,$3,$4,$5,$6) ON CONFLICT(collection_id,item_id) DO NOTHING',[id(),owner,parent.id,label,role,item]);
}
export function registerLegacyRestoreMetadata(route:any,user:any){
 route('POST','/gallery/:itemId/restore-metadata',async(req:any,reply:any)=>{
  const owner=(await user(req)).subject_id,{itemId}=z.object({itemId:z.guid()}).parse(req.params),v=meta.parse(req.body);
  const applied=await tx(async c=>{
   await lockCollectionOwner(c,owner);
   const output=(await c.query(`SELECT g.xmin::text AS version FROM generated_outputs g JOIN job_items i ON i.id=g.item_id
    WHERE g.item_id=$1 AND g.user_id=$2 AND i.state='settled' AND i.kind='image' FOR UPDATE OF g`,[itemId,owner])).rows[0];
   if(!output)fail('NOT_FOUND',404);
   const baseline=(await c.query('DELETE FROM idempotency WHERE actor=$1 AND operation=$2 AND key=$3 RETURNING digest',[owner,marker,itemId])).rows[0];
   if(!baseline||baseline.digest!==hash(output.version))return false;
   if((await c.query('SELECT 1 FROM asset_members WHERE user_id=$1 AND item_id=$2 LIMIT 1',[owner,itemId])).rowCount)return false;
   await c.query(`UPDATE generated_outputs SET favorite=$3,display_name=$4,tags=$5,pick_status=$6,style_name=$7
    WHERE user_id=$1 AND item_id=$2`,[owner,itemId,v.favorite,v.label,[...new Set(v.tags)],v.pickStatus,v.style?.name??null]);
   if(v.style)await addMember(c,owner,itemId,'style',v.style.name,v.label,v.style.role,v.style.details);
   for(const m of v.materials)await addMember(c,owner,itemId,'material',m.folder,m.name,'',{category:m.folder});
   return true;
  });
  return reply.header('Cache-Control','private, no-store').send({applied});
 });
}
