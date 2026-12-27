import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227004300_fix_consignment_expense_edit_ledger.sql',import.meta.url),'utf8');
test('expense edits reverse old cash movement and replace it without double-counting delta',()=>{
 assert.match(sql,/consignment_expense_reversal/);
 assert.match(sql,/old\.amount,now\(\)/);
 assert.match(sql,/new\.amount,new\.incurred_at/);
 assert.doesNotMatch(sql,/values\(p_tenant_id,v_old\.cash_account_id,case when v_delta/);
 assert.match(sql,/consignment_expenses_tenant_update/);
 assert.match(sql,/for update to authenticated/);
});
