import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(new URL('../supabase/migrations/20261226234500_issue_accounted_consignment_sales_invoices.sql', import.meta.url),'utf8');

test('invoice issuance validates kind, tenant staff and required permissions',()=>{
 assert.match(sql,/p_invoice_kind not in \('cash','credit'\)/i);
 assert.match(sql,/private\.is_tenant_member\(v_tenant_id\)/i);
 assert.match(sql,/private\.has_tenant_permission\(v_tenant_id,'sales_invoices','create'\)/i);
 assert.match(sql,/private\.has_tenant_permission\(v_tenant_id,'journal_entries','create'\)/i);
 assert.match(sql,/security invoker/i);
});

test('cash invoices require full initial payment and credit invoices may carry partial receipts',()=>{
 assert.match(sql,/p_invoice_kind='cash' and v_receipt_total <> v_subtotal\+v_labor/i);
 assert.match(sql,/v_receipt_total > v_subtotal\+v_labor/i);
 assert.match(sql,/post_sales_invoice_receipt\(/i);
});

test('invoice journal allocates net sales between consignor payable and commission income',()=>{
 assert.match(sql,/account_code='2100'/i);
 assert.match(sql,/account_code='4100'/i);
 assert.match(sql,/commission_percent_rate > 0/i);
 assert.match(sql,/commission_per_kg/i);
 assert.match(sql,/commission_per_unit/i);
 assert.match(sql,/public\.post_balanced_journal_entry\(/i);
 assert.match(sql,/if v_owner_payable > 0 then/i);
 assert.match(sql,/if v_commission > 0 then/i);
});

test('invoice issuance is idempotent and exposes RPC only to authenticated users',()=>{
 assert.match(sql,/uq_sales_invoices_tenant_idempotency/i);
 assert.match(sql,/pg_advisory_xact_lock/i);
 assert.match(sql,/revoke all on function public\.issue_consignment_sales_invoice[\s\S]*?from public/i);
 assert.match(sql,/grant execute on function public\.issue_consignment_sales_invoice[\s\S]*?to authenticated/i);
});
