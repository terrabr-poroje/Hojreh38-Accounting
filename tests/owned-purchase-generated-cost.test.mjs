import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226313000_fix_own_purchase_generated_cost.sql',import.meta.url),'utf8');

test('owned purchase leaves generated total cost to PostgreSQL',()=>{
 assert.match(sql,/insert into public\.own_purchases\(tenant_id,supplier_party_id[\s\S]*?additional_costs,remaining_weight_kg/i);
 assert.doesNotMatch(sql,/insert into public\.own_purchases\([^)]*total_cost/i);
 assert.match(sql,/v_total := round\(p_weight_kg\*p_unit_cost/i);
});
