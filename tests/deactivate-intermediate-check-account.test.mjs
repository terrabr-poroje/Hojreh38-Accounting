import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226319000_deactivate_intermediate_check_account.sql',import.meta.url),'utf8');

test('unused intermediate check payable account is disabled only when it has no postings',()=>{
 assert.match(sql,/account_code='2210'/i);
 assert.match(sql,/is_active=false,allow_posting=false/i);
 assert.match(sql,/not exists\(select 1 from public\.journal_lines/i);
});
