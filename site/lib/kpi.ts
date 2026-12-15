// SCO's KPI rules, used by the KPI cells and the supplier chart.
import { num, usd } from "./format";

export const KPIS = ["ChristmasOrdersOnShelf", "OrdersLateForChristmas", "OrdersPastDue", "SupplierOnTimeDelivery",
  "ExpiringInventoryShare", "ZoneHumidityPeak", "ZoneHoursAtRisk"];

export interface KpiDef { label: string; description: string; watchingThreshold: number | string; warningThreshold: number | string; deepseeKpiSpec?: { valueType?: string } }
export interface KpiValue { label?: string; value: number; details?: { rawValue: number | string; baseValue: number | string } }

/**
 * What each KPI counts. SCO's definition says only "percentage" or "raw", so the unit is kept here:
 * `suffix` follows the figure and its target ("%", " h"), `unit` is the word under it, and `detail` reads a
 * percentage's numerator and denominator in their own unit.
 */
export const KPI_UNITS: Record<string, { suffix: string; unit: string; detail?: (raw: number, base: number) => string }> = {
  ChristmasOrdersOnShelf: { suffix: "%", unit: "of Christmas orders", detail: (r, b) => `${num(r)} of ${num(b)} orders` },
  OrdersLateForChristmas: { suffix: "", unit: "orders" },
  OrdersPastDue: { suffix: "", unit: "orders" },
  SupplierOnTimeDelivery: { suffix: "%", unit: "of shipments", detail: (r, b) => `${num(r)} of ${num(b)} shipments` },
  ExpiringInventoryShare: { suffix: "%", unit: "of stock value", detail: (r, b) => `${usd(r)} of ${usd(b)} stock value` },
  ZoneHumidityPeak: { suffix: "%", unit: "relative humidity, wettest zone" },
  ZoneHoursAtRisk: { suffix: " h", unit: "forecast hours, all zones" },
};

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
