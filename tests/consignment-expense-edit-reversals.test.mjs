import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227004400_refine_consignment_expense_cash_reversals.sql',import.meta.url),'utf8');
test('expense cash movements are reversed only when financial fields change',()=>{
 assert.match(sql,/row\(old\.paid_by,old\.cash_account_id,old\.amount,old\.incurred_at,old\.expense_type\)\s+is distinct from\s+row\(new\.paid_by,new\.cash_account_id,new\.amount,new\.incurred_at,new\.expense_type\)/i);
 assert.match(sql,/consignment_expense_reversal/);
 assert.match(sql,/security definer set search_path=public,private,pg_temp/i);
 assert.match(sql,/drop policy if exists consignment_expenses_tenant_update/);
 assert.doesNotMatch(sql,/create policy consignment_expenses_tenant_update/i);
 assert.match(sql,/private\.has_tenant_permission\(p_tenant_id,'consignment_expenses','update'\)/);
});
