import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(
  new URL('../supabase/migrations/20261226220000_fix_tenant_scoped_cash_movement_triggers.sql', import.meta.url),
  'utf8',
);

test('settlement cash movement includes tenant and validates the active cash account', () => {
  assert.match(sql, /insert into public\.cash_transactions\s*\(\s*tenant_id,\s*cash_account_id/i);
  assert.match(sql, /new\.tenant_id,\s*new\.cash_account_id/i);
  assert.match(sql, /ca\.tenant_id\s*=\s*new\.tenant_id/i);
  assert.match(sql, /ca\.is_active\s*=\s*true/i);
  assert.match(sql, /security definer/i);
});

test('consignment expense cash movement is tenant-scoped', () => {
  assert.match(sql, /where tenant_id\s*=\s*old\.tenant_id[\s\S]*?source_type\s*=\s*'consignment_expense'/i);
  assert.match(sql, /new\.tenant_id,\s*new\.cash_account_id,\s*'out'/i);
});
