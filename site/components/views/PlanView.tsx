"use client";
import Link from "next/link";
import { AnimatePresence, LayoutGroup, motion } from "motion/react";
import { useEffect, useMemo, useRef, useState, type KeyboardEvent } from "react";
import { TD, useDesk, useLoad } from "@/lib/desk";
import { dayName, num, parseDay, pctText, plural, shortId, usd } from "@/lib/format";
import { KPI_UNITS, KPIS, kpiExact, kpiStatus, type KpiDef, type KpiValue } from "@/lib/kpi";
import { arrive, settle, snappy } from "@/lib/motion";
import type { Plan, PlanDay } from "@/lib/types";
import { CountUp, Failed, Skeleton, Status, Table, tabKeys } from "../ui";
import { Fact, PageHead, Panel, Section } from "../desk/Page";
import { Icon } from "../icons";

const OUTCOMES: Record<string, string> = {
  OnShelf: "On the shelf in time", ShipEarly: "In time if packed early", Misses: "Misses Christmas", AfterChristmas: "Not wanted by Christmas",
};

export default function PlanView() {
  const { plan } = useDesk();
  const { data: p, error, retry } = useLoad(plan);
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
      {/* Without the plan nothing below can be drawn: one message and a way to try again, instead of empty slabs. */}
      {error && !p ? (
        <div className="page-failed"><Failed what="the plan" error={error} onRetry={retry} /></div>
      ) : (
        <>
          <Scoreboard p={p} />
          {error && <div className="page-failed"><Failed what="the latest plan" error={error} onRetry={retry} /></div>}
          <Section n="01" title="SCO KPIs" note={<>Computed by SCO&apos;s KPI API, read at <code>/api/twelvedays/v1/kpi</code>. Each status uses the KPI&apos;s own thresholds.</>}>
            <Kpis p={p} />
          </Section>
          <Section n="02" title="Baskets packed each day" note="The plan with today's decisions. Pick a day to see what to receive, pick and pack.">
            {p ? <DaysAndSheet p={p} /> : <Skeleton height={320} />}
          </Section>
          <Section n="03" title="Open orders" note="Every open order, when the plan packs it and when it reaches the shelf.">
            {p ? <Orders p={p} /> : <Skeleton height={240} />}
          </Section>
        </>
      )}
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
const BI_DASHBOARD = "/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Twelve%20Days/Holiday%20Rush.dashboard";

function Kpis({ p }: { p?: Plan }) {
  const { api } = useDesk();
  const { data, retry } = useLoad(() => Promise.all(KPIS.map((name) =>
    api<{ definition: KpiDef; values: KpiValue[] }>(TD + "/kpi/" + name)
      .then((k) => ({ name, def: k.definition, v: k.values?.[0] }), (e) => ({ name, error: e.message as string })))));
  // While SCO works the KPIs out, each cell's place is held by a grey outline of its label and figure.
  if (!data) return (
    <div className="kpis kpis-loading" aria-busy="true" aria-label="Loading the KPIs">
      {KPIS.map((k) => <div className="kpi" key={k}><i className="sk sk-label" /><i className="sk sk-value" /><i className="sk sk-foot" /></div>)}
    </div>
  );
  const all = data as any[];
  if (all.every((k) => k.error)) return <Failed what="the KPIs" error={all[0].error} onRetry={retry} />;
  return (
    <div className="kpis" id="kpis">
      {all.map((k, i) => {
        if (k.error) return <div className="kpi" key={k.name}><div className="label">{k.name}</div><p className="muted small">SCO did not answer for this KPI. {k.error}</p></div>;
        const pct = k.def.deepseeKpiSpec?.valueType === "percentage";
        const u = KPI_UNITS[k.name] || { suffix: pct ? "%" : "", unit: "" };
        const exact = k.v ? (pct ? kpiExact(k.v) : k.v.value) : null;
        const st = kpiStatus(k.def, exact);
        const watch = Number(k.def.watchingThreshold), warn = Number(k.def.warningThreshold);
        const fig = (v: number) => num(v) + u.suffix;
        const target = watch === warn ? "no threshold" : watch > warn ? `target ≥ ${fig(watch)}` : watch === 1 && !pct ? `target ${fig(0)}` : `target < ${fig(watch)}`;
        const fill = st.cls === "ok" ? "var(--brand)" : st.cls === "watch" ? "var(--warning)" : st.cls === "warn" ? "var(--critical)" : "var(--zone-2)";
        const raw = Number(k.v?.details?.rawValue), base = Number(k.v?.details?.baseValue);
        // SCO's KPI counts the plan before today's decisions; the headline above counts it with them.
        const detail = !pct || !k.v?.details ? null
          : k.name === "ChristmasOrdersOnShelf" && p ? `${num(raw)} of ${num(base)} before today's decisions; ${num(p.summary.withDecisions)} with them`
          : u.detail ? u.detail(raw, base) : `${num(raw)} of ${num(base)}`;
        return (
          <motion.div className="kpi" key={k.name} title={k.def.description} initial={{ opacity: 0, y: 12 }} animate={{ opacity: 1, y: 0 }} transition={{ ...arrive, delay: i * 0.05 }}>
            <div className="label">{k.def.label}</div>
            <div className="value">{exact == null ? "–" : <CountUp to={exact} decimals={pct ? 1 : 0} format={pct ? pctText : fig} />}</div>
            {u.unit && <span className="kpi-unit">{u.unit}</span>}
            {u.suffix === "%" && exact != null && (
              <div className="gauge" aria-hidden="true">
                <motion.i style={{ width: Math.min(100, exact) + "%", background: fill }} initial={{ scaleX: 0 }} animate={{ scaleX: 1 }} transition={{ ...arrive, duration: 0.9, delay: 0.2 + i * 0.05 }} />
                {watch !== warn && <><b style={{ left: watch + "%" }} /><b style={{ left: warn + "%" }} /></>}
              </div>
            )}
            <div className="foot"><Status {...st} /><span className="target">{target}</span></div>
            {detail && <span className="detail">{detail}</span>}
          </motion.div>
        );
      })}
      <motion.a className="kpi kpi-link" href={BI_DASHBOARD} target="_blank" rel="noopener"
                initial={{ opacity: 0, y: 12 }} animate={{ opacity: 1, y: 0 }} transition={{ ...arrive, delay: all.length * 0.05 }}>
        <div className="label">The same KPIs in IRIS BI</div>
        <span className="muted small">With their history, on the Holiday Rush dashboard. It opens in a new tab and asks for the same SCO login.</span>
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
          <span><i className="cum-key" />Christmas baskets packed so far (running total)</span>
        </div>
        <DaysChart p={p} days={days} selected={day} onPick={(d, open) => { setDay(d); if (open) setScroll(true); }} />
        <details className="table-view"><summary>Table view</summary>
          <Table head={["Day", { label: "Baskets", num: true }, { label: "Wanted by Christmas", num: true }, ""]}
                 rows={days.map((d) => [dayName(d.day), num(d.baskets), num(d.christmasBaskets),
                   <button key="o" type="button" className="link-btn" aria-pressed={d.day === day} onClick={() => { setDay(d.day); setScroll(true); }}>
                     {d.day === day ? "Open below" : "Open day sheet"}</button>])} />
        </details>
      </Panel>
      <div id="day-sheet" ref={sheetRef} style={{ scrollMarginTop: 72 }}>
        <DaySheet day={day} asOf={p.asOf} onShown={() => { if (scroll) { sheetRef.current?.scrollIntoView({ behavior: "smooth", block: "start" }); setScroll(false); } }} />
      </div>
    </>
  );
}

function DaysChart({ p, days, selected, onPick }: { p: Plan; days: PlanDay[]; selected: string; onPick: (d: string, open: boolean) => void }) {
  const box = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  const [scrolls, setScrolls] = useState(false);
  const [tip, setTip] = useState<{ x: number; y: number; i: number } | null>(null);
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const ro = new ResizeObserver(() => { setWidth(el.clientWidth); });
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  // Drawn at the width of its box; only a long run of days (more than about 16 px a bar) makes it scroll.
  const W = Math.max(days.length * 16 + 52, width), H = 280, left = 40, right = 12, bottom = 34, top = 30;
  useEffect(() => { if (box.current) setScrolls(box.current.scrollWidth > box.current.clientWidth + 1); }, [W, width]);
  const narrow = width > 0 && width < 560;
  const cap = p.summary.capacity;
  // Headroom over the typical day, so its line and label sit clear of the top edge and of the Christmas Eve label.
  const max = Math.max(10, ...days.map((d) => d.baskets), cap * 1.12);
  const y = (v: number) => top + (H - top - bottom) * (1 - v / max);
  const bw = (W - left - right) / days.length;
  const ticks: number[] = [];
  for (let t = 0; t <= max; t += max > 400 ? 100 : 50) ticks.push(t);
  const si = Math.max(0, days.findIndex((d) => d.day === selected));
  // Running total of Christmas baskets packed: it climbs to the whole Christmas load and goes flat once the last
  // one is packed, which should be before the trip cut-off. It is read from its label, so it needs no axis.
  const cum: number[] = [];
  days.forEach((d, i) => cum.push((i ? cum[i - 1] : 0) + (d.christmasBaskets || 0)));
  const total = cum[cum.length - 1] || 1;
  // Its flat end sits well under the typical-day line, leaving room for its label between the two.
  const yc = (v: number) => top + (H - top - bottom) * (1 - v / (total * 1.4));
  const cx = (i: number) => left + i * bw + bw / 2;
  const lastI = cum.findIndex((v) => v === total);
  const line = cum.map((v, i) => (i ? "L" : "M") + cx(i).toFixed(1) + "," + yc(v).toFixed(1)).join(" ");
  const hi = tip?.i ?? null;
  const sel = days[si];
  // Day labels on the first day and on Mondays, never closer than 48 px, so "11 Dec" and "14 Dec" cannot collide.
  const labelled = new Set<number>();
  let lastX = -1e9;
  days.forEach((d, i) => {
    if (i !== 0 && parseDay(d.day).getDay() !== 1) return;
    if (cx(i) - lastX < 48) return;
    labelled.add(i); lastX = cx(i);
  });
  const cumText = lastI < 0 ? "" : narrow ? `${num(total)} packed by ${dayName(days[lastI].day, false)}`
    : `All ${num(total)} Christmas baskets packed by ${dayName(days[lastI].day)}`;
  // The label goes right of the end marker when it fits in view, else to its left (over the climb, not across it).
  const seen = Math.min(W, width) - right, cumW = cumText.length * 6.4;
  const cumFits = lastI >= 0 && (cx(lastI) + 10 + cumW <= seen || cx(lastI) - 10 - cumW < left);
  const calloutX = Math.min(Math.max(cx(si), left + 24), W - right - 24);

  function keys(ev: KeyboardEvent<SVGRectElement>, i: number) {
    const k = ev.key;
    if (k === "Enter" || k === " ") { ev.preventDefault(); onPick(days[i].day, true); return; }
    const j = k === "ArrowRight" || k === "ArrowDown" ? Math.min(days.length - 1, i + 1) : k === "ArrowLeft" || k === "ArrowUp" ? Math.max(0, i - 1)
      : k === "Home" ? 0 : k === "End" ? days.length - 1 : -1;
    if (j < 0) return;
    ev.preventDefault();
    onPick(days[j].day, false);
    ev.currentTarget.ownerSVGElement?.querySelectorAll<SVGRectElement>(".bar-hit")[j]?.focus();
  }

  return (
    <>
    <div className="chart" id="days-chart" ref={box}>
      {width > 0 && (
        <svg width={W} height={H} role="group" aria-label="Baskets packed each day" onMouseLeave={() => setTip(null)}>
          {ticks.map((t) => (
            <g key={t} aria-hidden="true"><line className="gridline" x1={left} x2={W - right} y1={y(t)} y2={y(t)} /><text x={left - 6} y={y(t) + 4} textAnchor="end">{t}</text></g>
          ))}
          {/* The picked day: a pine wash that glides to the day clicked. */}
          <motion.rect className="day-sel" y={top} height={H - top - bottom} width={bw}
                       initial={false} animate={{ x: left + si * bw }} transition={snappy} />
          <g className="bars" role="radiogroup" aria-label="Day. Arrow keys pick a day, Enter opens its sheet.">
            {days.map((d, i) => {
              const x = left + i * bw + 2, w = Math.max(3, bw - 4), xmas = d.christmasBaskets || 0, other = d.baskets - xmas;
              return (
                <g key={d.day}>
                  <rect className="bar-hit" x={x - 2} y={top} width={w + 4} height={H - top - bottom}
                        role="radio" aria-checked={d.day === selected} tabIndex={d.day === selected ? 0 : -1}
                        aria-label={`${dayName(d.day)}, ${num(d.baskets)} baskets, ${num(xmas)} wanted by Christmas`}
                        onKeyDown={(ev) => keys(ev, i)}
                        onMouseMove={(ev) => setTip({ x: ev.clientX, y: ev.clientY, i })} onClick={() => onPick(d.day, true)} />
                  <motion.g className={d.day === selected ? "sel" : undefined} pointerEvents="none" initial={{ scaleY: 0, opacity: 1 }}
                            animate={{ scaleY: 1, opacity: hi == null || hi === i || d.day === selected ? 1 : 0.4 }}
                            transition={{ scaleY: { ...arrive, delay: 0.1 + i * 0.018 }, opacity: { duration: 0.15 } }} style={{ transformBox: "fill-box", originY: 1 }}>
                    <rect x={x} y={y(xmas)} width={w} height={y(0) - y(xmas)} fill="var(--series-1)" rx={1} />
                    <rect x={x} y={y(xmas + other)} width={w} height={y(xmas) - y(xmas + other)} fill="var(--series-2)" rx={1} />
                  </motion.g>
                  {labelled.has(i) && <text x={x + w / 2} y={H - bottom + 14} textAnchor="middle" aria-hidden="true">{dayName(d.day, false)}</text>}
                  {d.day === p.christmasEve && (
                    <g aria-hidden="true" pointerEvents="none">
                      <motion.line className="ref" x1={x + w + 2} x2={x + w + 2} y1={top - 4} y2={y(0)} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.6, delay: 0.9 }} />
                      <motion.g initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ delay: 1.4 }}>
                        <text className="ref-label" x={x + w - 2} y={top - 10} textAnchor="end">Christmas Eve</text>
                      </motion.g>
                    </g>
                  )}
                </g>
              );
            })}
          </g>
          <g aria-hidden="true" pointerEvents="none">
            <motion.line className="ref" x1={left} x2={W - right} y1={y(cap)} y2={y(cap)} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.6, delay: 0.6 }} />
            <text className="ref-label" x={left + 4} y={y(cap) - 5}>Typical day: {cap} baskets</text>
            {/* The running total draws itself across after the bars have grown. */}
            <motion.path className="cum" d={line} fill="none" initial={{ pathLength: 0 }} animate={{ pathLength: 1 }} transition={{ duration: 1.6, delay: 0.7, ease: [0.22, 1, 0.36, 1] }} />
            {lastI >= 0 && (
              <motion.g initial={{ opacity: 0, scale: 0 }} animate={{ opacity: 1, scale: 1 }} transition={{ type: "spring", bounce: 0.5, duration: 0.6, delay: 1.9 }}
                        style={{ transformBox: "fill-box", originX: 0.5, originY: 0.5 }}>
                <circle cx={cx(lastI)} cy={yc(total)} r={4} className="cum-dot" />
              </motion.g>
            )}
            {lastI >= 0 && (
              <g transform={`translate(${cumFits ? cx(lastI) + 10 : cx(lastI) - 10} ${yc(total) - 9})`}>
                <motion.text className="cum-label" textAnchor={cumFits ? "start" : "end"} initial={{ opacity: 0, x: -8 }} animate={{ opacity: 1, x: 0 }} transition={{ ...arrive, delay: 2 }}>
                  {cumText}
                </motion.text>
              </g>
            )}
            {/* A callout over the picked day that glides with it; kept inside the plot so it never covers the scale. */}
            <motion.g initial={false} animate={{ x: calloutX, y: Math.min(y(sel.baskets), y(0) - 4) - 10 }} transition={snappy}>
              <rect x={-22} y={-18} width={44} height={18} rx={3} className="callout" />
              <text x={0} y={-5} textAnchor="middle" className="callout-t">{num(sel.baskets)}</text>
            </motion.g>
            <line className="axis-line" x1={left} x2={W - right} y1={y(0)} y2={y(0)} />
          </g>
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
    {scrolls && <p className="chart-hint">Scroll the chart sideways to see every day.</p>}
    </>
  );
}

