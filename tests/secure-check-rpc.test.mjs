import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226318000_secure_check_rpc_entrypoints.sql',import.meta.url),'utf8');

test('checks cannot be inserted or status-updated directly outside guarded RPCs',()=>{
 assert.match(sql,/drop policy if exists checks_insert/i);
 assert.match(sql,/drop policy if exists checks_update/i);
 assert.match(sql,/private\.create_check_with_event/i);
 assert.match(sql,/private\.transition_check_status/i);
 assert.match(sql,/security definer/i);
});

test('public check RPC entrypoints remain invoker wrappers',()=>{
 assert.match(sql,/public\.create_check_with_event[\s\S]*?security invoker/i);
 assert.match(sql,/public\.transition_check_status[\s\S]*?security invoker/i);
});

test('rounded check amount and bounced-to-returned transition avoid duplicate reversal',()=>{
 assert.match(sql,/v_amount:=round\(p_amount,2\)/i);
 assert.match(sql,/p_new_status='bounced' or \(p_new_status='returned_to_issuer' and v_check\.status<>'bounced'\)/i);
});
