import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(
  new URL('../supabase/migrations/20261226150000_item_level_consignment_stock_integrity.sql', import.meta.url),
  'utf8',
);

test('item-level sales validate tenant, waybill and item ownership', () => {
  assert.match(sql, /where id = new\.consignment_item_id\s+and tenant_id = new\.tenant_id\s+and consignment_id = new\.consignment_id/i);
  assert.match(sql, /موجودی قلم بارنامه کافی نیست/);
});

test('posted consignment sales decrement item and waybill stock atomically', () => {
  assert.match(sql, /remaining_weight_kg = remaining_weight_kg - v_new_weight/);
  assert.match(sql, /remaining_units = remaining_units - v_new_units/);
  assert.match(sql, /remaining_weight_kg >= v_new_weight/);
  assert.match(sql, /remaining_units >= v_new_units/);
});

test('reversing a posted sale restores item and waybill stock', () => {
  assert.match(sql, /remaining_weight_kg = remaining_weight_kg \+ v_old_weight/);
  assert.match(sql, /remaining_units = remaining_units \+ v_old_units/);
  assert.match(sql, /tg_op in \('UPDATE','DELETE'\) and old\.status = 'posted'/i);
});

test('legacy sales without item id keep waybill-level compatibility', () => {
  assert.match(sql, /if new\.consignment_item_id is null then\s+return new/i);
  assert.match(sql, /where id = new\.consignment_id\s+and tenant_id = new\.tenant_id/i);
});
