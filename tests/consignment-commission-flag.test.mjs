import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226327000_consignment_commission_flag_consistency.sql',import.meta.url),'utf8');

test('owner settlement commission respects the per-sale commission toggle',()=>{
 assert.match(sql,/cs\.use_consignment_commission then[\s\S]*?else 0 end/i);
 assert.match(sql,/settlement commission expression not found/i);
 assert.match(sql,/settlement return commission expression not found/i);
});

test('both clearance views use the same commission toggle for returned owner share',()=>{
 assert.match(sql,/financial summary return commission expression not found/i);
 assert.match(sql,/clearance preview return commission expression not found/i);
 assert.match(sql,/security_invoker=true/i);
});
