import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(
  new URL('../supabase/migrations/20261226223000_add_balanced_journal_entry_posting_rpc.sql', import.meta.url),
  'utf8',
);

test('journal posting requires active membership and journal permission', () => {
  assert.match(sql, /private\.is_tenant_member\(p_tenant_id\)/i);
  assert.match(sql, /staff_profiles sp[\s\S]*?sp\.is_active\s*=\s*true/i);
  assert.match(sql, /private\.has_tenant_permission\(p_tenant_id,\s*'journal_entries',\s*'create'\)/i);
  assert.match(sql, /security invoker/i);
});

test('journal posting enforces balanced positive debit and credit totals', () => {
  assert.match(sql, /v_total_debit\s*<>\s*v_total_credit/i);
  assert.match(sql, /jsonb_array_length\(p_lines\)\s*<\s*2/i);
  assert.match(sql, /v_debit\s*>\s*0\s+and\s+v_credit\s*>\s*0/i);
  assert.match(sql, /insert into public\.journal_lines/i);
});

test('journal posting validates tenant ownership of accounts and references', () => {
  assert.match(sql, /ca\.tenant_id\s*=\s*p_tenant_id/i);
  assert.match(sql, /p\.tenant_id\s*=\s*p_tenant_id/i);
  assert.match(sql, /c\.tenant_id\s*=\s*p_tenant_id/i);
  assert.match(sql, /ca\.tenant_id\s*=\s*p_tenant_id[\s\S]*?ca\.is_active/i);
});

test('journal posting is idempotent and not public executable', () => {
  assert.match(sql, /uq_journal_entry_idempotency|idempotency_key\s*=\s*trim\(p_idempotency_key\)/i);
  assert.match(sql, /revoke all on function public\.post_balanced_journal_entry[\s\S]*?from public/i);
  assert.match(sql, /grant execute on function public\.post_balanced_journal_entry[\s\S]*?to authenticated/i);
});
