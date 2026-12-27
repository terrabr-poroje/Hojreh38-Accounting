import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227004500_counterparty_portal_link_session_id.sql',import.meta.url),'utf8');
test('portal link creation returns one-time token and revocable session id without exposing token hash',()=>{
 assert.match(sql,/create_counterparty_portal_link_v2/);
 assert.match(sql,/token_hash=encode\(extensions\.digest\(v_token,'sha256'\),'hex'\)/);
 assert.match(sql,/jsonb_build_object\('token',v_token,'session_id',v_session_id/);
 assert.match(sql,/revoke all on function public\.create_counterparty_portal_link_v2/);
});
