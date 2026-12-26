import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226321000_fix_general_ledger_ambiguous_columns.sql',import.meta.url),'utf8');

test('general ledger qualifies result columns to avoid PL/pgSQL output-variable ambiguity',()=>{
 assert.match(sql,/sum\(a\.debit-a\.credit\)/i);
 assert.match(sql,/o\.debit,o\.credit,o\.opening_balance/i);
 assert.match(sql,/order by o\.entry_date,o\.synthetic/i);
});
