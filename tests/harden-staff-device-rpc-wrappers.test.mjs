import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227002100_harden_staff_device_rpc_wrappers.sql',import.meta.url),'utf8');

test('privileged staff and device operations are private definer implementations behind invoker wrappers',()=>{
 for (const name of ['register_current_device','revoke_tenant_member_sessions','set_tenant_device_status','set_tenant_staff_status']) {
  assert.match(sql,new RegExp('CREATE OR REPLACE FUNCTION private\\.'+name));
  assert.match(sql,new RegExp('create or replace function public\\.'+name+'[\\s\\S]*?security invoker','i'));
 }
 assert.match(sql,/set search_path to ''''/i);
 assert.match(sql,/grant execute on function private\.revoke_tenant_member_sessions/i);
});
