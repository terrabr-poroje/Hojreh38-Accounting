import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql=readFileSync(new URL('../supabase/migrations/20261227002600_financial_statements_reports.sql',import.meta.url),'utf8');

test('profit and loss reports only posted revenue and expense journal lines in date range',()=>{
 assert.match(sql,/account_class in \('revenue','expense'\)/i);
 assert.match(sql,/je\.status='posted'/i);
 assert.match(sql,/je\.entry_date>=p_from/i);
 assert.match(sql,/je\.entry_date<=p_to/i);
});

test('balance sheet calculates assets, liabilities, equity and cumulative retained earnings',()=>{
 assert.match(sql,/account_class in \('asset','liability','equity'\)/i);
 assert.match(sql,/account_class='asset'[\s\S]*?jl\.debit-jl\.credit/i);
 assert.match(sql,/account_class='revenue'[\s\S]*?jl\.credit-jl\.debit/i);
 assert.match(sql,/RETAINED-EARNINGS/i);
});

test('financial statements enforce tenant membership, staff status, read permissions and authenticated grants',()=>{
 assert.equal((sql.match(/private\.is_tenant_member\(p_tenant_id\)/g)||[]).length,2);
 assert.equal((sql.match(/private\.has_tenant_permission\(p_tenant_id,'journal_entries','read'\)/g)||[]).length,2);
 assert.match(sql,/revoke all on function public\.get_profit_and_loss[\s\S]*?from public/i);
 assert.match(sql,/grant execute on function public\.get_balance_sheet[\s\S]*?to authenticated/i);
});
