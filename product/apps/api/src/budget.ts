import {executionLimits} from './execution-settings.js';
import {tx, pool, type DB} from '@zhixu/db';
import {id, fail} from './security.js';

export const attemptEstimate = () => BigInt(process.env.SUPPLIER_ATTEMPT_MAX_FEN ?? '1000');

async function supplierUsage(c: DB|typeof pool) {
  const {rows: [row]} = await c.query(`
    WITH day AS (
      SELECT now() AS as_of, date_trunc('day', now()) AS starts_at
    )
    SELECT day.as_of, day.starts_at + interval '1 day' AS resets_at,
           jobs.calls + probes.calls AS calls,
           jobs.estimated + probes.estimated AS estimated
    FROM day
    CROSS JOIN LATERAL (
      SELECT count(*) AS calls, coalesce(sum(estimated_cost_fen), 0) AS estimated
      FROM attempts
      WHERE dispatch_at >= day.starts_at AND dispatch_at < day.starts_at + interval '1 day'
        AND estimated_cost_fen > 0
    ) jobs
    CROSS JOIN LATERAL (
      SELECT coalesce(sum(call_count), 0) AS calls, coalesce(sum(estimated_cost_fen), 0) AS estimated
      FROM provider_probe_attempts
      WHERE created_at >= day.starts_at AND created_at < day.starts_at + interval '1 day'
    ) probes
  `);
  return {
    calls: BigInt(row.calls),
    estimated: BigInt(row.estimated),
    updatedAt: row.as_of.toISOString() as string,
    resetsAt: row.resets_at.toISOString() as string,
  };
}

export async function supplierQueueAllowance(c: DB|typeof pool, limits: Awaited<ReturnType<typeof executionLimits>>) {
  const usage = await supplierUsage(c), estimate = attemptEstimate();
  return {
    available: usage.calls < BigInt(limits.dailyCalls) &&
      usage.estimated + estimate <= BigInt(limits.dailyBudgetFen),
    resetsAt: usage.resetsAt,
  };
}

export async function executionSettingsWithUsage() {
  return tx(async c => {
    await c.query('SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY');
    const limits = await executionLimits(c);
    const usage = await supplierUsage(c);
    const callsLeft = BigInt(limits.dailyCalls) - usage.calls;
    const budgetLeft = BigInt(limits.dailyBudgetFen) - usage.estimated;
    return {
      limits,
      usage: {
        usedCalls: usage.calls.toString(),
        remainingCalls: (callsLeft > 0n ? callsLeft : 0n).toString(),
        usedEstimatedFen: usage.estimated.toString(),
        remainingBudgetFen: (budgetLeft > 0n ? budgetLeft : 0n).toString(),
        updatedAt: usage.updatedAt,
        resetsAt: usage.resetsAt,
      },
    };
  });
}

export async function guardSupplierBudget(c: DB, calls: number, estimate: bigint) {
  const limits = await executionLimits(c);
  await c.query('SELECT pg_advisory_xact_lock(41804181)');
  const usage = await supplierUsage(c);
  if (usage.calls + BigInt(calls) > BigInt(limits.dailyCalls) ||
      usage.estimated + estimate > BigInt(limits.dailyBudgetFen)) {
    fail('SUPPLIER_BUDGET_EXCEEDED', 503, '今日服务商预算已达上限');
  }
}
export async function reserveProviderProbe(provider:string,actor:string,calls=2){return tx(async c=>{const estimate=attemptEstimate()*BigInt(calls);await guardSupplierBudget(c,calls,estimate);const count=(await c.query("SELECT count(*) FROM provider_probe_attempts WHERE actor_id=$1 AND created_at>=date_trunc('day',now())",[actor])).rows[0];if(Number(count.count)>=10)fail('PROVIDER_PROBE_LIMIT',429,'今日服务商探测次数已达上限');const pid=id();await c.query("INSERT INTO provider_probe_attempts(id,provider_id,actor_id,call_count,estimated_cost_fen,status) VALUES($1,$2,$3,$4,$5,'dispatched')",[pid,provider,actor,calls,estimate.toString()]);return pid;});}
