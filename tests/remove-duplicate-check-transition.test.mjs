import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226318000_remove_duplicate_check_transition.sql',import.meta.url),'utf8');

test('only the persisted-check-account transition RPC remains',()=>{
 assert.match(sql,/drop function if exists public\.transition_check_status\(uuid,text,text,timestamptz,uuid\)/i);
});
