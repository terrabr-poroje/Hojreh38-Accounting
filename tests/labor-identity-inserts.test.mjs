import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227003500_fix_labor_identity_inserts.sql',import.meta.url),'utf8');
test('labor entries use database-generated identity entry numbers',()=>{
 assert.match(sql,/v_new:='insert into public\.labor_entries\(\s*tenant_id,entry_type,entry_date,amount,source_invoice_ids/i);
 assert.match(sql,/v_new:='insert into public\.labor_entries\(tenant_id,entry_type,entry_date,amount,source_invoice_ids/i);
});
