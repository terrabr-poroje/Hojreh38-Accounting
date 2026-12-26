import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226312000_fix_own_purchase_identity.sql',import.meta.url),'utf8');

test('owned purchase uses the database identity for purchase numbering',()=>{
 assert.match(sql,/insert into public\.own_purchases\(tenant_id,supplier_party_id/i);
 assert.doesNotMatch(sql,/insert into public\.own_purchases\([^)]*purchase_no/i);
 assert.match(sql,/select purchase_no into v_purchase_no/i);
});
