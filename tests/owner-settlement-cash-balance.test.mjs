import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226291000_validate_owner_settlement_cash_balances.sql',import.meta.url),'utf8');
test('owner settlement locks referenced cash accounts in stable order',()=>{
 assert.ok(sql.includes('order by ca.id for update of ca'));
});
test('owner settlement aggregates split payments by account and validates cash availability',()=>{
 assert.ok(sql.includes('v_requested'));
 assert.ok(sql.includes('v_available'));
 assert.ok(sql.includes("group by (value->>'cash_account_id')::uuid"));
 assert.ok(sql.includes('موجودی حساب تسویه کافی نیست'));
});
test('owner settlement continues to post cash movements and balanced journal',()=>{
 assert.ok(sql.includes('public.financial_voucher_parts'));
 assert.ok(sql.includes('public.post_balanced_journal_entry('));
});
