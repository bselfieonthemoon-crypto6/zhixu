import {availableParallelism} from 'node:os';
import {z} from 'zod';
import {pool,type DB} from '@zhixu/db';
import type {WorkflowPlan} from '@zhixu/contracts';
import {fail} from './security.js';
export const ExecutionLimitsSchema=z.object({
 globalConcurrency:z.number().int().min(1).max(1000),
 perUserConcurrency:z.number().int().min(1).max(100),
 perUserQueued:z.number().int().min(1).max(1000),
 dailyCalls:z.number().int().min(1).max(10000000),
 dailyBudgetFen:z.string().regex(/^[1-9]\d{0,13}$/),
 maxAttemptsPerJob:z.number().int().min(1).max(500),
}).strict().refine(v=>v.perUserConcurrency<=v.globalConcurrency,{message:'单用户并发不能超过全站并发'});
export type ExecutionLimits=z.infer<typeof ExecutionLimitsSchema>;
function integer(name:string,fallback:number){const raw=process.env[name];if(raw===undefined)return fallback;const n=Number(raw);if(!Number.isSafeInteger(n))throw new Error('Invalid '+name);return n;}
export function defaultExecutionLimits():ExecutionLimits{return ExecutionLimitsSchema.parse({globalConcurrency:integer('EXECUTION_GLOBAL_CONCURRENCY',8),perUserConcurrency:integer('EXECUTION_USER_CONCURRENCY',2),perUserQueued:integer('EXECUTION_USER_QUEUE_LIMIT',20),dailyCalls:integer('SUPPLIER_DAILY_CALL_LIMIT',1000),dailyBudgetFen:process.env.SUPPLIER_DAILY_BUDGET_FEN??'100000',maxAttemptsPerJob:integer('SUPPLIER_MAX_ATTEMPTS_PER_JOB',40)});}
export async function executionLimits(c:DB|typeof pool=pool):Promise<ExecutionLimits>{const r=(await c.query("SELECT config FROM runtime_settings WHERE key='execution'")).rows[0];return r?ExecutionLimitsSchema.parse(r.config):defaultExecutionLimits();}

export function requirePlanCapacity(plan:WorkflowPlan,limits:ExecutionLimits){
 if(!plan.capabilities.length||plan.items.length<=limits.maxAttemptsPerJob)return;
 const limit=limits.maxAttemptsPerJob;
 const message=plan.spec.toolId==='batch-tryon'
  ?`当前单任务最多支持 ${limit} 个试穿配对，请减少勾选的配对，或分批提交`
  :`当前单任务最多支持 ${limit} 个交付项，请减少所选内容或分批提交`;
 fail('JOB_ATTEMPT_CAPACITY',409,message);
}

export function localWorkerLimit(){const n=Number(process.env.EXECUTION_LOCAL_WORKERS??Math.min(4,availableParallelism()));if(!Number.isInteger(n)||n<1||n>64)throw new Error('Invalid EXECUTION_LOCAL_WORKERS');return n;}
