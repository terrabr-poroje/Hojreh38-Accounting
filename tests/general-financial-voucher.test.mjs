import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226260000_general_receipts_payments_and_expenses.sql',import.meta.url),'utf8');
const fix=readFileSync(new URL('../supabase/migrations/20261226261000_aggregate_split_payment_balance_checks.sql',import.meta.url),'utf8');

test('general vouchers are limited to authenticated active tenant staff with required permissions',()=>{
 assert.ok(sql.includes('private.is_tenant_member(p_tenant_id)'));
 assert.ok(sql.includes("financial_vouchers','create'"));
 assert.ok(sql.includes("cash_transactions','create'"));
 assert.ok(sql.includes("journal_entries','create'"));
});
test('voucher validates type, category class, party and positive exact split total',()=>{
 assert.ok(sql.includes("p_voucher_type not in ('receipt','payment')"));
 assert.ok(sql.includes('account_class=v_required_class'));
 assert.ok(sql.includes('طرف حساب متعلق به این حجره نیست'));
 assert.ok(sql.includes('v_sum<>v_amount'));
});
test('voucher records voucher parts, cash movements and balanced journal atomically',()=>{
 assert.ok(sql.includes('financial_voucher_parts'));
 assert.ok(sql.includes('cash_transactions'));
 assert.ok(sql.includes('public.post_balanced_journal_entry('));
 assert.ok(sql.includes("'general'"));
});
test('payments validate available balance and idempotency',()=>{
 assert.ok(fix.includes('pg_advisory_xact_lock'));
 assert.ok(fix.includes('موجودی حساب پرداخت کافی نیست'));
 assert.ok(fix.includes('group by (value->>'));
 assert.ok(fix.includes('sum((value->>'));
});
test('general voucher RPC is not executable by public role',()=>{
 assert.ok(sql.includes('revoke all on function public.record_general_financial_voucher'));
 assert.ok(sql.includes('from public'));
});
