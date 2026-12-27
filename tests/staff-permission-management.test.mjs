import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227004300_staff_permission_management_rpc.sql',import.meta.url),'utf8');
test('staff permission updates require tenant manager and validate catalog codes',()=>{
 assert.match(sql,/private\.has_tenant_role\(p_tenant_id,array\['manager'\]/i);
 assert.match(sql,/v_allowed text\[\]/i);
 assert.match(sql,/coalesce\(v_resource,'\'\)\|\|':'\|\|coalesce\(v_action,'\'\)<>all\(v_allowed\)/i);
});
test('manager and accountant default roles cannot be overridden through custom permissions',()=>{
 assert.match(sql,/v_role in \('manager','accountant'\)/i);
 assert.match(sql,/delete from public\.member_permissions/);
 assert.match(sql,/insert into public\.member_permissions/);
});
