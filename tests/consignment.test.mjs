import test from 'node:test'
import assert from 'node:assert/strict'
import { calculateNetWeight, calculateOwnerSettlement } from '../src/domain/consignment.ts'

test('net weight subtracts package tare', () => {
  assert.equal(calculateNetWeight(120, 10, 1.5), 105)
})
test('net weight rejects tare above gross weight', () => {
  assert.throws(() => calculateNetWeight(10, 10, 1.1), RangeError)
})
test('owner settlement deducts commission and expenses', () => {
  assert.deepEqual(calculateOwnerSettlement({grossSales:100000000,commissionPercent:10,expenses:5000000,previousSettlements:20000000}), {
    grossSales:100000000, commission:10000000, expenses:5000000, netProceeds:85000000, previousSettlements:20000000, remainingPayable:65000000
  })
})
test('commission must remain between zero and one hundred', () => {
  assert.throws(() => calculateOwnerSettlement({grossSales:100,commissionPercent:110,expenses:0}), RangeError)
})
