import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const migration=readFileSync(new URL('../supabase/migrations/20261227002500_cash_account_ledger_rpc.sql',import.meta.url),'utf8');
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('cash account ledger is tenant-authorized and returns opening and running balances',()=>{
  assert.match(migration,/private\.is_tenant_member\(p_tenant_id\)/i);
  assert.match(migration,/private\.has_tenant_permission\(p_tenant_id,'cash_transactions','read'\)/i);
  assert.match(migration,/opening_balance/i);
  assert.match(migration,/running_balance/i);
  assert.match(migration,/Asia\/Tehran/i);
});

test('finance UI exposes a date-filtered cash and bank ledger',()=>{
  assert.match(app,/get_cash_account_ledger/);
  assert.match(app,/cashLedgerFrom/);
  assert.match(app,/cashLedgerTo/);
  assert.match(app,/دفتر گردش حساب انتخابی/);
});
