import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226311000_owned_purchase_invoker_hardening.sql',import.meta.url),'utf8');

test('owned purchase RPC executes under caller RLS context',()=>{
 assert.match(sql,/security invoker/i);
 assert.doesNotMatch(sql,/security definer/i);
});
