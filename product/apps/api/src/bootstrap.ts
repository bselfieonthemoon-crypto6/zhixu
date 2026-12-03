import {Secret} from 'otpauth';
import {z} from 'zod';
import {migrate,pool,tx} from '@zhixu/db';
import {encrypt} from '@zhixu/providers-server';
import {passwordHashAsync,id,audit,requireProductionMasterKey} from './security.js';
import {installCommercialCatalog} from './commercial-catalog.js';

async function bootstrap(){
 requireProductionMasterKey();
 const email=process.env.BOOTSTRAP_ADMIN_EMAIL?.trim().toLowerCase();
 const password=process.env.BOOTSTRAP_ADMIN_PASSWORD;
 const seed=process.env.BOOTSTRAP_TOTP_SECRET?.trim();
 if(!email || !z.string().email().max(254).safeParse(email).success || !password || password.length<14 || password.length>200){
  throw Error('Provide a valid operator email and a password of 14 to 200 characters');
 }
 // Decode with the same library used to verify login, before creating the first administrator.
 let totp:string;
 try{
  if(!seed || !/^[A-Z2-7]+=*$/i.test(seed))throw Error();
  totp=Secret.fromBase32(seed).base32;
  if(!totp || totp!==seed.toUpperCase().replace(/=+$/,''))throw Error();
 }catch{throw Error('BOOTSTRAP_TOTP_SECRET must contain a valid Base32 authenticator secret');}
 await migrate();
 const permissions=['users.read','users.sessions.revoke','billing.read','billing.adjust','providers.manage','prices.publish','prompts.read','prompts.publish','admins.manage'];
 await tx(async c=>{
  const aid=id();
  const inserted=await c.query(`INSERT INTO admins(id,email,password_hash,mfa_cipher,permissions)
   VALUES($1,$2,$3,$4,$5) ON CONFLICT(email) DO NOTHING RETURNING id`,
   [aid,email,await passwordHashAsync(password),encrypt(totp,aid),JSON.stringify(permissions)]);
  await installCommercialCatalog(c);
  if(inserted.rowCount)await audit(c,aid,'admins.manage',aid,'operator-bootstrap','explicit local operator provisioning');
 });
 if(process.env.PROVIDER_API_KEY && process.env.PROVIDER_BASE_URL){
  const existing=await pool.query("SELECT id FROM providers WHERE status<>'disabled' LIMIT 1");
  if(!existing.rowCount){
   const pid=id();
   const config={name:'已配置图像服务',baseUrl:process.env.PROVIDER_BASE_URL,visionModel:process.env.PROVIDER_VISION_MODEL,imageModel:process.env.PROVIDER_IMAGE_MODEL,capabilities:['vision','image-edit']};
   await pool.query("INSERT INTO providers VALUES($1,$2,1,$3,$4,$5,'draft',now())",[pid,id(),config,encrypt(process.env.PROVIDER_API_KEY,pid),'••••'+process.env.PROVIDER_API_KEY.slice(-4)]);
  }
 }
}
try{await bootstrap();console.log('Operator bootstrap complete; no user credits granted');}
finally{await pool.end();}
