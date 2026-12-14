"use client";
import Link from "next/link";
import { AnimatePresence, LayoutGroup, motion } from "motion/react";
import { useEffect, useMemo, useRef, useState } from "react";
import { SCO_BI, TD, useDesk, useLoad } from "@/lib/desk";
import { dayName, num, parseDay, pctText, shortId, usd } from "@/lib/format";
import { KPIS, kpiExact, kpiStatus, type KpiDef, type KpiValue } from "@/lib/kpi";
import { arrive, settle, snappy } from "@/lib/motion";
import type { Plan, PlanDay } from "@/lib/types";
import { CountUp, Failed, Skeleton, Status, Table } from "../ui";
import { Fact, PageHead, Panel, Section } from "../desk/Page";
import { Icon } from "../icons";

const OUTCOMES: Record<string, string> = {
  OnShelf: "On the shelf in time", ShipEarly: "In time if packed early", Misses: "Misses Christmas", AfterChristmas: "Not wanted by Christmas",
};

export default function PlanView() {
  const { plan } = useDesk();
  const { data: p, error } = useLoad(plan);
  return (
    <section id="view-plan" className="view">
      <PageHead kicker="Desk / Plan" title="Christmas packing plan"
                lead="What the warehouse packs each day so the orders wanted by Christmas Eve reach the shelf, and what it takes to get the rest there."
                aside={p && <>
                  <Fact label="Data as of">{dayName(p.asOf)}</Fact>
                  <Fact label="Christmas Eve">{dayName(p.christmasEve)}</Fact>
                  <Fact label="Trip to the store">{p.summary.transitDays} <small>days</small></Fact>
                  <Fact label="Open orders">{num(p.orders.length)}</Fact>
                </>} />
      <Scoreboard p={p} />
      <Failed error={error} />
      <Section n="01" title="SCO KPIs" note={<>Live from SCO&apos;s KPI API (<code>/api/SC/scbi/v1/kpi/values</code>). Each status uses the KPI&apos;s own thresholds.</>}>
        <Kpis />
      </Section>
      <Section n="02" title="Baskets packed each day" note="The plan with today's decisions. Pick a day to see what to receive, pick and pack.">
        {p ? <DaysAndSheet p={p} /> : <Skeleton height={320} />}
      </Section>
      <Section n="03" title="Open orders" note="Every open order, when the plan packs it and when it reaches the shelf.">
        {p ? <Orders p={p} /> : <Skeleton height={240} />}
      </Section>
    </section>
  );
}

// ------------------------------------------------------------------ the black band
function Scoreboard({ p }: { p?: Plan }) {
  if (!p) return <div className="hero band"><div className="hero-main"><span className="hero-number skeleton-dark" /></div></div>;
  const s = p.summary, all = s.christmasOrders || 1;
  const segs: [number, string][] = [[s.asPromised, "s1"], [s.plan - s.asPromised, "s2"], [s.withDecisions - s.plan, "s3"]];
  const steps = [
    { n: s.asPromised, from: 0, text: "promised in time today" },
    { n: s.plan, from: s.asPromised, text: "in time as the orders stand: the plan packs them when they are due" },
    { n: s.withDecisions, from: s.plan, text: `in time after ${num(s.shipEarly)} orders are packed early, and ${num(s.repromise)} orders promised after Christmas can be re-promised for Christmas Eve` },
  ];
  return (
    <div className="hero band">
      <div className="hero-main">
        <span className="hero-number" id="hero-number">
          <CountUp to={s.withDecisions} duration={1.4} /><span className="of"> of {num(s.christmasOrders)}</span>
        </span>
        <span className="hero-text">orders wanted by Christmas Eve are on the shelf in time with today&apos;s decisions.</span>
        {/* One bar, three tones: promised in time, then in time as the orders stand, then with today's decisions. */}
        <div className="hero-bar" aria-hidden="true">
          {segs.map(([n, cls], k) => (
            <motion.i key={cls} className={cls} style={{ width: (100 * Math.max(0, n) / all).toFixed(2) + "%", originX: 0 }}
                      initial={{ scaleX: 0 }} animate={{ scaleX: 1 }} transition={{ ...arrive, duration: 0.8, delay: 0.2 + k * 0.35 }} />
          ))}
        </div>
      </div>
      {/* 134, then on to 204, then on to 216: each step counts on from the last as the bar fills. */}
      <ol className="steps" id="steps">
        {steps.map((st, k) => (
          <motion.li key={k} className={k === 2 ? "final" : undefined} initial={{ opacity: 0, x: 12 }} animate={{ opacity: 1, x: 0 }} transition={{ ...arrive, delay: 0.15 + k * 0.35 }}>
            <b><CountUp to={st.n} from={st.from} duration={0.7} delay={0.2 + k * 0.35} /></b>
            <span>{st.text}</span>
          </motion.li>
        ))}
      </ol>
    </div>
  );
}

