import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const migration=readFileSync(new URL('../supabase/migrations/20261227002400_allow_supplier_payable_settlements.sql',import.meta.url),'utf8');
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('general payment vouchers may debit a party liability only with a party selected',()=>{
  assert.match(migration,/p_voucher_type=''payment'' and account_class=''liability''/i);
  assert.match(migration,/v_category\.account_class=''liability'' and p_party_id is null/i);
});

test('payment UI exposes expense and liability accounts and requires a party for liability settlement',()=>{
  assert.match(app,/\['expense','liability'\]\.includes\(a\.account_class\)/);
  assert.match(app,/category\?\.account_class==='liability'&&!generalVoucherForm\.party_id/);
});
