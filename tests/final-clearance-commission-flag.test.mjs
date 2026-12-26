import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226329000_final_clearance_commission_flag.sql',import.meta.url),'utf8');

test('final clearance applies the same per-sale commission toggle as owner settlement',()=>{
 assert.match(sql,/cs\.use_consignment_commission then[\s\S]*?else 0 end/i);
 assert.match(sql,/final clearance commission expression not found/i);
 assert.match(sql,/final clearance returned commission expression not found/i);
});