// ------------------------------------------------------------------ KPIs
function Kpis() {
  const { api } = useDesk();
  const { data } = useLoad(() => Promise.all(KPIS.map((name) =>
    Promise.all([api<KpiDef>(SCO_BI + "/kpi/definitions/" + name), api<{ values: KpiValue[] }>(SCO_BI + "/kpi/values/" + name)])
      .then(([def, v]) => ({ name, def, v: v.values?.[0] }), (e) => ({ name, error: e.message as string })))));
  if (!data) return <div className="kpis" />;
  return (
    <div className="kpis" id="kpis">
      {data.map((k: any, i) => {
        if (k.error) return <div className="kpi" key={k.name}><div className="label">{k.name}</div><p className="error small">{k.error}</p></div>;
        const pct = k.def.deepseeKpiSpec?.valueType === "percentage";
        const exact = k.v ? (pct ? kpiExact(k.v) : k.v.value) : null;
        const st = kpiStatus(k.def, exact);
        const watch = Number(k.def.watchingThreshold), warn = Number(k.def.warningThreshold), unit = pct ? "%" : "";
        const target = watch === warn ? "no threshold" : watch > warn ? `target \u2265 ${num(watch)}${unit}` : `target < ${num(watch)}${unit}`;
        const fill = st.cls === "ok" ? "var(--brand)" : st.cls === "watch" ? "var(--warning)" : st.cls === "warn" ? "var(--critical)" : "var(--zone-2)";
        return (
          <motion.div className="kpi" key={k.name} title={k.def.description} initial={{ opacity: 0, y: 12 }} animate={{ opacity: 1, y: 0 }} transition={{ ...arrive, delay: i * 0.05 }}>
            <div className="label">{k.def.label}</div>
            <div className="value">{exact == null ? "\u2013" : <CountUp to={exact} decimals={pct ? 1 : 0} format={pct ? pctText : (v) => num(v)} />}</div>
            {pct && exact != null && (
              <div className="gauge" aria-hidden="true">
                <motion.i style={{ width: Math.min(100, exact) + "%", background: fill }} initial={{ scaleX: 0 }} animate={{ scaleX: 1 }} transition={{ ...arrive, duration: 0.9, delay: 0.2 + i * 0.05 }} />
                {watch !== warn && <><b style={{ left: watch + "%" }} /><b style={{ left: warn + "%" }} /></>}
              </div>
            )}
            <div className="foot"><Status {...st} /><span className="target">{target}</span></div>
            {pct && k.v.details && <span className="detail">{num(k.v.details.rawValue)} of {num(k.v.details.baseValue)}</span>}
          </motion.div>
        );
      })}
      <motion.a className="kpi kpi-link" href="/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Twelve%20Days/Holiday%20Rush.dashboard"
                initial={{ opacity: 0, y: 12 }} animate={{ opacity: 1, y: 0 }} transition={{ ...arrive, delay: data.length * 0.05 }}>
        <div className="label">The same KPIs in IRIS BI</div>
        <span className="muted small">With their history, on the Holiday Rush dashboard.</span>
        <span className="kpi-go">Open the dashboard <Icon name="arrow" /></span>
      </motion.a>
    </div>
  );
}

