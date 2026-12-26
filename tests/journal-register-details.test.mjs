import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226328000_journal_register_and_details.sql',import.meta.url),'utf8');

test('journal register is tenant scoped, posted-only and date-filtered',()=>{
 assert.match(sql,/je\.tenant_id=p_tenant_id and je\.status='posted'/i);
 assert.match(sql,/p_from is null or je\.entry_date>=p_from/i);
 assert.match(sql,/p_to is null or je\.entry_date<=p_to/i);
 assert.match(sql,/sum\(jl\.debit\)/i);
 assert.match(sql,/sum\(jl\.credit\)/i);
});

test('journal detail endpoint validates entry tenant and exposes account and party names',()=>{
 assert.match(sql,/je\.id=p_journal_entry_id and je\.tenant_id=p_tenant_id and je\.status='posted'/i);
 assert.match(sql,/join public\.chart_of_accounts/i);
 assert.match(sql,/left join public\.parties/i);
});
