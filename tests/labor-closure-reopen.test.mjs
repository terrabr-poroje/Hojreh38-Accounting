import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227003700_audited_labor_closure_reopen.sql',import.meta.url),'utf8');
test('daily labor closure reopening requires a reason and records who and when',()=>{
 assert.match(sql,/reopen_reason text/);
 assert.match(sql,/reopened_by uuid/);
 assert.match(sql,/reopened_at timestamptz/);
 assert.match(sql,/length\(trim\(p_reason\)\)<5/i);
 assert.match(sql,/status='reversed'/i);
});
test('new credit labor cannot be added to a closed collection day without reopening',()=>{
 assert.match(sql,/dlc\.status=''posted''/i);
 assert.match(sql,/روز دریافت کارگری بسته است/);
});