// ------------------------------------------------------------------ baskets per day + the day sheet
function DaysAndSheet({ p }: { p: Plan }) {
  const days = useMemo(() => p.days.filter((d) => d.baskets > 0 || d.day <= p.christmasEve), [p]);
  const [day, setDay] = useState<string>(() => days.find((d) => d.baskets > 0)?.day || days[0]?.day);
  const sheetRef = useRef<HTMLDivElement>(null);
  const [scroll, setScroll] = useState(false);
  return (
    <>
      <Panel className="chart-card" title={`Baskets per day, ${dayName(days[0].day, false)} to ${dayName(days[days.length - 1].day, false)}`} meta="Pick a bar to open its day sheet">
        <div className="legend" id="days-legend">
          <span><i style={{ background: "var(--series-1)" }} />Wanted by Christmas</span>
          <span><i style={{ background: "var(--series-2)" }} />Other orders</span>
          <span><i className="dash" />Typical day shipped (median)</span>
          <span><i className="cum-key" />Christmas baskets packed so far (right scale)</span>
        </div>
        <DaysChart p={p} days={days} selected={day} onPick={(d) => { setDay(d); setScroll(true); }} />
        <details className="table-view"><summary>Table view</summary>
          <Table head={["Day", { label: "Baskets", num: true }, { label: "Wanted by Christmas", num: true }]}
                 rows={days.map((d) => [dayName(d.day), num(d.baskets), num(d.christmasBaskets)])} />
        </details>
      </Panel>
      <div id="day-sheet" ref={sheetRef} style={{ scrollMarginTop: 72 }}>
        <DaySheet day={day} onShown={() => { if (scroll) { sheetRef.current?.scrollIntoView({ behavior: "smooth", block: "start" }); setScroll(false); } }} />
      </div>
    </>
  );
}

