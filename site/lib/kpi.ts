// SCO's KPI rules, used by the KPI cells and the supplier chart.
export const KPIS = ["ChristmasOrdersOnShelf", "OrdersLateForChristmas", "OrdersPastDue", "SupplierOnTimeDelivery",
  "ExpiringInventoryShare", "ZoneHumidityPeak", "ZoneHoursAtRisk"];

export interface KpiDef { label: string; description: string; watchingThreshold: number | string; warningThreshold: number | string; deepseeKpiSpec?: { valueType?: string } }
export interface KpiValue { label?: string; value: number; details?: { rawValue: number | string; baseValue: number | string } }

/**
 * SCO rounds a percentage KPI's value; the status is judged on the exact share when SCO gives the numerator
 * and denominator, so 89.5% is not called "On target" against a 90% threshold.
 */
export function kpiExact(v: KpiValue): number {
  const d = v.details;
  return d && Number(d.baseValue) > 0 ? (100 * Number(d.rawValue)) / Number(d.baseValue) : v.value;
}

export function kpiStatus(def: KpiDef, value: number | null | undefined) {
  const watch = Number(def.watchingThreshold), warn = Number(def.warningThreshold);
  if (value == null || watch === warn) return { cls: "none", text: "No threshold" };
  const higherIsBetter = watch > warn;
  const ok = higherIsBetter ? value >= watch : value < watch;
  const watching = higherIsBetter ? value >= warn : value < warn;
  return ok ? { cls: "ok", text: "On target" } : watching ? { cls: "watch", text: "Watch" } : { cls: "warn", text: "Act" };
}
