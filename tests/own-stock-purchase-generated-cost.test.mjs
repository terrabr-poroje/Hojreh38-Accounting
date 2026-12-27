import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(new URL('../supabase/migrations/20261227002500_fix_generated_own_purchase_cost_column.sql', import.meta.url), 'utf8');

test('owned-stock purchase writes remaining weight and unit balances but leaves generated total_cost to PostgreSQL', () => {
  assert.match(sql, /unit_cost,additional_costs,remaining_weight_kg,remaining_units/i);
  assert.doesNotMatch(sql, /unit_cost,additional_costs,total_cost/i);
  assert.match(sql, /round\(p_weight_kg,3\),round\(coalesce\(p_units,0\),3\)/i);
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
