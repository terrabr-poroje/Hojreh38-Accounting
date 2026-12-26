import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226251000_allow_transfers_with_shared_chart_account.sql',import.meta.url),'utf8');

test('transfer requires tenant access and cash, voucher and journal permissions',()=>{
 assert.match(sql,/private\\.is_tenant_member\\(p_tenant_id\\)/i);
 assert.match(sql,/financial_vouchers','create'/i);
 assert.match(sql,/cash_transactions','create'/i);
 assert.match(sql,/journal_entries','create'/i);
});

test('transfer validates positive amount and distinct active tenant cash accounts',()=>{
 assert.match(sql,/v_amount<=0/i);
 assert.match(sql,/p_from_cash_account_id=p_to_cash_account_id/i);
 assert.match(sql,/tenant_id=p_tenant_id and is_active and id in/i);
 assert.doesNotMatch(sql,/v_from_chart=v_to_chart/i);
});

test('transfer locks accounts and rejects insufficient source balance',()=>{
 assert.match(sql,/order by id for update/i);
 assert.match(sql,/opening_balance[\\s\\S]*cash_transactions/i);
 assert.match(sql,/v_from_balance[\\s\\S]*v_amount/i);
 assert.match(sql,/موجودی حساب مبدأ کافی نیست/);
});

test('transfer creates linked voucher parts, two cash movements and balanced journal',()=>{
 assert.match(sql,/voucher_type,voucher_date,party_id,description,total_amount/i);
 assert.match(sql,/financial_voucher_parts/i);
 assert.match(sql,/transaction_type,amount,transaction_at/i);
 assert.match(sql,/'out'/i);
 assert.match(sql,/'in'/i);
 assert.match(sql,/public\\.post_balanced_journal_entry\\(/i);
});

test('transfer is idempotent and RPC is authenticated only',()=>{
 assert.match(sql,/pg_advisory_xact_lock/i);
 assert.match(sql,/idempotency_key=v_key/i);
 assert.match(sql,/revoke all on function public\\.record_internal_cash_transfer[\\s\\S]*?from public/i);
});
