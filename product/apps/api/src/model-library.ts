import {readFileSync} from 'node:fs';
import {readFile} from 'node:fs/promises';
import {ApiError} from '@zhixu/contracts';

type Portrait = {id:string; name:string; region:string; gender:string; age:string; file:string};
const directory = new URL('../assets/model-library/', import.meta.url);
const catalog: Portrait[] = JSON.parse(readFileSync(new URL('catalog.json',directory),'utf8'));
const byId = new Map(catalog.map(model => [model.id,model]));
export const modelLibrary = catalog.map(({id,name,region,gender,age}) => ({id,name,region,gender,age}));

export async function readModelPortrait(id: string) {
  const model = byId.get(id);
  if (!model) throw new ApiError('MODEL_NOT_FOUND','找不到该模特',404);
  return readFile(new URL(model.file, directory));
}
