import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226290000_party_ledger_report_rpc.sql',import.meta.url),'utf8');
test('party ledger requires tenant staff and read permissions',()=>{
 assert.ok(sql.includes('private.is_tenant_member(p_tenant_id)'));
 assert.ok(sql.includes("journal_entries','read'"));
 assert.ok(sql.includes("journal_lines','read'"));
 assert.ok(sql.includes('p.id=p_party_id and p.tenant_id=p_tenant_id'));
});
test('party ledger calculates opening and running balance by date range',()=>{
 assert.ok(sql.includes('entry_date<p_from'));
 assert.ok(sql.includes('entry_date>=p_from'));
 assert.ok(sql.includes('entry_date<=p_to'));
 assert.ok(sql.includes('sum(r.debit-r.credit) over'));
});
test('party ledger includes posted journal lines only and is authenticated',()=>{
 assert.ok(sql.includes("je.status='posted'"));
 assert.ok(sql.includes('revoke all on function public.get_party_ledger'));
 assert.ok(sql.includes('to authenticated'));
});
