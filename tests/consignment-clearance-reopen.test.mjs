import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const summarySql=readFileSync(new URL('../supabase/migrations/20261226326000_consignment_clearance_and_reopen.sql',import.meta.url),'utf8');
const finalSql=readFileSync(new URL('../supabase/migrations/20261227000800_consignment_final_clearance_and_reopen.sql',import.meta.url),'utf8');

test('clearance summary uses the same commission basis and owner-paid expenses as settlements',()=>{
 assert.match(summarySql,/when x\.commission_percent_rate>0[\s\S]*?else round\(x\.weight_kg\*x\.commission_per_kg\+x\.units\*x\.commission_per_unit,2\)/i);
 assert.match(summarySql,/x\.paid_by='shop'/i);
 assert.match(summarySql,/returned_owner_share/i);
});

test('final clearance requires zero item stock, zero owner due, paid freight and a reason',()=>{
 assert.match(finalSql,/sum\(ci\.remaining_weight_kg\)/i);
 assert.match(finalSql,/sum\(ci\.remaining_units\)/i);
 assert.match(finalSql,/abs\(v_due\)>0\.01/i);
 assert.match(finalSql,/length\(trim\(coalesce\(p_note,''\)\)\)<3/i);
 assert.match(finalSql,/close_reason=trim\(p_note\)/i);
 assert.match(finalSql,/کرایه راننده هنوز تسویه نشده/i);
});

test('closed consignments can only be reopened by tenant-authorized staff with a reason and audit fields',()=>{
 assert.match(finalSql,/private\.has_tenant_permission\(c\.tenant_id,'consignments','update'\)/i);
 assert.match(finalSql,/reopened_at=now\(\),reopened_by=auth\.uid\(\)/i);
 assert.match(finalSql,/reopen_reason=trim\(p_reason\)/i);
});
