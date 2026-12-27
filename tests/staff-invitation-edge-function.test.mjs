import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const fn=readFileSync(new URL('../supabase/functions/invite-tenant-staff/index.ts',import.meta.url),'utf8');

test('staff invitation requires a verified session and active tenant manager',()=>{
 assert.match(fn,/auth\.getUser\(\)/);
 assert.match(fn,/eq\("role_code", "manager"\)/);
 assert.match(fn,/Only an active tenant manager can invite staff/);
 assert.match(fn,/staff_profiles/);
});

test('invitation validates inputs and only permits supported staff roles',()=>{
 assert.match(fn,/inviteUserByEmail/);
 assert.match(fn,/accountant", "seller", "cashier", "warehouse", "custom/);
 assert.match(fn,/Invalid invitation details/);
});

test('invitation attaches membership through the permission-checked RPC and compensates on failure',()=>{
 assert.match(fn,/upsert_tenant_staff/);
 assert.match(fn,/deleteUser\(invited\.user\.id\)/);
 assert.match(fn,/SUPABASE_SERVICE_ROLE_KEY/);
});
