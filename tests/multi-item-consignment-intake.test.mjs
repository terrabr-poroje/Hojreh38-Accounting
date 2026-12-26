import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(
  new URL('../supabase/migrations/20261226170000_atomic_multi_item_consignment_intake.sql', import.meta.url),
  'utf8',
);

test('multi-item waybill intake is one transaction and creates item rows', () => {
  assert.match(sql, /create or replace function public\.create_consignment_with_items/i);
  assert.match(sql, /insert into public\.consignments/i);
  assert.match(sql, /insert into public\.consignment_items/i);
  assert.match(sql, /return v_id/i);
});

test('multi-item intake verifies active staff and tenant membership', () => {
  assert.match(sql, /private\.is_tenant_member\(p_tenant_id\)/i);
  assert.match(sql, /staff_profiles sp[\s\S]*?sp\.is_active=true/i);
});

test('multi-item intake validates item products, tare and net weights', () => {
  assert.match(sql, /p\.tenant_id=p_tenant_id and p\.is_active/i);
  assert.match(sql, /v_gross-\(v_packages\*v_tare\)/i);
  assert.match(sql, /v_net>v_gross/i);
  assert.match(sql, /حداقل یک قلم کالا الزامی است/);
});

test('multi-item intake does not expose a public execute grant', () => {
  assert.match(sql, /revoke all on function public\.create_consignment_with_items[\s\S]*?from public/i);
  assert.match(sql, /grant execute on function public\.create_consignment_with_items[\s\S]*?to authenticated/i);
});
