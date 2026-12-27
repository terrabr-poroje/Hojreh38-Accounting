import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227002700_fix_financial_statement_date_filters.sql',import.meta.url),'utf8');
test('P&L sums only journal lines whose posted entry matches the requested dates',()=>{
 assert.match(sql,/sum\(case when je\.id is not null then jl\.debit else 0 end\)/i);
 assert.match(sql,/sum\(case when je\.id is not null then jl\.credit else 0 end\)/i);
 assert.match(sql,/je\.status='posted'[\s\S]*?je\.entry_date>=p_from[\s\S]*?je\.entry_date<=p_to/i);
});
test('balance sheet excludes future and unposted journal lines',()=>{
 assert.match(sql,/sum\(case when je\.id is not null then jl\.debit-jl\.credit else 0 end\)/i);
 assert.match(sql,/sum\(case when je\.id is not null then jl\.credit-jl\.debit else 0 end\)/i);
 assert.match(sql,/je\.status='posted' and je\.entry_date<=p_as_of/i);
});
test('report functions are tenant and permission scoped',()=>{
 assert.equal((sql.match(/private\.is_tenant_member\(p_tenant_id\)/g)||[]).length,2);
 assert.match(sql,/revoke all on function public\.get_balance_sheet[\s\S]*?from public/i);
});
