"use client";
import { motion } from "motion/react";
import { useEffect, useRef, useState } from "react";
import { TD, useDesk, useLoad } from "@/lib/desk";
import { dayName, num, pctText, shortId } from "@/lib/format";
import { kpiExact, kpiStatus, type KpiDef, type KpiValue } from "@/lib/kpi";
import { arrive } from "@/lib/motion";
import type { Plan } from "@/lib/types";
import { Failed, Skeleton, Status, Table } from "../ui";
import { Fact, PageHead, Panel, Section } from "../desk/Page";

/**
 * The plan dates an overdue delivery today (it cannot arrive in the past), so its own due date is read from the
 * day sheet of the day that needs it. The day sheet's Receive tab shows the same date and the same "overdue".
 */
async function withDue(api: <T>(path: string) => Promise<T>, p: Plan) {
  const days = Array.from(new Set(p.receipts.filter((r) => r.overdue).map((r) => r.neededBy)));
  const due: Record<string, string> = {};
  await Promise.all(days.map((day) => api<{ receive: { receiptId: string; due: string }[] }>(TD + "/plan/day/" + day)
    .then((s) => s.receive.forEach((r) => { due[r.receiptId] = r.due; }), () => {})));
  return { p, due };
}

export default function SuppliersView() {
  const { api, plan } = useDesk();
  const kpi = useLoad(() => api<{ definition: KpiDef; values: KpiValue[] }>(TD + "/kpi/SupplierOnTimeDelivery?expandDimension=supplier")
    .then((k) => [k.definition, k] as const));
  const rp = useLoad(() => plan().then((p) => withDue(api, p)));
  const def = kpi.data?.[0];
  const vals = kpi.data ? kpi.data[1].values.slice().sort((a, b) => b.value - a.value) : [];
  const total = vals.reduce((t, v) => [t[0] + Number(v.details?.rawValue || 0), t[1] + Number(v.details?.baseValue || 0)], [0, 0]);
  const below = def ? vals.filter((v) => kpiStatus(def, kpiExact(v)).cls !== "ok").length : 0;
  const both = kpi.error && rp.error;
  const p = rp.data?.p, due = rp.data?.due || {};
  return (
    <section id="view-suppliers" className="view">
      <PageHead kicker="Desk / Suppliers" title="Supplier on-time delivery"
                lead="How often each supplier delivers on the day asked for, from SCO's own KPI, and every delivery a Christmas basket waits for, tested at the supplier's worst."
                aside={def && <>
                  <Fact label="On time, all suppliers">{total[1] ? pctText((100 * total[0]) / total[1]) : "–"}</Fact>
                  <Fact label="Shipments">{num(total[1])}</Fact>
                  <Fact label="Below target">{below} <small>of {vals.length}</small></Fact>
                </>} />
      {both ? (
        <div className="page-failed"><Failed what="the suppliers" error={kpi.error} onRetry={() => { kpi.retry(); rp.retry(); }} /></div>
      ) : (
        <>
          <Section n="01" title="On time by supplier" note={<>SCO KPI <code>SupplierOnTimeDelivery</code> by supplier: delivered shipments that arrived on or before the requested day.</>}>
            {kpi.error ? <Failed what="the on-time rates" error={kpi.error} onRetry={kpi.retry} /> : (
              <>
                <Panel className="chart-card" title="On-time rate" meta={def ? `target ≥ ${num(def.watchingThreshold)}%, act below ${num(def.warningThreshold)}%` : undefined}>
                  {def ? <SupplierChart def={def} vals={vals} /> : <Skeleton height={220} />}
                </Panel>
                {def && (
                  <Panel className="flush" id="supplier-table" title="Shipments" meta="from SCO's shipment history">
                    <Table stack head={["Supplier", { label: "On time", num: true }, { label: "Shipments", num: true }, { label: "On-time rate", num: true }, "Status"]}
                           rows={vals.map((v) => [v.label, num(v.details?.rawValue), num(v.details?.baseValue), pctText(kpiExact(v)), <Status key="s" {...kpiStatus(def, kpiExact(v))} />])} />
                  </Panel>
                )}
              </>
            )}
          </Section>
          <Section n="02" title="Inbound that Christmas baskets wait for"
                   note="Each delivery the plan packs a Christmas basket from, tested with its supplier as late as it has ever been (the worst slip: delivered minus expected, from the shipment history).">
            {rp.error ? <Failed what="the inbound deliveries" error={rp.error} onRetry={rp.retry} /> : !p ? <Skeleton height={160} /> : (
              <Panel className="flush" id="receipts" title={`${p.receipts.length} deliveries checked`} meta={`${p.receipts.filter((r) => r.ordersAtRisk > 0).length} would make an order late`}>
                <Table stack head={["Delivery", "Supplier", "Parts", "Due", "Needed by", { label: "Worst slip", num: true }, { label: "Orders at risk", num: true }]}
                       rows={p.receipts.map((r) => [<span key="i" className="mono">{shortId(r.receiptId)}</span>, r.supplier, r.parts,
                         <>{dayName(r.overdue && due[r.receiptId] ? due[r.receiptId] : r.expected)}{r.overdue && <> <span className="badge late">overdue</span></>}</>,
                         dayName(r.neededBy), num(r.worstSlipDays) + " d", num(r.ordersAtRisk)])}
                       empty="No Christmas basket waits for inbound." />
              </Panel>
            )}
          </Section>
        </>
      )}
    </section>
  );
}

