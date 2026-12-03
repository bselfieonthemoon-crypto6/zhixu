/** Explicit per-account password-only mode for the operator's test account. */
export function passwordOnlyTestAdmin(id:string){
 if(process.env.NODE_ENV==='production')return false;
 const configured=process.env.TEST_ADMIN_PASSWORD_ONLY_ID;
 return !!configured && /^[0-9a-f-]{36}$/i.test(configured) && configured===id;
}
/** Test-only bypass must never be accepted by a production server. */
export function assertNoProductionTestAdmin(){
 if(process.env.NODE_ENV==='production'&&process.env.TEST_ADMIN_PASSWORD_ONLY_ID!==undefined)throw new Error('TEST_ADMIN_PASSWORD_ONLY_ID is forbidden in production');
}
