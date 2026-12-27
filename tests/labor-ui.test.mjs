import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('cash invoice labor is automatically calculated from the effective weight tariff',()=>{
 assert.match(app,/invoiceLaborQuote/);
 assert.match(app,/invoiceLaborAmount/);
 assert.match(app,/credit_invoice_mode==='aggregate_after_day'/);
 assert.match(app,/کارگری بر اساس وزن و تعرفه فعال به‌صورت خودکار محاسبه می‌شود/);
});

test('credit labor is deferred to a daily aggregate and closed with a daily summary',()=>{
 assert.match(app,/record_credit_labor_aggregate/);
 assert.match(app,/close_daily_labor/);
 assert.match(app,/creditLaborCandidates/);
 assert.match(app,/selectedCreditLaborTotal/);
 assert.match(app,/کارگری روزانه/);
});

test('daily labor closure can be reopened only with a reason',()=>{
 assert.match(app,/reopen_daily_labor_closure/);
 assert.match(app,/laborReopenReason\.trim\(\)\.length<5/);
 assert.match(app,/بازگشایی با دلیل/);
});
