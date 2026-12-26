import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226315000_accounted_check_lifecycle.sql',import.meta.url),'utf8');

test('check registration posts received and issued instruments against their counterparty ledgers',()=>{
 assert.match(sql,/account_code=case when p_check_type='received' then '1210' else '2210' end/i);
 assert.match(sql,/account_code=case when p_check_type='received' then '1200' else '2300' end/i);
 assert.match(sql,/ثبت اولیه چک/i);
 assert.match(sql,/post_balanced_journal_entry/i);
});

test('collection and payment require a tenant-owned cash account and create a cash transaction',()=>{
 assert.match(sql,/p_cash_account_id is null/i);
 assert.match(sql,/ca\.tenant_id=v_check\.tenant_id and ca\.is_active/i);
 assert.match(sql,/insert into public\.cash_transactions/i);
 assert.match(sql,/'check_collection'/i);
 assert.match(sql,/'check_payment'/i);
});

test('bounced, returned and voided states reverse or reinstate the original instrument journal',()=>{
 assert.match(sql,/p_new_status in \('bounced','returned_to_issuer'\)/i);
 assert.match(sql,/p_new_status in \('bounced','voided'\)/i);
 assert.match(sql,/v_check\.status='bounced'/i);
});
