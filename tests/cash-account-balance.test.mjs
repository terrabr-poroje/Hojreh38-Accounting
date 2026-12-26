import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226270000_cash_account_balance_ledger_rpc.sql',import.meta.url),'utf8');
test('cash balances aggregate all tenant cash movements over opening balance',()=>{
 assert.ok(sql.includes('security invoker'));
 assert.ok(sql.includes('ca.tenant_id=p_tenant_id'));
 assert.ok(sql.includes('ct.tenant_id=ca.tenant_id'));
 assert.ok(sql.includes('ca.opening_balance+coalesce(sum'));
 assert.ok(sql.includes("ct.transaction_type='in'"));
});
test('cash balance RPC returns active accounts only and is authenticated',()=>{
 assert.ok(sql.includes('ca.is_active'));
 assert.ok(sql.includes('revoke all on function public.get_cash_account_balances'));
 assert.ok(sql.includes('to authenticated'));
});
