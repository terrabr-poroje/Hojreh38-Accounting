import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226251000_allow_transfers_with_shared_chart_account.sql',import.meta.url),'utf8');

test('transfer requires tenant access and cash, voucher and journal permissions',()=>{
 assert.ok(sql.includes('private.is_tenant_member(p_tenant_id)'));
 assert.ok(sql.includes("financial_vouchers','create'"));
 assert.ok(sql.includes("cash_transactions','create'"));
 assert.ok(sql.includes("journal_entries','create'"));
});

test('transfer validates positive amount and distinct active tenant cash accounts',()=>{
 assert.ok(sql.includes('v_amount<=0'));
 assert.ok(sql.includes('p_from_cash_account_id=p_to_cash_account_id'));
 assert.ok(sql.includes('tenant_id=p_tenant_id and is_active and id in'));
 assert.ok(!sql.includes('v_from_chart=v_to_chart'));
});

test('transfer locks accounts and rejects insufficient source balance',()=>{
 assert.ok(sql.includes('order by id for update'));
 assert.ok(sql.includes('opening_balance+coalesce(sum'));
 assert.ok(sql.includes('v_from_balance,0)<v_amount'));
 assert.ok(sql.includes('موجودی حساب مبدأ کافی نیست'));
});

test('transfer creates linked voucher parts, two cash movements and balanced journal',()=>{
 assert.ok(sql.includes('financial_voucher_parts'));
 assert.ok(sql.includes('transaction_type,amount,transaction_at'));
 assert.ok(sql.includes("'out'"));
 assert.ok(sql.includes("'in'"));
 assert.ok(sql.includes('public.post_balanced_journal_entry('));
});

test('transfer is idempotent and RPC is authenticated only',()=>{
 assert.ok(sql.includes('pg_advisory_xact_lock'));
 assert.ok(sql.includes('idempotency_key=v_key'));
 assert.ok(sql.includes('revoke all on function public.record_internal_cash_transfer'));
 assert.ok(sql.includes('from public'));
});
