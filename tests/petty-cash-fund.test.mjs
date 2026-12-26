import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226293000_petty_cash_fund_management.sql',import.meta.url),'utf8');
test('petty cash fund requires active tenant staff and permission',()=>{
 assert.ok(sql.includes('private.is_tenant_member(p_tenant_id)'));
 assert.ok(sql.includes("petty_cash','create'"));
});
test('petty cash fund is linked to an active cash account and active staff owner',()=>{
 assert.ok(sql.includes("ca.account_type='cash'"));
 assert.ok(sql.includes('sp.user_id=p_responsible_user_id'));
 assert.ok(sql.includes('sp.is_active'));
});
test('one active petty cash fund per cash account and authenticated RPC',()=>{
 assert.ok(sql.includes('petty_cash_one_active_fund_per_account'));
 assert.ok(sql.includes('revoke all on function public.create_petty_cash_fund'));
 assert.ok(sql.includes('to authenticated'));
});
