import {z} from 'zod';
import {STUDIO_TOOL_IDS} from './studio-tool-pages';
export * from './studio-tool-pages';
export const TOOL_IDS = ['revision','knit','sketch','recolor','elements','region','swatch','tryon','white','photo','look','outfit','production',...STUDIO_TOOL_IDS] as const;
export type ToolId = typeof TOOL_IDS[number];
export const CREDIT_SCALE = 100;
export const UnitsSchema = z.string().regex(/^(0|[1-9]\d{0,12})$/);
export const InputDescriptorSchema = z.object({inputId:z.string().min(1).max(100),role:z.string().min(1).max(80),ordinal:z.number().int().min(0).max(100),sha256:z.string().regex(/^[a-f0-9]{64}$/),bytes:z.number().int().positive().max(12*1024*1024),mime:z.enum(['image/png','image/jpeg','image/webp'])}).strict();
export type InputDescriptor = z.infer<typeof InputDescriptorSchema>;
export const RegionSchema = z.object({id:z.string().min(1).max(100),x:z.number().min(0).max(1),y:z.number().min(0).max(1),width:z.number().positive().max(1),height:z.number().positive().max(1),note:z.string().min(1).max(2000),referenceImageId:z.string().max(100).optional()}).strict();
export const OutputSettingsSchema=z.object({
 count:z.number().int().min(1).max(36),
 resolution:z.enum(['1K','2K','4K']),
 aspectRatio:z.enum(['auto','2:3','3:2','1:1','9:16','16:9','3:4']),
}).strict();
export const resolutionMultiplier={'1K':1,'2K':2,'4K':4} as const;
export const TaskSpecSchema = z.object({keepDetails:z.string().trim().max(600).optional(),toolId:z.enum(TOOL_IDS),operation:z.string().min(1).max(40).default('generate'),workInstanceId:z.guid(),mode:z.string().max(40).default('default'),parameters:z.record(z.string(),z.union([z.string().max(24000),z.number().finite(),z.boolean()])),inputs:z.array(InputDescriptorSchema).max(24),regions:z.array(RegionSchema).max(12).default([]),followUp:z.object({jobId:z.guid(),action:z.enum(['append','retry','fill']),itemIds:z.array(z.guid()).max(36)}).strict().optional(),outputSettings:OutputSettingsSchema.optional(),outputSelection:z.array(z.string().max(100)).max(36).optional()}).strict();
export type TaskSpec = z.infer<typeof TaskSpecSchema>;
export type Region = z.infer<typeof RegionSchema>;
export type PlanItem = {key:string;operation:string;label:string;kind:'image'|'analysis'};
export type WorkflowPlan = {maxOutputCount?:number;spec:TaskSpec;version:string;items:PlanItem[];capabilities:string[];providerRouting?:{revision:string;vision:string[];image:string[];asyncImageOnly?:boolean;imageTransports?:Record<string,string>}};
export type Quote = {id:string;expiresAt:string;specDigest:string;priceVersionId:string;workflowVersion:string;items:{itemId:string;key:string;operation:string;label:string;kind:'image'|'analysis';units:string}[];maximumUnits:string;deliveryPolicy:{memoryWindowSeconds:number;uncertainHoldSeconds:number;chargeBasis:'delivered_item';billingPolicyVersion:'delivery-evidence-v2';completedTransferAtDeadline:'settle';ambiguousTransferAtDeadline:'manual_review';neverSentAtDeadline:'release'}};
export type Wallet = {availableUnits:string;reservedUnits:string;revision:string};
export type User = {id:string;userNumber:string;email:string;name:string;status:string;createdAt:string;emailVerified?:boolean};
export type Session = {accessToken:string;refreshToken:string;expiresAt:string;user:User};
export type JobStatus = 'awaiting_upload'|'ready'|'queued'|'running'|'delivering'|'succeeded'|'partial'|'failed'|'cancelled'|'reconciliation_required';
export type JobItem = {id:string;key:string;label:string;kind:'image'|'analysis';status:string;startedAt?:string;generation?:{stage:'submitting'|'queued'|'generating'|'retrying'|'downloading';progress?:number;submittedAt?:string;deadlineAt?:string};quotedUnits:string;settledUnits:string;releasedUnits:string;heldUnits?:string;output?:{sha256:string;bytes:number;mime:string;expiresAt:string};safeError?:string;delivery?:{status:'not_started'|'started'|'complete'|'review_required'|'acknowledged';startedAt?:string;completedAt?:string;acknowledgedAt?:string;settlementBasis?:'receipt'|'delivery_deadline'|'admin_settle'|'server_library';holdDeadline?:string;evidenceSource?:string};metadata?:Record<string,unknown>};
export type Job = {id:string;workInstanceId:string;toolId:ToolId;operation:string;status:JobStatus;cancelRequested?:boolean;queue?:{ahead:number;estimatedWaitSeconds:number;expiresAt:string;estimateOnly:true};items:JobItem[];createdAt:string;revision:string;safeError?:{code:string;message:string};uploadGrant?:string};
export type Receipt = {itemId:string;sha256:string;bytes:number;deliveryNonce:string;localSaveId:string};
export type LedgerEntry = {id:string;deltaAvailable:string;deltaReserved:string;kind:string;reason:string;createdAt:string;jobId?:string;orderId?:string};
export type PriceRule = {toolId:ToolId;operation:string;unitPrice:string;enabled:boolean};
export type PriceVersion = {id:string;status:string;rules:PriceRule[];createdAt:string;publishedAt?:string};
export type PackageVersion = {id:string;name:string;description:string;amountFen:string;originalAmountFen?:string;creditUnits:string;status:string};
export type ProviderPublic = {id:string;providerId:string;version:number;name:string;baseUrl:string;visionModel:string;imageModel:string;protocol:'openai-compatible';imageTransport?:'auto'|'openai-images'|'toapis-async'|'br-async';capabilities:string[];secretStatus:string;keyMask:string;status:string;createdAt:string;active?:boolean;kind:'vision'|'image'|'combined';model:string;activeRoles?:('vision'|'image')[];priorityByRole?:{vision?:number;image?:number}};
export type RechargeRule={id:string;status:string;minAmountFen:string;maxAmountFen:string;creditUnitsPerYuan:string;stepFen:'100';createdAt?:string;publishedAt?:string};
export type Order = {id:string;kind?:'package'|'topup';packageVersionId?:string;topupRuleVersionId?:string;amountFen:string;currency:'CNY';creditUnits:string;status:string;createdAt:string;expiresAt?:string;payment:{status:'unconfigured'|'ready'|'uncertain';channel?:string;checkoutUrl?:string;lastCheckedAt?:string;checkFailed?:boolean;automaticChecksEnded?:boolean}};
export type Catalog = {studioTools?:Omit<import("./studio-tool-pages").StudioToolPage,"instruction">[];hiddenToolIds?:ToolId[];tools:{id:ToolId;name:string;operations:string[];available:boolean}[];prices:PriceVersion|null;packages:PackageVersion[];rechargePolicy?:RechargeRule|null;paymentChannels:{id:string;name:string;configured:boolean}[];deliveryPolicy:Quote['deliveryPolicy']};
export type ApiErrorBody = {error:{code:string;message:string;requestId:string;retryable:boolean}};
export class ApiError extends Error {constructor(public code:string,message:string,public status:number,public retryable=false){super(message);}}
export function formatCredits(units:string|bigint):string {const n=BigInt(units); const sign=n<0n?'-':''; const v=n<0n?-n:n; return sign+(v/100n).toString()+(v%100n?'.'+(v%100n).toString().padStart(2,'0').replace(/0$/,''):'');}
export function parseCredits(value:string):string {if(!/^\d{1,10}(\.\d{1,2})?$/.test(value))throw new Error('积分最多保留两位小数');const [i,d='']=value.split('.');return (BigInt(i)*100n+BigInt(d.padEnd(2,'0'))).toString();}
export function formatMoney(fen:string):string {
  const n=BigInt(fen), absolute=n<0n?-n:n;
  return `${n<0n?'-':''}${absolute/100n}.${(absolute%100n).toString().padStart(2,'0')}`;
}
export async function apiRequest<T>(base:string,path:string,options:RequestInit&{token?:string;csrf?:string;idempotencyKey?:string}={}):Promise<T>{
  const {token,csrf,idempotencyKey,...init}=options;const headers=new Headers(init.headers);
  if(token)headers.set('Authorization',`Bearer ${token}`);if(csrf)headers.set('X-CSRF-Token',csrf);if(idempotencyKey)headers.set('Idempotency-Key',idempotencyKey);
  if(init.body&&typeof init.body==='string')headers.set('Content-Type','application/json');
  const response=await fetch(base+path,{...init,headers,credentials:init.credentials??'include'});
  if(!response.ok){let e:ApiErrorBody|undefined;try{e=await response.json();}catch{}throw new ApiError(e?.error.code??'NETWORK_ERROR',e?.error.message??'服务暂时不可用，请稍后重试',response.status,e?.error.retryable);}
  return response.status===204?undefined as T:response.json();
}

export * from "./three-tools";
export type {AffiliateAgent, AffiliateCustomer, AffiliateEntry, AffiliatePage, AffiliatePendingOrder} from './affiliates';
