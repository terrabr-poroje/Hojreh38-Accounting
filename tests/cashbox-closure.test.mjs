import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const closeSql=readFileSync(new URL('../supabase/migrations/20261226294000_daily_cashbox_closure.sql',import.meta.url),'utf8');
const guardSql=readFileSync(new URL('../supabase/migrations/20261226295000_lock_cash_movements_after_daily_closure.sql',import.meta.url),'utf8');
const allUpdates=readFileSync(new URL('../supabase/migrations/20261226298000_guard_all_cash_transaction_updates.sql',import.meta.url),'utf8');
test('cashbox closure requires active tenant staff and read/create permissions',()=>{
 assert.ok(closeSql.includes('private.is_tenant_member(p_tenant_id)'));
 assert.ok(closeSql.includes("cashbox_closures','create'"));
 assert.ok(closeSql.includes("cash_transactions','read'"));
});
test('cashbox closure calculates system balance to Tehran day end and stores physical difference',()=>{
 assert.ok(closeSql.includes("at time zone 'Asia/Tehran'"));
 assert.ok(closeSql.includes('calculated_balance,counted_balance'));
 assert.ok(closeSql.includes('p_counted_balance-coalesce'));
});
test('cash movements lock account and reject dates inside a closed day',()=>{
 assert.ok(guardSql.includes('for update'));
 assert.ok(guardSql.includes('max(cc.closure_date)'));
 assert.ok(guardSql.includes("at time zone 'Asia/Tehran'"));
 assert.ok(guardSql.includes('روز مالی این حساب بسته شده است'));
});

test('closed-day guard covers every update to posted cash movements',()=>{
 assert.ok(allUpdates.includes('before insert or update on public.cash_transactions'));
});

test('cashbox closure reuses existing cashbox RLS policies instead of duplicates',()=>{
 const reuse=readFileSync(new URL('../supabase/migrations/20261226299000_reuse_existing_cashbox_policies.sql',import.meta.url),'utf8');
 assert.ok(reuse.includes('drop policy if exists cashbox_closures_insert'));
 assert.ok(reuse.includes('drop policy if exists cashbox_closures_select'));
 assert.ok(reuse.includes("private.has_tenant_permission(p_tenant_id,'cashbox','create')"));
});
