import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(
  new URL('../supabase/migrations/20261226204500_lock_down_document_idempotency_table.sql', import.meta.url),
  'utf8',
);

test('idempotency coordination table is inaccessible to browser roles', () => {
  assert.match(sql, /revoke all on table public\.document_idempotency from anon, authenticated/i);
  assert.match(sql, /grant all on table public\.document_idempotency to service_role/i);
});
