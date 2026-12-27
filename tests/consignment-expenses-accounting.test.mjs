import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227002800_record_consignment_expenses_with_accounting.sql',import.meta.url),'utf8');
test('consignment expenses are idempotent and tenant scoped',()=>{
 assert.match(sql,/uq_consignment_expenses_tenant_idempotency/i);
 assert.match(sql,/private\.is_tenant_member\(p_tenant_id\)/i);
 assert.match(sql,/pg_advisory_xact_lock/i);
 assert.match(sql,/consignments c[\s\S]*?c\.tenant_id=p_tenant_id/i);
});
test('shop-paid consignment expenses validate cash balance and post cash plus balanced journal',()=>{
 assert.match(sql,/v_cash_balance<v_amount/i);
 assert.match(sql,/sync_consignment_expense_cash/i)===false;
 assert.match(sql,/insert into public\.consignment_expenses/i);
 assert.match(sql,/public\.post_balanced_journal_entry\(/i);
 assert.match(sql,/source_type='consignment_expense'/i);
});
test('owner-paid expenses are recorded without shop cash movement and update is disabled',()=>{
 assert.match(sql,/p_paid_by='owner' and p_charged_to<>'owner'/i);
 assert.match(sql,/drop policy if exists consignment_expenses_tenant_update/i);
});
