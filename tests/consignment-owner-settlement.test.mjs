import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql=readFileSync(new URL('../supabase/migrations/20261226240000_record_split_consignment_owner_settlements.sql',import.meta.url),'utf8');

test('settlement requires active tenant staff and settlement, voucher and journal permissions',()=>{
 assert.match(sql,/private\.is_tenant_member\(v_tenant_id\)/i);
 assert.match(sql,/private\.has_tenant_permission\(v_tenant_id,'settlements','create'\)/i);
 assert.match(sql,/private\.has_tenant_permission\(v_tenant_id,'financial_vouchers','create'\)/i);
 assert.match(sql,/private\.has_tenant_permission\(v_tenant_id,'journal_entries','create'\)/i);
});

test('owner due calculation deducts commission, only shop-paid owner expenses and previous payouts',()=>{
 assert.match(sql,/gross_amount-cs\.discount_amount/i);
 assert.match(sql,/commission_percent_rate>0/i);
 assert.match(sql,/commission_per_kg/i);
 assert.match(sql,/ce\.charged_to='owner' and ce\.paid_by='shop'/i);
 assert.match(sql,/s\.direction='pay_to_party'/i);
});

test('split payment parts create linked settlement rows, cash movements and balanced accounting',()=>{
 assert.match(sql,/flow_direction,payment_method,cash_account_id/i);
 assert.match(sql,/voucher_id,voucher_part_id/i);
 assert.match(sql,/insert into public\.settlements/i);
 assert.match(sql,/public\.post_balanced_journal_entry\(/i);
 assert.match(sql,/account_code='2100'/i);
});

test('payout cannot exceed the open consignor balance and retry is idempotent',()=>{
 assert.match(sql,/v_total_paid>v_total_due/i);
 assert.match(sql,/pg_advisory_xact_lock/i);
 assert.match(sql,/idempotency_key=v_key/i);
 assert.match(sql,/revoke all on function public\.record_consignment_owner_settlement[\s\S]*?from public/i);
});
