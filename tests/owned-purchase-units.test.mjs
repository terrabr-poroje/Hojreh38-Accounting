import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const migration=readFileSync(new URL('../supabase/migrations/20261227002300_track_owned_purchase_units.sql',import.meta.url),'utf8');
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('owned purchases initialize remaining units and invoice allocation validates and decrements them',()=>{
  assert.match(migration,/add column if not exists remaining_units numeric\(14,3\) not null default 0/i);
  assert.match(migration,/remaining_weight_kg,remaining_units,status/i);
  assert.match(migration,/v_units>v_purchase\.remaining_units/i);
  assert.match(migration,/remaining_units=v_remaining_units/i);
  assert.match(migration,/v_remaining<=0 and v_remaining_units<=0/i);
});

test('UI supports owned purchase intake and mixed inventory invoice lines',()=>{
  assert.match(app,/record_own_purchase/);
  assert.match(app,/source_type:'own_purchase'/);
  assert.match(app,/own_purchase_id/);
  assert.match(app,/remaining_units/);
});
