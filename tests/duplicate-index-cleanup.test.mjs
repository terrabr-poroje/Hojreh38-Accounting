import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226300000_remove_duplicate_idempotency_indexes.sql',import.meta.url),'utf8');
test('duplicate idempotency indexes are removed without dropping the retained unique indexes',()=>{
 assert.ok(sql.includes('drop index if exists public.uq_journal_entry_idempotency'));
 assert.ok(sql.includes('drop index if exists public.uq_sales_invoices_tenant_idempotency'));
 assert.ok(!sql.includes('drop index if exists public.uq_journal_entries_tenant_idempotency'));
 assert.ok(!sql.includes('drop index if exists public.uq_sales_invoice_tenant_idempotency'));
});
