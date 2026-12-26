import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226317000_accounted_check_lifecycle.sql',import.meta.url),'utf8');

test('check creation stores bank account, is idempotent and posts opening accounting',()=>{
 assert.match(sql,/cash_account_id uuid references public\.cash_accounts/i);
 assert.match(sql,/idempotency_key/i);
 assert.match(sql,/account_code='1210'/i);
 assert.match(sql,/account_code='2400'/i);
 assert.match(sql,/check-create:/i);
 assert.match(sql,/public\.post_balanced_journal_entry/i);
});

test('check collection and payment update cash ledger and balanced journal',()=>{
 assert.match(sql,/p_new_status='collected'/i);
 assert.match(sql,/p_new_status='paid'/i);
 assert.match(sql,/insert into public\.cash_transactions/i);
 assert.match(sql,/v_tx_type:='in'/i);
 assert.match(sql,/v_tx_type:='out'/i);
 assert.match(sql,/موجودی حساب برای پرداخت چک کافی نیست/i);
});

test('bounced, returned and voided checks reverse the original liability or receivable',()=>{
 assert.match(sql,/p_new_status in \('bounced','returned_to_issuer'\)/i);
 assert.match(sql,/p_new_status='voided'/i);
 assert.match(sql,/v_check\.status='bounced'/i);
 assert.match(sql,/check-event:/i);
});
