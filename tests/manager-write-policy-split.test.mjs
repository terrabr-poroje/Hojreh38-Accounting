import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227004200_split_manager_write_policies.sql',import.meta.url),'utf8');
test('manager write policies are command-specific and retain tenant-role guards',()=>{
 assert.equal((sql.match(/for insert to authenticated/g)||[]).length,14);
 assert.equal((sql.match(/for update to authenticated/g)||[]).length,14);
 assert.equal((sql.match(/for delete to authenticated/g)||[]).length,14);
 assert.equal((sql.match(/private\.has_tenant_role\(tenant_id, ARRAY\['manager'::text\]\)/g)||[]).length,56);
 assert.doesNotMatch(sql,/for all to authenticated/i);
});
