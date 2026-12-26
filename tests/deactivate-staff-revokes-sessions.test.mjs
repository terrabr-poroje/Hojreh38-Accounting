import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227001800_deactivate_staff_revokes_sessions.sql',import.meta.url),'utf8');

test('deactivating staff revokes auth sessions and registered devices in the same transaction',()=>{
 assert.match(sql,/security definer/i);
 assert.match(sql,/update auth\.sessions set not_after=now\(\)/i);
 assert.match(sql,/update public\.device_registry set revoked_at=coalesce\(revoked_at,now\(\)/i);
 assert.match(sql,/p_user_id=auth\.uid\(\)/i);
 assert.match(sql,/role_code='manager'/i);
});
