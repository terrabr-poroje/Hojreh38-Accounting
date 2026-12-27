import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227003000_allow_driver_party_type.sql',import.meta.url),'utf8');
test('party type constraint accepts driver records used by freight workflow',()=>{
 assert.match(sql,/party_type in \('supplier','buyer','both','other','driver'\)/i);
});
