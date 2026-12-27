import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227004600_restrict_portal_link_creation.sql',import.meta.url),'utf8');
test('only authenticated users can create counterparty portal links',()=>{
 assert.match(sql,/revoke execute on function public\.create_counterparty_portal_link_v2[\s\S]*from anon,public/i);
 assert.match(sql,/grant execute on function public\.create_counterparty_portal_link_v2[\s\S]*to authenticated/i);
});
