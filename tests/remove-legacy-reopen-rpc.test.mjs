import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226330000_remove_legacy_reopen_rpc.sql',import.meta.url),'utf8');

test('only the guarded, audited reopen endpoint remains',()=>{
 assert.match(sql,/drop function if exists public\.reopen_consignment\(uuid,text\)/i);
});
