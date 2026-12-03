/** Original pages sometimes declared PNG even when FileReader held JPEG/WebP.
 * Keep the bytes and business text; use the real media type in OpenAI transports.
 */
export function inlineImage(data:string){
 const bytes=Buffer.from(data,'base64');
 const mime=bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]))?'image/png'
  :bytes[0]===255&&bytes[1]===216?'image/jpeg'
  :bytes.toString('ascii',0,4)==='RIFF'&&bytes.toString('ascii',8,12)==='WEBP'?'image/webp':undefined;
 if(!mime)throw new Error('INVALID_IMAGE');
 return {bytes,mime};
}
