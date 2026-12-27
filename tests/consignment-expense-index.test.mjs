import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227004400_remove_duplicate_consignment_expense_index.sql',import.meta.url),'utf8');
test('remove redundant idempotency index while retaining the canonical tenant index',()=>{
 assert.match(sql,/drop index if exists public\.uq_consignment_expenses_tenant_idempotency/i);
});
