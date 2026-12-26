import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226280000_post_sales_returns_with_stock_and_accounting.sql',import.meta.url),'utf8');
test('sales return is tenant scoped and permission checked',()=>{
 assert.ok(sql.includes('private.is_tenant_member(p_tenant_id)'));
 assert.ok(sql.includes("sales_returns','create'"));
 assert.ok(sql.includes("journal_entries','create'"));
});
test('return is linked to a posted original invoice and is idempotent',()=>{
 assert.ok(sql.includes("v_invoice.status<>'posted'"));
 assert.ok(sql.includes('idempotency_key'));
 assert.ok(sql.includes('pg_advisory_xact_lock'));
});
test('return is bounded by the unreturned source allocation',()=>{
 assert.ok(sql.includes('sales_line_allocations'));
 assert.ok(sql.includes('v_remaining_weight'));
 assert.ok(sql.includes('v_remaining_amount'));
 assert.ok(sql.includes('مقدار برگشتی از مقدار فروش‌رفته بیشتر است'));
});
test('return restores original consignment stock or records damaged goods',()=>{
 assert.ok(sql.includes("v_destination not in ('source','damaged')"));
 assert.ok(sql.includes('remaining_weight_kg=remaining_weight_kg+v_weight'));
 assert.ok(sql.includes('remaining_units=remaining_units+v_units'));
});
test('return posts buyer credit and reverses owner commission with a balanced journal',()=>{
 assert.ok(sql.includes("account_code='2100'"));
 assert.ok(sql.includes("account_code='4100'"));
 assert.ok(sql.includes("account_code='1200'"));
 assert.ok(sql.includes('public.post_balanced_journal_entry('));
});
test('return documents are immutable to public role',()=>{
 assert.ok(sql.includes('revoke all on function public.record_sales_return'));
 assert.ok(sql.includes('from public'));
});

test('labor deduction is applied only after returned goods total is known',()=>{
 const fix=readFileSync(new URL('../supabase/migrations/20261226282000_fix_return_labor_constraint_order.sql',import.meta.url),'utf8');
 assert.ok(fix.includes("nullif(trim(p_reason),''),0,0,0,'posted'"));
 assert.ok(fix.includes('labor_deduction=v_labor'));
});
