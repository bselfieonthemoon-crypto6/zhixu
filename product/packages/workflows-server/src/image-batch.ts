/** Independent outputs in one quoted job share five rolling execution slots. */
export async function runImageBatch<T>(
 items: readonly T[], render: (item:T)=>Promise<void>, signal?:AbortSignal,
):Promise<void>{
 const pending=items.values();
 let stopped=false;
 async function worker(){
  try{
   while(!stopped){
    signal?.throwIfAborted();
    const next=pending.next();
    if(next.done)return;
    await render(next.value);
   }
  }catch(error){
   stopped=true;
   throw error;
  }
 }
 const results=await Promise.allSettled(Array.from({length:Math.min(5,items.length)},worker));
 for(const result of results)if(result.status==='rejected')throw result.reason;
}
