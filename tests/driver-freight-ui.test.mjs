import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('waybill UI assigns drivers and freight responsibility',()=>{
 assert.match(app,/set_consignment_driver_freight/);
 assert.match(app,/driver_party_id/);
 assert.match(app,/freight_charged_to/);
 assert.match(app,/کرایه به عهده/);
});

test('driver freight payment is linked to cash account and idempotent RPC',()=>{
 assert.match(app,/record_driver_freight_payment/);
 assert.match(app,/p_cash_account_id:freightPaymentForm\.cash_account_id/);
 assert.match(app,/p_idempotency_key:crypto\.randomUUID\(\)/);
 assert.match(app,/driverPayments\.filter\(p=>p\.consignment_id===selectedFreightWaybill\.id\)/);
});
