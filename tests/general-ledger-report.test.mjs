import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226320000_general_ledger_report.sql',import.meta.url),'utf8');

test('general ledger is tenant scoped and permission gated',()=>{
 assert.match(sql,/private\.is_tenant_member\(p_tenant_id\)/i);
 assert.match(sql,/private\.has_tenant_permission\(p_tenant_id,'chart_of_accounts','read'\)/i);
 assert.match(sql,/ca\.id=p_account_id and ca\.tenant_id=p_tenant_id/i);
});

test('general ledger provides opening row and ordered running balance from posted journals',()=>{
 assert.match(sql,/je\.status='posted'/i);
 assert.match(sql,/مانده ابتدای دوره/i);
 assert.match(sql,/sum\(r\.debit-r\.credit\) over/i);
 assert.match(sql,/order by r\.entry_date,r\.created_at,r\.entry_no,r\.line_no/i);
});
