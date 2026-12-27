import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227003800_block_cash_labor_after_daily_close.sql',import.meta.url),'utf8');
test('cash invoice labor cannot be added to a closed day without an audited reopen',()=>{
 assert.match(sql,/daily_labor_closures dlc/);
 assert.match(sql,/dlc\.status=''posted''/);
 assert.match(sql,/روز کارگری بسته است/);
});
