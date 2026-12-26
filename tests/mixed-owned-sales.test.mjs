import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226314000_mixed_consignment_owned_sales.sql',import.meta.url),'utf8');

test('invoice allocation supports consignment and owned purchase lots in one invoice',()=>{
 assert.match(sql,/v_source='consignment'/i);
 assert.match(sql,/v_source='own_purchase'/i);
 assert.match(sql,/sales_line_allocations/i);
 assert.match(sql,/update public\.own_purchases set remaining_weight_kg/i);
 assert.match(sql,/موجودی ملکی برای این مقدار فروش کافی نیست/i);
});

test('owned inventory sales post revenue and weighted-average cost of goods sold',()=>{
 assert.match(sql,/account_code='4400'/i);
 assert.match(sql,/account_code='6000'/i);
 assert.match(sql,/account_code='1300'/i);
 assert.match(sql,/v_own\.allocated_weight_kg\*v_own\.total_cost\/nullif\(v_own\.weight_kg,0\)/i);
 assert.match(sql,/public\.post_balanced_journal_entry/i);
});

test('consignment commission and initial receipt flows remain in the mixed invoice function',()=>{
 assert.match(sql,/commission_percent_rate/i);
 assert.match(sql,/recorded|post_sales_invoice_receipt/i);
 assert.match(sql,/p_invoice_kind='cash'/i);
});