function DaysChart({ p, days, selected, onPick }: { p: Plan; days: PlanDay[]; selected: string; onPick: (d: string) => void }) {
  const box = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  const [tip, setTip] = useState<{ x: number; y: number; i: number } | null>(null);
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const ro = new ResizeObserver(() => setWidth(el.clientWidth));
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  const W = Math.max(640, days.length * 14 + 100, width), H = 280, left = 44, right = 52, bottom = 34, top = 30;
  const max = Math.max(10, ...days.map((d) => Math.max(d.baskets, d.capacity || 0)));
  const y = (v: number) => top + (H - top - bottom) * (1 - v / max);
  const bw = (W - left - right) / days.length;
  const ticks: number[] = [];
  for (let t = 0; t <= max; t += max > 400 ? 100 : 50) ticks.push(t);
  const cap = p.summary.capacity;
  const si = Math.max(0, days.findIndex((d) => d.day === selected));
  // Running total of Christmas baskets packed, on its own scale at the right: it climbs to the whole Christmas
  // load and goes flat once the last one is packed, which should be before the trip cut-off.
  const cum: number[] = [];
  days.forEach((d, i) => cum.push((i ? cum[i - 1] : 0) + (d.christmasBaskets || 0)));
  const total = cum[cum.length - 1] || 1;
  // The right scale tops out a little above the total, so the flat line sits under the typical-day line.
  const yc = (v: number) => top + (H - top - bottom) * (1 - v / (total * 1.18));
  const cx = (i: number) => left + i * bw + bw / 2;
  const lastI = cum.findIndex((v) => v === total);
  const line = cum.map((v, i) => (i ? "L" : "M") + cx(i).toFixed(1) + "," + yc(v).toFixed(1)).join(" ");
  const hi = tip?.i ?? null;
  const sel = days[si];

  return (
    <div className="chart" id="days-chart" ref={box}>
      {width > 0 && (
        <svg width={W} height={H} role="img" aria-label="Baskets packed each day" onMouseLeave={() => setTip(null)}>
          {ticks.map((t) => (
            <g key={t}><line className="gridline" x1={left} x2={W - right} y1={y(t)} y2={y(t)} /><text x={left - 6} y={y(t) + 4} textAnchor="end">{t}</text></g>
          ))}
          <text x={W - right + 6} y={yc(total) + 4}>{num(total)}</text>
          <line className="cum-tick" x1={W - right} x2={W - right + 4} y1={yc(total)} y2={yc(total)} />
          <text x={W - right + 6} y={yc(0) + 4}>0</text>
          {/* The picked day: a pine wash that glides to the day clicked. */}
          <motion.rect className="day-sel" y={top} height={H - top - bottom} width={bw}
                       initial={false} animate={{ x: left + si * bw }} transition={snappy} />
          <g className="bars">
            {days.map((d, i) => {
              const x = left + i * bw + 2, w = Math.max(3, bw - 4), xmas = d.christmasBaskets || 0, other = d.baskets - xmas;
              const dt = parseDay(d.day);
              return (
                <g key={d.day}>
                  <rect className="bar-hit" x={x - 2} y={top} width={w + 4} height={H - top - bottom}
                        onMouseMove={(ev) => setTip({ x: ev.clientX, y: ev.clientY, i })} onClick={() => onPick(d.day)} />
                  <motion.g className={d.day === selected ? "sel" : undefined} pointerEvents="none" initial={{ scaleY: 0, opacity: 1 }}
                            animate={{ scaleY: 1, opacity: hi == null || hi === i || d.day === selected ? 1 : 0.4 }}
                            transition={{ scaleY: { ...arrive, delay: 0.1 + i * 0.018 }, opacity: { duration: 0.15 } }} style={{ transformBox: "fill-box", originY: 1 }}>
                    <rect x={x} y={y(xmas)} width={w} height={y(0) - y(xmas)} fill="var(--series-1)" rx={1} />
                    <rect x={x} y={y(xmas + other)} width={w} height={y(xmas) - y(xmas + other)} fill="var(--series-2)" rx={1} />
                  </motion.g>
                  {(dt.getDay() === 1 || i === 0) && <text x={x + w / 2} y={H - bottom + 14} textAnchor="middle">{dayName(d.day, false)}</text>}
                  {d.day === p.christmasEve && (
                    <g>
                      <motion.line className="ref" x1={x + w + 2} x2={x + w + 2} y1={top} y2={y(0)} initial={{ pathLength: 0 }} animate={{ pathLength: 1 }} transition={{ duration: 0.8, delay: 0.9 }} />
                      <motion.g initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ delay: 1.4 }}><text className="ref-label" x={x + w + 5} y={top + 10}>Christmas Eve</text></motion.g>
                    </g>
                  )}
                </g>
              );
            })}
          </g>
          <motion.line className="ref" x1={left} x2={W - right} y1={y(cap)} y2={y(cap)} initial={{ pathLength: 0 }} animate={{ pathLength: 1 }} transition={{ duration: 1, delay: 0.6, ease: "easeOut" }} />
          <text className="ref-label" x={W - right - 4} y={y(cap) - 4} textAnchor="end">Typical day: {cap} baskets</text>
          {/* The running total draws itself across after the bars have grown. */}
          <motion.path className="cum" d={line} fill="none" initial={{ pathLength: 0 }} animate={{ pathLength: 1 }} transition={{ duration: 1.6, delay: 0.7, ease: [0.22, 1, 0.36, 1] }} />
          {lastI >= 0 && (
            <motion.g initial={{ opacity: 0, scale: 0 }} animate={{ opacity: 1, scale: 1 }} transition={{ type: "spring", bounce: 0.5, duration: 0.6, delay: 1.9 }}
                      style={{ transformBox: "fill-box", originX: 0.5, originY: 0.5 }}>
              <circle cx={cx(lastI)} cy={yc(total)} r={4} className="cum-dot" />
            </motion.g>
          )}
          {lastI >= 0 && (
            <g transform={`translate(${cx(lastI) + 10} ${yc(total) - 8})`}>
              <motion.text className="cum-label" initial={{ opacity: 0, x: -8 }} animate={{ opacity: 1, x: 0 }} transition={{ ...arrive, delay: 2 }}>
                All {num(total)} Christmas baskets packed by {dayName(days[lastI].day)}
              </motion.text>
            </g>
          )}
          {/* A callout over the picked day that glides with it. */}
          <motion.g initial={false} animate={{ x: cx(si), y: Math.min(y(sel.baskets), y(0) - 4) - 10 }} transition={snappy} pointerEvents="none">
            <rect x={-22} y={-18} width={44} height={18} rx={3} className="callout" />
            <text x={0} y={-5} textAnchor="middle" className="callout-t">{num(sel.baskets)}</text>
          </motion.g>
          <line className="axis-line" x1={left} x2={W - right} y1={y(0)} y2={y(0)} />
        </svg>
      )}
      <AnimatePresence>
        {tip && (
          <motion.div className="tooltip" style={{ left: tip.x + 12, top: tip.y + 12 }} initial={{ opacity: 0, scale: 0.96 }} animate={{ opacity: 1, scale: 1 }} exit={{ opacity: 0 }} transition={{ duration: 0.12 }}>
            <b>{dayName(days[tip.i].day)}</b><br />{num(days[tip.i].baskets)} baskets, {num(days[tip.i].christmasBaskets)} wanted by Christmas
            <br /><span style={{ opacity: 0.7 }}>Christmas baskets packed so far: {num(cum[tip.i])} of {num(total)}</span>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}

interface DaySheetData {
  day: string; baskets: number; christmasBaskets: number;
  receive: { receiptId: string; supplier: string; part: string; quantity: number; due: string }[];
  pick: { zone: string; part: string; lotNumber: string; expires: string; quantity: number }[];
  pack: { salesOrderId: string; customer: string; product: string; baskets: number; onShelf: string; shipEarly: boolean; wantedByChristmas: boolean }[];
}

type Step = "receive" | "pick" | "pack";

function DaySheet({ day, onShown }: { day: string; onShown: () => void }) {
  const { api, setPrintFrom } = useDesk();
  const { data: d, error, loading } = useLoad(() => api<DaySheetData>(TD + "/plan/day/" + day), [day]);
  const [step, setStep] = useState<Step | null>(null);
  useEffect(() => { if (d && d.day === day) onShown(); }, [d, day]); // eslint-disable-line react-hooks/exhaustive-deps
  if (error) return <Failed error={error} />;
  if (!d) return <Skeleton height={280} />;
  const zones = Array.from(new Set(d.pick.map((x) => x.zone))).sort();
  const pick = d.pick.slice().sort((a, b) => (a.zone < b.zone ? -1 : a.zone > b.zone ? 1 : a.part < b.part ? -1 : 1));
  const steps: { key: Step; label: string; n: number; note: string }[] = [
    { key: "receive", label: "Receive", n: d.receive.length, note: d.receive.length ? `${d.receive.length === 1 ? "delivery" : "deliveries"} the baskets need` : "nothing to receive" },
    { key: "pick", label: "Pick", n: d.pick.length, note: `lots across ${zones.length} ${zones.length === 1 ? "zone" : "zones"}` },
    { key: "pack", label: "Pack", n: d.pack.length, note: `orders, ${num(d.baskets)} baskets` },
  ];
  const current: Step = step || steps.find((x) => x.n > 0)?.key || "pack";
  const busy = loading && d.day !== day;
  return (
    <motion.div className="pnl day-sheet" aria-busy={busy || undefined} animate={{ opacity: busy ? 0.5 : 1 }}>
      <div className="pnl-head">
        <AnimatePresence mode="wait" initial={false}>
          <motion.span key={d.day} className="ds-title" initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: -6 }} transition={snappy}>
            <b>{dayName(d.day)}</b>
            <span className="pnl-meta">{num(d.baskets)} baskets, {num(d.christmasBaskets)} wanted by Christmas</span>
          </motion.span>
        </AnimatePresence>
        <Link className="button" href="/print" onClick={() => setPrintFrom(d.day)}><Icon name="print" />Print this day</Link>
      </div>
      <div className="ds-steps" role="tablist" aria-label="Day sheet">
        {steps.map((x, i) => (
          <button key={x.key} type="button" role="tab" aria-selected={current === x.key} className="ds-step" onClick={() => setStep(x.key)}>
            {current === x.key && <motion.span layoutId="ds-step-mark" className="ds-mark" transition={snappy} />}
            <span className="ds-n">{String(i + 1).padStart(2, "0")}</span>
            <span className="ds-label">{x.label}</span>
            <span className="ds-count"><CountUp key={d.day + x.key} to={x.n} duration={0.5} /></span>
            <span className="ds-note">{x.note}</span>
          </button>
        ))}
      </div>
      <AnimatePresence mode="wait" initial={false}>
        <motion.div key={d.day + current} className="ds-body" initial={{ opacity: 0, y: 8, filter: "blur(4px)" }} animate={{ opacity: 1, y: 0, filter: "blur(0px)" }}
                    exit={{ opacity: 0, y: -4, filter: "blur(4px)" }} transition={{ ...arrive, duration: 0.35 }}>
          {current === "receive" && (
            <Table head={["Delivery", "Supplier", "Part", { label: "Units used today", num: true }, "Due"]}
                   rows={d.receive.map((r) => [<span key="i" className="mono">{shortId(r.receiptId)}</span>, r.supplier, r.part, num(r.quantity), dayName(r.due)])}
                   empty="Nothing to receive for today's baskets: every part is already on the shelves." />
          )}
          {current === "pick" && (
            <Table head={["Zone", "Part", "Lot", "Expires", { label: "Units", num: true }]}
                   rows={pick.map((x) => [<span key="z" className={"zone-chip z-" + x.zone.toLowerCase()}>{x.zone.toLowerCase()}</span>, x.part,
                     <span key="l" className="mono">{x.lotNumber}</span>, dayName(x.expires), num(x.quantity)])}
                   empty="Nothing to pick." />
          )}
          {current === "pack" && (
            <Table head={["Order", "Customer", "Basket", { label: "Baskets", num: true }, "On the shelf", ""]}
                   rows={d.pack.map((x) => [<span key="o" className="mono">{shortId(x.salesOrderId)}</span>, x.customer, x.product, num(x.baskets), dayName(x.onShelf),
                     x.shipEarly ? <span className="badge open">packed early</span> : x.wantedByChristmas ? <span className="badge">Christmas</span> : ""])}
                   empty="Nothing to pack." />
          )}
        </motion.div>
      </AnimatePresence>
    </motion.div>
  );
}

