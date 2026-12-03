import {z} from 'zod';
import {pool} from '@zhixu/db';

const filters = z.object({
  search: z.string().trim().max(160).default(''),
  status: z.string().trim().max(64).optional(),
  from: z.string().datetime({offset: true}).optional(),
  to: z.string().datetime({offset: true}).optional(),
});

interface SearchOptions {
  statusColumn?: string;
  dateRange?: boolean;
}

/** Column names and expressions are supplied by the route. All request values are bound. */
export function adminSearch(req: any, columns: string[], options: SearchOptions = {}) {
  const query = filters.parse(req.query ?? {});
  const args: string[] = [];
  const conditions: string[] = [];
  const bind = (value: string) => '$' + args.push(value);
  if (query.search && columns.length) {
    const term = bind('%' + query.search.replace(/[\\%_]/g, c => '\\' + c) + '%');
    conditions.push('(' + columns.map(column => `${column} ILIKE ${term} ESCAPE E'\\\\'`).join(' OR ') + ')');
  }
  if (options.statusColumn && query.status) {
    conditions.push(`${options.statusColumn} = ${bind(query.status)}`);
  }
  if (options.dateRange) {
    if (query.from) conditions.push('created_at >= ' + bind(query.from) + '::timestamptz');
    if (query.to) conditions.push('created_at < ' + bind(query.to) + '::timestamptz');
  }
  return {where: conditions.join(' AND '), args};
}

/** Prefer an exact public account number, keeping the directory's other search terms available. */
export async function adminUserSearch(req: any, userColumn: string, columns: string[], options: SearchOptions = {}) {
  const {search} = filters.parse(req.query ?? {});
  if (/^[1-9]\d{5,9}$/.test(search) && Number(search) <= 2147483647) {
    const {rows: [user]} = await pool.query('SELECT id FROM users WHERE user_number=$1', [search]);
    if (user) {
      const filter = adminSearch(req, [], options);
      const exact = `${userColumn} = $${filter.args.push(user.id)}`;
      return {where: [filter.where, exact].filter(Boolean).join(' AND '), args: filter.args};
    }
  }
  return adminSearch(req, columns, options);
}
