import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(
  new URL('../supabase/migrations/20261226233000_post_sales_invoice_receipts_atomically.sql', import.meta.url),
  'utf8',
);

test('receipt posting requires tenant membership, staff activation, and voucher/journal permissions', () => {
  assert.match(sql, /private\.is_tenant_member\(p_tenant_id\)/i);
  assert.match(sql, /staff_profiles sp[\s\S]*?sp\.is_active\s*=\s*true/i);
  assert.match(sql, /private\.has_tenant_permission\(p_tenant_id,\s*'financial_vouchers',\s*'create'\)/i);
  assert.match(sql, /private\.has_tenant_permission\(p_tenant_id,\s*'journal_entries',\s*'create'\)/i);
  assert.match(sql, /security invoker/i);
});

test('receipt parts accept split cash, POS and bank methods with tenant-owned active cash accounts', () => {
  assert.match(sql, /'cash','pos','bank_transfer','card_to_card','other'/i);
  assert.match(sql, /ca\.tenant_id\s*=\s*p_tenant_id[\s\S]*?ca\.is_active\s*=\s*true/i);
  assert.match(sql, /ca\.chart_account_id\s+is\s+not\s+null/i);
  assert.match(sql, /insert into public\.cash_transactions/i);
});

test('receipt allocations are constrained to the same customer and tenant and cannot exceed invoice or part balance', () => {
  assert.match(sql, /si\.tenant_id\s*=\s*p_tenant_id[\s\S]*?si\.buyer_party_id\s*=\s*p_party_id/i);
  assert.match(sql, /مبلغ تخصیص از مانده فاکتور بیشتر است/);
  assert.match(sql, /جمع تخصیص‌های این جزء از مبلغ دریافت بیشتر است/);
  assert.match(sql, /insert into public\.invoice_receipt_allocations/i);
  assert.match(sql, /update public\.sales_invoices[\s\S]*?payment_status\s*=\s*case/i);
});

test('receipt posting creates a balanced journal and supports idempotent retry', () => {
  assert.match(sql, /uq_financial_vouchers_tenant_idempotency/i);
  assert.match(sql, /uq_journal_entries_tenant_idempotency/i);
  assert.match(sql, /'1200'/);
  assert.match(sql, /public\.post_balanced_journal_entry\(/i);
  assert.match(sql, /revoke all on function public\.post_sales_invoice_receipt[\s\S]*?from public/i);
  assert.match(sql, /grant execute on function public\.post_sales_invoice_receipt[\s\S]*?to authenticated/i);
});
