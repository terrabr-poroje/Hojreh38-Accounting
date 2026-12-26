import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226292000_trial_balance_report_rpc.sql',import.meta.url),'utf8');
test('trial balance requires tenant membership and report read permissions',()=>{
 assert.ok(sql.includes('private.is_tenant_member(p_tenant_id)'));
 assert.ok(sql.includes("chart_of_accounts','read'"));
 assert.ok(sql.includes("journal_entries','read'"));
 assert.ok(sql.includes("journal_lines','read'"));
});
test('trial balance calculates opening, period debits credits and closing balance',()=>{
 assert.ok(sql.includes('je.entry_date<p_from'));
 assert.ok(sql.includes('je.entry_date>=p_from'));
 assert.ok(sql.includes('period_debit'));
 assert.ok(sql.includes('period_credit'));
 assert.ok(sql.includes('b.opening_balance+b.period_debit-b.period_credit'));
});
test('trial balance counts posted entries only and is authenticated',()=>{
 assert.ok(sql.includes("je.status='posted'"));
 assert.ok(sql.includes('revoke all on function public.get_trial_balance'));
 assert.ok(sql.includes('to authenticated'));
});
