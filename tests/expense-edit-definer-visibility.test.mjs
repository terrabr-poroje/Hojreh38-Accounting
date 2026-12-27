import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227004500_hide_expense_edit_definer.sql',import.meta.url),'utf8');
test('expense edit privileged implementation is private and public wrapper is invoker-only',()=>{
 assert.match(sql,/set schema private/i);
 assert.match(sql,/update_consignment_expense_internal/i);
 assert.match(sql,/security invoker/i);
 assert.match(sql,/from public,anon/i);
 assert.match(sql,/to authenticated/i);
});
