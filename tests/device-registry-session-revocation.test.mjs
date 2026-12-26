import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227001600_device_registry_and_session_revocation.sql',import.meta.url),'utf8');

test('device registration binds a random fingerprint to an active membership and auth session',()=>{
 assert.match(sql,/digest\(p_device_fingerprint,'sha256'\)/i);
 assert.match(sql,/auth\.sessions s where s\.id=p_auth_session_id and s\.user_id=auth\.uid\(\)/i);
 assert.match(sql,/device_fingerprint_hash/);
 assert.match(sql,/revoked_at is not null/i);
});

test('manager device and member session revocation invalidate auth sessions',()=>{
 assert.match(sql,/update auth\.sessions set not_after=now\(\)/i);
 assert.match(sql,/set_tenant_device_status/i);
 assert.match(sql,/revoke_tenant_member_sessions/i);
 assert.match(sql,/p_user_id=auth\.uid\(\)/i);
});
