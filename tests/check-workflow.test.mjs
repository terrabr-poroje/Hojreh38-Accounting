import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261226241500_secure_check_workflow.sql',import.meta.url),'utf8');

test('check creation validates tenant, staff, permission, party and positive amount',()=>{
 assert.match(sql,/private\.is_tenant_member\(p_tenant_id\)/i);
 assert.match(sql,/private\.has_tenant_permission\(p_tenant_id,'checks','create'\)/i);
 assert.match(sql,/p_amount<=0/i);
 assert.match(sql,/p\.tenant_id=p_tenant_id and p\.is_active/i);
 assert.match(sql,/insert into public\.check_events/i);
});

test('check status transitions enforce type-specific state machine and append history',()=>{
 assert.match(sql,/v_check\.check_type='received'/i);
 assert.match(sql,/v_check\.check_type='issued'/i);
 assert.match(sql,/v_check\.status='bounced'/i);
 assert.match(sql,/insert into public\.check_events/i);
 assert.match(sql,/old_status,new_status,event_at/i);
});

test('check event insert policy supports create and update permissions only',()=>{
 assert.match(sql,/drop policy if exists check_events_insert/i);
 assert.match(sql,/checks','create'\) or private\.has_tenant_permission\(tenant_id,'checks','update'/i);
 assert.match(sql,/revoke all on function public\.transition_check_status[\s\S]*?from public/i);
});
