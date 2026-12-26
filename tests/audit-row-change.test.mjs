import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(
  new URL('../supabase/migrations/20261226210000_fix_tenant_scoped_audit_row_trigger.sql', import.meta.url),
  'utf8',
);

test('audit trigger records tenant id for tenant-scoped rows', () => {
  assert.match(sql, /v_tenant_id\s*:=\s*nullif\(row_data->>'tenant_id',[\s\S]*?\)::uuid/i);
  assert.match(sql, /insert into public\.audit_log\s*\(\s*tenant_id,\s*table_name/i);
  assert.match(sql, /if v_tenant_id is null then[\s\S]*?raise exception/i);
});

test('audit trigger keeps old/new row snapshots and runs as definer with empty search path', () => {
  assert.match(sql, /security definer/i);
  assert.match(sql, /set search_path = ''/i);
  assert.match(sql, /case when tg_op in \('UPDATE','DELETE'\) then to_jsonb\(old\)/i);
  assert.match(sql, /case when tg_op in \('INSERT','UPDATE'\) then to_jsonb\(new\)/i);
});
