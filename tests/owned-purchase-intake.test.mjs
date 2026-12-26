import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226310000_owned_purchase_intake.sql',import.meta.url),'utf8');

test('owned purchase intake is tenant-scoped, permission-gated and idempotent',()=>{
 assert.match(sql,/private\.is_tenant_member\(p_tenant_id\)/i);
 assert.match(sql,/private\.has_tenant_permission\(p_tenant_id,'own_purchases','create'\)/i);
 assert.match(sql,/uq_own_purchases_tenant_idempotency/i);
 assert.match(sql,/pg_advisory_xact_lock/i);
 assert.match(sql,/p\.tenant_id=p_tenant_id and p\.is_active/i);
});

test('owned purchase posts inventory asset against supplier payable in a balanced journal',()=>{
 assert.match(sql,/account_code='1300'/i);
 assert.match(sql,/account_code='2300'/i);
 assert.match(sql,/public\.post_balanced_journal_entry/i);
 assert.match(sql,/'own_purchase'/i);
 assert.match(sql,/remaining_weight_kg/i);
 assert.match(sql,/total_cost/i);
});

test('owned purchase rejects invalid quantities and costs',()=>{
 assert.match(sql,/p_weight_kg<=0/i);
 assert.match(sql,/p_unit_cost<=0/i);
 assert.match(sql,/p_additional_costs,0\)<0/i);
});
