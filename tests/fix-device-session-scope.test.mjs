import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227001700_fix_device_session_scope.sql',import.meta.url),'utf8');

test('revoking one device invalidates only its bound auth session',()=>{
 assert.match(sql,/where id=v_device\.auth_session_id and user_id=v_user/i);
 assert.doesNotMatch(sql,/id in \([\s\S]*?select d\.auth_session_id from public\.device_registry/i);
});

test('registering a fresh session on the same device expires the previous session',()=>{
 assert.match(sql,/v_device\.auth_session_id<>p_auth_session_id/i);
 assert.match(sql,/where id=v_device\.auth_session_id and user_id=auth\.uid\(\)/i);
});
