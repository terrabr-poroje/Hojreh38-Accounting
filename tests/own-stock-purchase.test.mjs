import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(new URL('../supabase/migrations/20261227002300_fix_own_purchase_cost_and_unit_balances.sql', import.meta.url), 'utf8');

test('owned-stock purchase stores full landed cost and both remaining quantity balances', () => {
  assert.match(sql, /unit_cost,additional_costs,remaining_weight_kg,remaining_units/i);
  assert.doesNotMatch(sql, /additional_costs,total_cost,remaining_weight_kg/i);
  assert.match(sql, /round\(p_weight_kg,3\),round\(coalesce\(p_units,0\),3\)/i);
  assert.match(sql, /v_total numeric\(18,2\)/i);
  assert.match(sql, /round\(p_unit_cost,2\),round\(coalesce\(p_additional_costs,0\),2\)/i);
  assert.match(sql, /'own_purchase',v_id/i);
});

test('owned-stock purchase posts inventory debit against supplier payable', () => {
  assert.match(sql, /account_code='1300'/i);
  assert.match(sql, /account_code='2300'/i);
  assert.match(sql, /public\.post_balanced_journal_entry\(/i);
});

test('owned-stock purchase remains tenant scoped, permission checked and idempotent', () => {
  assert.match(sql, /private\.is_tenant_member\(p_tenant_id\)/i);
  assert.match(sql, /private\.has_tenant_permission\(p_tenant_id,'own_purchases','create'\)/i);
  assert.match(sql, /pg_advisory_xact_lock/i);
  assert.match(sql, /revoke all on function public\.record_own_purchase[\s\S]*?from public/i);
  assert.match(sql, /grant execute on function public\.record_own_purchase[\s\S]*?to authenticated/i);
});
