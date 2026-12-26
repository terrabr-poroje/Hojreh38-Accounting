import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227001200_audit_staff_and_access_changes.sql',import.meta.url),'utf8');

test('staff, membership, custom permission, device and portal session changes are audited',()=>{
 for(const table of ['staff_profiles','tenant_memberships','member_permissions','device_registry','counterparty_portal_sessions']){
  assert.match(sql,new RegExp('after insert or update or delete on public\\.'+table,'i'));
 }
 assert.equal((sql.match(/execute function public\.audit_row_change\(\)/g)||[]).length,5);
});
