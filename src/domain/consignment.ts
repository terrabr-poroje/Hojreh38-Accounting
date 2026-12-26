export type ConsignmentSettlementInput = {
  grossSales: number
  commissionPercent: number
  expenses: number
  previousSettlements?: number
}

export function calculateNetWeight(grossWeightKg: number, packageCount: number, tarePerPackageKg: number): number {
  for (const [name, value] of Object.entries({ grossWeightKg, packageCount, tarePerPackageKg })) {
    if (!Number.isFinite(value) || value < 0) throw new RangeError(name + ' must be a non-negative finite number')
  }
  if (tarePerPackageKg * packageCount > grossWeightKg) throw new RangeError('Total tare cannot exceed gross weight')
  return round3(grossWeightKg - packageCount * tarePerPackageKg)
}

export function calculateOwnerSettlement(input: ConsignmentSettlementInput) {
  const { grossSales, commissionPercent, expenses, previousSettlements = 0 } = input
  if (![grossSales, commissionPercent, expenses, previousSettlements].every(Number.isFinite)) {
    throw new RangeError('Settlement inputs must be finite numbers')
  }
  if (grossSales < 0 || expenses < 0 || previousSettlements < 0 || commissionPercent < 0 || commissionPercent > 100) {
    throw new RangeError('Settlement inputs are outside allowed bounds')
  }
  const commission = round2(grossSales * commissionPercent / 100)
  const netProceeds = round2(grossSales - commission - expenses)
  const remainingPayable = round2(netProceeds - previousSettlements)
  return { grossSales: round2(grossSales), commission, expenses: round2(expenses), netProceeds, previousSettlements: round2(previousSettlements), remainingPayable }
}

function round2(value: number) { return Math.round((value + Number.EPSILON) * 100) / 100 }
function round3(value: number) { return Math.round((value + Number.EPSILON) * 1000) / 1000 }