function SupplierChart({ def, vals }: { def: KpiDef; vals: KpiValue[] }) {
  const box = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  const [hover, setHover] = useState<number | null>(null);
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const ro = new ResizeObserver(() => setWidth(el.clientWidth));
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  // Drawn at the width of its box. On a narrow screen each supplier's name sits above its bar, so the bars keep
  // the whole width and every percentage stays in view.
  const W = Math.max(260, width || 640), stacked = W < 560;
  const rowH = stacked ? 46 : 30, left = stacked ? 0 : 190, barY = stacked ? 20 : 0, H = vals.length * rowH + 30;
  const x = (v: number) => left + ((W - left - 48) * v) / 100;
  // Thresholds come from SCO's KPI definition; Number() keeps anything else out of the drawing.
  const watchAt = Number(def.watchingThreshold), warnAt = Number(def.warningThreshold);
  return (
    <div className="chart" id="supplier-chart" ref={box}>
      {width > 0 && (
        <svg width={W} height={H} role="img" aria-label={"On-time delivery by supplier: " + vals.map((v) => `${v.label} ${pctText(kpiExact(v))}`).join(", ")}>
          {/* Where the KPI calls a rate on target (pine) and where it says act (red), faded in behind the bars. */}
          <motion.rect x={x(watchAt)} y={0} width={x(100) - x(watchAt)} height={H - 20} className="zone-ok" initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.8, delay: 0.9 }} />
          <motion.rect x={x(0)} y={0} width={x(warnAt) - x(0)} height={H - 20} className="zone-act" initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.8, delay: 1 }} />
          <motion.g initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ delay: 1.2 }}><text className="zone-t" x={x(100) - 4} y={H - 26} textAnchor="end">on target</text></motion.g>
          <motion.g initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ delay: 1.3 }}><text className="zone-t act" x={x(warnAt) - 4} y={H - 26} textAnchor="end">act</text></motion.g>
          {[0, 25, 50, 75, 100].map((t) => (
            <g key={t}><line className="gridline" x1={x(t)} x2={x(t)} y1={0} y2={H - 20} /><text x={x(t)} y={H - 6} textAnchor={t === 0 && stacked ? "start" : "middle"}>{t}%</text></g>
          ))}
          {vals.map((v, i) => {
            const y = i * rowH + 6, exact = kpiExact(v), st = kpiStatus(def, exact);
            const fill = st.cls === "ok" ? "var(--series-1)" : st.cls === "watch" ? "var(--warning)" : "var(--critical)";
            return (
              <motion.g key={v.label} animate={{ opacity: hover == null || hover === i ? 1 : 0.35 }} transition={{ duration: 0.15 }}
                        onMouseEnter={() => setHover(i)} onMouseLeave={() => setHover(null)}>
                <rect x={0} y={y - 4} width={W} height={rowH} fill="transparent" />
                <text x={stacked ? 0 : left - 8} y={stacked ? y + 10 : y + 15} textAnchor={stacked ? "start" : "end"} className="sup-name">{v.label}</text>
                {/* The bar grows from the left edge (a transform, so the drawn width is always the real one). */}
                <motion.rect x={left} y={y + barY} width={Math.max(0, x(exact) - left)} height={20} rx={2} fill={fill}
                             style={{ transformBox: "fill-box", originX: 0 }} initial={{ scaleX: 0 }} animate={{ scaleX: 1 }}
                             transition={{ ...arrive, duration: 0.9, delay: 0.1 + i * 0.07 }} />
                <motion.text className="value-label" x={x(exact) + 4} y={y + barY + 15} initial={{ opacity: 0 }} animate={{ opacity: 1 }}
                             transition={{ duration: 0.4, delay: 0.6 + i * 0.07 }}>{pctText(exact)}</motion.text>
              </motion.g>
            );
          })}
          {[watchAt, warnAt].map((t, k) => (
            <motion.line key={k} className="ref" x1={x(t)} x2={x(t)} y1={0} y2={H - 20} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.6, delay: 0.7 + k * 0.15 }} />
          ))}
        </svg>
      )}
    </div>
  );
}
