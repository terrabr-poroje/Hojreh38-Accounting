import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227002000_remove_duplicate_financial_period_index.sql',import.meta.url),'utf8');

test('financial periods keep the constraint-backed unique index and remove the duplicate',()=>{
 assert.match(sql,/drop index if exists public\.uq_financial_periods_tenant_name/i);
 assert.doesNotMatch(sql,/drop constraint/i);
});
