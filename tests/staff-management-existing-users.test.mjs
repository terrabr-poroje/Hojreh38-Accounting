import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227001100_staff_management_existing_users.sql',import.meta.url),'utf8');

test('staff management only links existing users and prevents manager escalation',()=>{
 assert.match(sql,/p_role_code not in \('accountant','seller','cashier','warehouse','custom'\)/i);
 assert.match(sql,/p_user_id=auth\.uid\(\)/i);
 assert.match(sql,/role_code='manager'/i);
 assert.match(sql,/references auth\.users/i) === false;
});

test('staff role and active status stay synchronized across membership and profile',()=>{
 assert.match(sql,/insert into public\.tenant_memberships/i);
 assert.match(sql,/insert into public\.staff_profiles/i);
 assert.match(sql,/update public\.tenant_memberships set is_active/i);
 assert.match(sql,/update public\.staff_profiles set is_active/i);
});
