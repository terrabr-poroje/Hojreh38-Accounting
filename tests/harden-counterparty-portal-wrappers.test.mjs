import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227002200_harden_counterparty_portal_rpc_wrappers.sql',import.meta.url),'utf8');

test('public portal endpoints are invoker wrappers over token-validated private functions',()=>{
 assert.match(sql,/create or replace function public\.get_counterparty_portal_snapshot[\s\S]*?security invoker/i);
 assert.match(sql,/create or replace function public\.update_counterparty_portal_phone[\s\S]*?security invoker/i);
 assert.match(sql,/grant execute on function private\.get_counterparty_portal_snapshot\(text\) to anon,authenticated/i);
 assert.match(sql,/grant execute on function private\.update_counterparty_portal_phone\(text,text\) to anon,authenticated/i);
 assert.match(sql,/set search_path=''/i);
});
