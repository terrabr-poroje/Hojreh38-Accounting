import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226316000_fix_bounced_check_cash_settlement.sql',import.meta.url),'utf8');

test('recollection or re-payment after bounce settles the underlying party balance directly',()=>{
 assert.match(sql,/if v_check\.status='bounced' then[\s\S]*?account_id',v_counter_account,'debit',v_amount/i);
 assert.match(sql,/account_id',v_counter_account,'debit',v_amount/i);
 assert.match(sql,/account_id',v_counter_account,'debit',0,'credit',v_amount/i);
});
