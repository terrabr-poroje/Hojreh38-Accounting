import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227000900_financial_period_lifecycle.sql',import.meta.url),'utf8');

test('financial periods are tenant-scoped, non-overlapping and immutable after creation',()=>{
 assert.match(sql,/financial_periods','create'/i);
 assert.match(sql,/daterange\(fp\.starts_on,fp\.ends_on,'\[\]'\) && daterange/i);
 assert.match(sql,/period dates cannot change|بازه زمانی دوره مالی پس از ایجاد قابل تغییر نیست/i);
 assert.match(sql,/opening_period_id/i);
});

test('closing and reopening periods require permissions and audit reasons',()=>{
 assert.match(sql,/financial_periods','close'/i);
 assert.match(sql,/financial_periods','reopen'/i);
 assert.match(sql,/close_note=trim\(p_note\)/i);
 assert.match(sql,/reopen_reason=trim\(p_reason\)/i);
 assert.match(sql,/app\.close_financial_period/i);
 assert.match(sql,/app\.reopen_financial_period/i);
});

test('journal entries cannot be posted or changed outside an open configured period',()=>{
 assert.match(sql,/guard_journal_entry_period/i);
 assert.match(sql,/تاریخ سند خارج از تمام دوره‌های مالی تعریف‌شده نیست/i);
 assert.match(sql,/دوره مالی مربوط به این تاریخ بسته است/i);
 assert.match(sql,/حذف سند روزنامه ممنوع است/i);
});
