import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226326000_consignment_clearance_and_reopen.sql',import.meta.url),'utf8');

test('clearance summary uses the same commission basis and owner-paid expenses as settlements',()=>{
 assert.match(sql,/when x\.commission_percent_rate>0[\s\S]*?else round\(x\.weight_kg\*x\.commission_per_kg\+x\.units\*x\.commission_per_unit,2\)/i);
 assert.match(sql,/x\.paid_by='shop'/i);
 assert.match(sql,/returned_owner_share/i);
});

test('final clearance requires zero item stock, zero owner due and a reason',()=>{
 assert.match(sql,/remaining_units/i);
 assert.match(sql,/abs\(coalesce\(v_due,0\)\)>0\.01/i);
 assert.match(sql,/nullif\(trim\(p_note\),' '\)/i);
 assert.match(sql,/close_reason=trim\(p_note\)/i);
});

test('closed consignments can only be reopened by tenant-authorized staff with a reason and audit fields',()=>{
 assert.match(sql,/private\.has_tenant_permission\(c\.tenant_id,'consignments','update'\)/i);
 assert.match(sql,/reopened_by=auth\.uid\(\),reopened_at=now\(\),reopen_reason=trim\(p_reason\)/i);
});
