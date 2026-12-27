import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const freight=readFileSync(new URL('../supabase/migrations/20261227009400_accounted_driver_freight_workflow.sql',import.meta.url),'utf8');
const settlement=readFileSync(new URL('../supabase/migrations/20261227004200_deduct_driver_freight_from_owner_settlement.sql',import.meta.url),'utf8');
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('driver freight assignment creates a payable and supports partial payments',()=>{
  assert.match(freight,/account_code='2200'/);
  assert.match(freight,/record_general_financial_voucher/);
  assert.match(freight,/freight_paid_amount=v_paid\+v_amount/);
  assert.match(freight,/freight_status=case when v_paid\+v_amount>=freight_amount then 'paid'/);
});

test('owner-charged freight reduces the owner settlement amount once',()=>{
  assert.match(settlement,/v_owner_freight/);
  assert.match(settlement,/v_consignment\.freight_charged_to=''owner''/);
  assert.match(settlement,/v_owner_expenses-v_owner_freight/);
});

test('waybill register shows driver and freight balances',()=>{
  assert.match(app,/driver_party_id/);
  assert.match(app,/freight_amount/);
  assert.match(app,/پرداختی کرایه/);
});
