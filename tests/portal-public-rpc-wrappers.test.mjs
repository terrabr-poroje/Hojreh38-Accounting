import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227001400_portal_public_rpc_definer_wrappers.sql',import.meta.url),'utf8');

test('anonymous portal RPC wrappers use fixed search path and definer privileges',()=>{
 assert.match(sql,/get_counterparty_portal_snapshot\(p_token text\)[\s\S]*?security definer[\s\S]*?set search_path = ''/i);
 assert.match(sql,/update_counterparty_portal_phone\(p_token text,p_phone text\)[\s\S]*?security definer[\s\S]*?set search_path = ''/i);
 assert.match(sql,/to anon,authenticated/i);
});
