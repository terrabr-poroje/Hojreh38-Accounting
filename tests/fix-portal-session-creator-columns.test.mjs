import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227001500_fix_portal_session_creator_columns.sql',import.meta.url),'utf8');

test('portal session creation writes only columns present in the session schema',()=>{
 assert.match(sql,/insert into public\.counterparty_portal_sessions\(tenant_id,party_id,token_hash,expires_at\)/i);
 assert.doesNotMatch(sql,/created_by/);
});