// ------------------------------------------------------------------ open orders
const CHIPS: [string, string][] = [["Christmas", "Wanted by Christmas"], ["ShipEarly", OUTCOMES.ShipEarly], ["Repromise", "To re-promise"], ["Misses", OUTCOMES.Misses], ["All", "All open orders"]];

function Orders({ p }: { p: Plan }) {
  const [filter, setFilter] = useState("Christmas");
  const [q, setQ] = useState("");
  const [limit, setLimit] = useState(25);
  const counts = useMemo(() => {
    const c: Record<string, number> = { All: p.orders.length, Christmas: 0, Repromise: 0 };
    p.orders.forEach((o) => { c[o.outcome] = (c[o.outcome] || 0) + 1; if (o.wantedByChristmas) c.Christmas++; if (o.repromise) c.Repromise++; });
    return c;
  }, [p]);
  const list = useMemo(() => {
    const s = q.trim().toLowerCase();
    return p.orders.filter((o) => {
      if (filter === "Christmas" && !o.wantedByChristmas) return false;
      if (filter === "Repromise" && !o.repromise) return false;
      if ((filter === "ShipEarly" || filter === "Misses") && o.outcome !== filter) return false;
      return !s || (o.customer + " " + o.salesOrderId + " " + o.customerId).toLowerCase().includes(s);
    });
  }, [p, filter, q]);
  const shown = list.slice(0, limit);
  return (
    <>
      <div className="filters">
        <LayoutGroup id="order-chips">
          <div className="chips" id="order-chips" role="group" aria-label="Outcome">
            {CHIPS.map(([key, label]) => (
              <button key={key} type="button" data-f={key} aria-pressed={filter === key} onClick={() => { setFilter(key); setLimit(25); }}>
                {filter === key && <motion.span layoutId="chip-pill" className="pill" transition={snappy} />}
                <span className="lbl">{label} ({num(counts[key] || 0)})</span>
              </button>
            ))}
          </div>
        </LayoutGroup>
        <input id="order-search" type="search" placeholder="Customer or order" aria-label="Filter by customer or order" value={q}
               onChange={(e) => { setQ(e.target.value); setLimit(25); }} />
      </div>
      <Panel className="flush" id="orders" title={CHIPS.find((c) => c[0] === filter)?.[1]} meta={`${num(shown.length)} of ${num(list.length)} shown`}>
        <Table key={filter + "|" + q}
               head={["Order", "Customer", { label: "Baskets", num: true }, { label: "Value", num: true }, "Promised", "Pack", "On the shelf", "Outcome"]}
               rowKey={(i) => shown[i].salesOrderId}
               rows={shown.map((o) => {
                 const moved = o.decidedPackDay && o.decidedPackDay !== o.packDay;
                 return [shortId(o.salesOrderId), o.customer, num(o.baskets), usd(o.orderValue), dayName(o.committedDelivery),
                   <>{moved && <><s>{dayName(o.packDay)}</s> </>}{dayName(o.decidedPackDay || o.packDay)}</>,
                   dayName(o.decidedOnShelf || o.onShelf),
                   <>{OUTCOMES[o.outcome] || o.outcome}{o.repromise && <> <span className="badge open">re-promise</span></>}</>];
               })}
               empty="No orders match." />
        {list.length > limit && (
          <p className="more"><button type="button" id="more-orders" onClick={() => setLimit((l) => l + 50)}>
            Show {num(Math.min(50, list.length - limit))} more of {num(list.length - limit)}
          </button></p>
        )}
      </Panel>
    </>
  );
}