interface DaySheetData {
  day: string; baskets: number; christmasBaskets: number;
  receive: { receiptId: string; supplier: string; part: string; quantity: number; due: string }[];
  pick: { zone: string; part: string; lotNumber: string; expires: string; quantity: number }[];
  pack: { salesOrderId: string; customer: string; product: string; baskets: number; onShelf: string; shipEarly: boolean; wantedByChristmas: boolean }[];
}

type Step = "receive" | "pick" | "pack";

/** The day's basket lines, one row per order: an order can hold several kinds of basket. */
function byOrder(pack: DaySheetData["pack"]) {
  const m = new Map<string, DaySheetData["pack"][number] & { items: { product: string; baskets: number }[] }>();
  pack.forEach((x) => {
    const o = m.get(x.salesOrderId);
    if (o) { o.items.push({ product: x.product, baskets: x.baskets }); o.baskets += x.baskets; o.shipEarly ||= x.shipEarly; o.wantedByChristmas ||= x.wantedByChristmas; }
    else m.set(x.salesOrderId, { ...x, items: [{ product: x.product, baskets: x.baskets }] });
  });
  return Array.from(m.values());
}

function DaySheet({ day, asOf, onShown }: { day: string; asOf: string; onShown: () => void }) {
  const { api, setPrintFrom } = useDesk();
  const { data: d, error, loading, retry } = useLoad(() => api<DaySheetData>(TD + "/plan/day/" + day), [day]);
  const [step, setStep] = useState<Step | null>(null);
  useEffect(() => { if (d && d.day === day) onShown(); }, [d, day]); // eslint-disable-line react-hooks/exhaustive-deps
  if (error) return <Failed what={"the day sheet for " + dayName(day)} error={error} onRetry={retry} />;
  if (!d) return <Skeleton height={280} />;
  const zones = Array.from(new Set(d.pick.map((x) => x.zone))).sort();
  const pick = d.pick.slice().sort((a, b) => (a.zone < b.zone ? -1 : a.zone > b.zone ? 1 : a.part < b.part ? -1 : 1));
  const orders = byOrder(d.pack);
  const steps: { key: Step; label: string; n: number; note: string }[] = [
    { key: "receive", label: "Receive", n: d.receive.length, note: d.receive.length ? `${d.receive.length === 1 ? "delivery" : "deliveries"} the baskets need` : "nothing to receive" },
    { key: "pick", label: "Pick", n: d.pick.length, note: `lots across ${zones.length} ${zones.length === 1 ? "zone" : "zones"}` },
    { key: "pack", label: "Pack", n: orders.length, note: `${orders.length === 1 ? "order" : "orders"}, ${plural(d.baskets, "basket")}` },
  ];
  const current: Step = step || steps.find((x) => x.n > 0)?.key || "pack";
  const ci = steps.findIndex((x) => x.key === current);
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
      <div className="ds-steps" role="tablist" aria-label={"Day sheet for " + dayName(d.day)}>
        {steps.map((x, i) => (
          <button key={x.key} type="button" role="tab" id={"ds-tab-" + x.key} aria-controls="ds-panel" aria-selected={current === x.key}
                  tabIndex={current === x.key ? 0 : -1} className="ds-step" onClick={() => setStep(x.key)}
                  onKeyDown={(ev) => tabKeys(ev, i, steps.length, (j) => setStep(steps[j].key))}>
            {current === x.key && <motion.span layoutId="ds-step-mark" className="ds-mark" transition={snappy} />}
            <span className="ds-n">{String(i + 1).padStart(2, "0")}</span>
            <span className="ds-label">{x.label}</span>
            <span className="ds-count"><CountUp key={d.day + x.key} to={x.n} duration={0.5} /></span>
            <span className="ds-note">{x.note}</span>
          </button>
        ))}
      </div>
      <div role="tabpanel" id="ds-panel" aria-labelledby={"ds-tab-" + steps[ci].key} tabIndex={0}>
        <AnimatePresence mode="wait" initial={false}>
          <motion.div key={d.day + current} className="ds-body" initial={{ opacity: 0, y: 8, filter: "blur(4px)" }} animate={{ opacity: 1, y: 0, filter: "blur(0px)" }}
                      exit={{ opacity: 0, y: -4, filter: "blur(4px)" }} transition={{ ...arrive, duration: 0.35 }}>
            {current === "receive" && (
              <Table head={["Delivery", "Supplier", "Part", { label: "Units used today", num: true }, "Due"]}
                     rows={d.receive.map((r) => [<span key="i" className="mono">{shortId(r.receiptId)}</span>, r.supplier, r.part, num(r.quantity),
                       <>{dayName(r.due)}{r.due.slice(0, 10) < asOf && <> <span className="badge late">overdue</span></>}</>])}
                     empty="Nothing to receive for today's baskets: every part is already on the shelves." />
            )}
            {current === "pick" && (
              <Table head={["Zone", "Part", "Lot", "Expires", { label: "Units", num: true }]}
                     rows={pick.map((x) => [<span key="z" className={"zone-chip z-" + x.zone.toLowerCase()}>{x.zone.toLowerCase()}</span>, x.part,
                       <span key="l" className="mono">{x.lotNumber}</span>, dayName(x.expires), num(x.quantity)])}
                     empty="Nothing to pick." />
            )}
            {current === "pack" && (
              <Table head={["Order", "Customer", "Baskets in it", { label: "Baskets", num: true }, "On the shelf", "", ""]}
                     rows={orders.map((x) => [<span key="o" className="mono">{shortId(x.salesOrderId)}</span>, x.customer,
                       <span key="b" className="ds-items">{x.items.map((it, j) => <span key={j}>{it.baskets > 1 ? `${num(it.baskets)} × ` : ""}{it.product}</span>)}</span>,
                       num(x.baskets), dayName(x.onShelf),
                       x.shipEarly ? <span className="badge open">packed early</span> : x.wantedByChristmas ? <span className="badge">Christmas</span> : "",
                       <Link key="n" className="link-btn" href={"/notices#order=" + x.salesOrderId} title="The store's ship notice (UBL DespatchAdvice) for this order">Ship notice</Link>])}
                     empty="Nothing to pack." />
            )}
          </motion.div>
        </AnimatePresence>
      </div>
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
