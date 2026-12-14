"use client";
// The home page's middle: how a plan is made (a rule that fills as the steps are read), what it found (tabs
// with a sliding pill), the stress test (toggles that re-plan the scoreboard), and the questions.
import { AnimatePresence, motion, useInView, useScroll, useSpring } from "motion/react";
import { useRef, useState } from "react";
import { FIG } from "@/lib/figures";
import { num } from "@/lib/format";
import { arrive, settle, snappy } from "@/lib/motion";
import { Icon } from "../icons";
import { CountUp } from "../ui";

// ------------------------------------------------------------------ how a plan is made
const STEPS: [string, string, string][] = [
  ["Read SCO", "Open sales orders, inventory lots, inbound deliveries and the shipment history, straight from SCO's data model.", "504 open orders, 216 wanted by Christmas Eve"],
  ["Measure the trip and the day", "The longest trip any delivered shipment took to a store, and the median number of baskets shipped in a day.", "4 days on the road, 295 baskets a day"],
  ["Give every basket its stock", "Lots first expiring first out, never one with 21 days or less to go, then inbound in the order it is expected.", "A basket is packed only when every part is there"],
  ["Plan day by day", "Each basket on its order's ship day, or today if that has passed, and never more than a normal day's packing.", "204 Christmas orders on the shelf in time"],
  ["Turn the gap into decisions", "Pack 12 orders a day or two early. Re-promise 82 orders the plan gets there in time. Each one an SCO Issue.", "216 of 216 with today's decisions"],
  ["Try to break it", "Plan again with every supplier as late as it has ever been, and with every lot in a damp zone lost.", "Still 216 of 216"],
];

export function How() {
  const ref = useRef<HTMLOListElement>(null);
  const { scrollYProgress } = useScroll({ target: ref, offset: ["start 70%", "end 60%"] });
  const fill = useSpring(scrollYProgress, { stiffness: 200, damping: 40 });
  return (
    <ol className="how" ref={ref}>
      <span className="how-rail" aria-hidden="true"><motion.i style={{ scaleY: fill }} /></span>
      {STEPS.map(([h, t, out], i) => (
        <motion.li key={h} initial={{ opacity: 0.25 }} whileInView={{ opacity: 1 }} viewport={{ margin: "-45% 0px -45% 0px" }} transition={{ duration: 0.4 }}>
          <span className="how-n">{String(i + 1).padStart(2, "0")}</span>
          <div>
            <h3>{h}</h3>
            <p className="muted">{t}</p>
          </div>
          <p className="how-out">{out}</p>
        </motion.li>
      ))}
    </ol>
  );
}

// ------------------------------------------------------------------ what it found
const TABS = ["Christmas orders", "Suppliers", "Humidity", "Decisions"] as const;

export function Found() {
  const [tab, setTab] = useState<(typeof TABS)[number]>("Christmas orders");
  return (
    <div className="found">
      <div className="seg" role="tablist" aria-label="Findings">
        {TABS.map((t) => (
          <button key={t} role="tab" aria-selected={tab === t} onClick={() => setTab(t)}>
            {tab === t && <motion.span layoutId="found-pill" className="seg-pill" transition={snappy} />}
            <span className="lbl">{t}</span>
          </button>
        ))}
      </div>
      <div className="found-stage">
        <AnimatePresence mode="wait" initial={false}>
          <motion.div key={tab} role="tabpanel" className="found-panel" initial={{ opacity: 0, y: 10, filter: "blur(6px)" }}
                      animate={{ opacity: 1, y: 0, filter: "blur(0px)" }} exit={{ opacity: 0, y: -6, filter: "blur(6px)" }} transition={{ ...arrive, duration: 0.45 }}>
            {tab === "Christmas orders" && <ChristmasPanel />}
            {tab === "Suppliers" && <SupplierPanel />}
            {tab === "Humidity" && <HumidityPanel />}
            {tab === "Decisions" && <DecisionsPanel />}
          </motion.div>
        </AnimatePresence>
      </div>
    </div>
  );
}

function Figure({ n, of, label }: { n: number; of?: string; label: string }) {
  return <div className="fig"><b><CountUp to={n} duration={0.8} />{of && <span className="of">{of}</span>}</b><span>{label}</span></div>;
}

function ChristmasPanel() {
  const all = FIG.christmasOrders;
  const segs: [number, string, string][] = [
    [FIG.asPromised, "s1", `${FIG.asPromised} promised in time today`],
    [FIG.plan - FIG.asPromised, "s2", `${FIG.plan - FIG.asPromised} more as the plan packs them`],
    [FIG.withDecisions - FIG.plan, "s3", `${FIG.withDecisions - FIG.plan} more packed early`],
  ];
  return (
    <div className="panel-grid">
      <div>
        <Figure n={FIG.withDecisions} of={` of ${all}`} label="orders wanted by Christmas Eve on the shelf in time, with today's decisions" />
        <p className="muted">Today only {FIG.asPromised} are promised in time. Planning the packing day by day gets {FIG.plan} there; packing {FIG.shipEarly} orders early gets the rest.</p>
      </div>
      <div className="stack-bar">
        <div className="sb-track">
          {segs.map(([n, cls], k) => (
            <motion.i key={cls} className={cls} style={{ width: `${(100 * n) / all}%`, originX: 0 }} initial={{ scaleX: 0 }} animate={{ scaleX: 1 }} transition={{ ...arrive, duration: 0.8, delay: 0.1 + k * 0.3 }} />
          ))}
        </div>
        <ul className="sb-legend">{segs.map(([, cls, t]) => <li key={cls}><i className={cls} />{t}</li>)}</ul>
      </div>
    </div>
  );
}

function SupplierPanel() {
  return (
    <div className="panel-grid">
      <div>
        <Figure n={83} of="%" label={`of ${num(FIG.shipments.total)} supply shipments arrived on the day asked for (${num(FIG.shipments.onTime)})`} />
        <p className="muted">Golden Oven Bakery and Prairie Crunch Snacks run well below SCO&apos;s 75% line. Every delivery a Christmas basket waits for is tested at its supplier&apos;s worst slip, and none would make an order late.</p>
      </div>
      <ul className="rank">
        {FIG.suppliers.map(([name, rate], i) => (
          <li key={name}>
            <span>{name}</span>
            <span className="rank-track"><motion.i className={rate >= 90 ? "ok" : rate >= 75 ? "watch" : "warn"} initial={{ width: 0 }} animate={{ width: `${rate}%` }} transition={{ ...arrive, duration: 0.8, delay: i * 0.06 }} /></span>
            <b className="mono">{Math.round(rate)}%</b>
          </li>
        ))}
      </ul>
    </div>
  );
}

function HumidityPanel() {
  return (
    <div className="panel-grid">
      <div>
        <Figure n={FIG.stress.dampLots} label="lots sit in zones forecast to go above their humidity limit for 3 hours or more" />
        <p className="muted">The outdoor forecast, warmed to each zone&apos;s winter temperature. The receiving dock reaches 100% overnight on 13 to 14 December; the climate room stays at 50%.</p>
      </div>
      <ul className="rank zones-rank">
        {FIG.zones.map((z, i) => (
          <li key={z.name}>
            <span>{z.name}</span>
            <span className="rank-track"><motion.i className={z.hours ? "warn" : "ok"} initial={{ width: 0 }} animate={{ width: `${z.peak}%` }} transition={{ ...arrive, duration: 0.8, delay: i * 0.06 }} /></span>
            <b className="mono">{z.hours ? `${z.hours} h` : "dry"}</b>
          </li>
        ))}
      </ul>
    </div>
  );
}

function DecisionsPanel() {
  const rows: [string, number, string][] = [
    ["Pack early", FIG.shipEarly, "orders packed a day or two before their ship day, so the trip still makes Christmas Eve"],
    ["Re-promise", FIG.repromise, `orders promised after Christmas that arrive in time, in one Issue per customer (${FIG.repromiseCustomers})`],
    ["Chase", 0, "deliveries that would be too late at their supplier's worst: none today"],
  ];
  return (
    <div className="panel-grid">
      <div>
        <Figure n={FIG.decisions} label="SCO Issues raised today, each closed from the desk with a note" />
        <p className="muted">Re-planning reads which Issues are closed and keeps them closed, so a decision made once stays made.</p>
      </div>
      <ul className="dec-list">
        {rows.map(([h, n, t], i) => (
          <motion.li key={h} initial={{ opacity: 0, x: 12 }} animate={{ opacity: 1, x: 0 }} transition={{ ...arrive, delay: i * 0.08 }}>
            <b className="mono">{n}</b><span><strong>{h}</strong> {t}</span>
          </motion.li>
        ))}
      </ul>
    </div>
  );
}

// ------------------------------------------------------------------ stress test
export function Stress() {
  const [late, setLate] = useState(0);
  const [damp, setDamp] = useState(false);
  const S = FIG.stress, all = FIG.christmasOrders;
  const curve = damp ? S.lateByDamp : S.lateBy;
  const n = curve[late];
  const holds = n === all;
  const holdsUpTo = curve.findIndex((v) => v < all) - 1;
  const days = (d: number) => `${d} ${d === 1 ? "day" : "days"}`;
  let why: string;
  if (late === 0 && !damp) why = "Drag the slider. Each step is the whole plan made again with every open delivery that many days late.";
  else if (holds && late === 0) why = `All ${S.dampLots} damp lots lost: the baskets take other lots and deliveries, and every Christmas order still makes it.`;
  else if (holds) why = `Every delivery ${days(late)} late${damp ? ` and the damp lots lost` : ""}: every Christmas order still makes it.${late >= FIG.worstSlip ? ` No supplier has ever been more than ${FIG.worstSlip} days late.` : ""}`;
  else why = `${all - n} Christmas orders miss Christmas Eve. The plan holds up to ${days(holdsUpTo)} late; the worst slip on record is ${FIG.worstSlip} days.`;
  return (
    <div className="stress">
      <div className="toggles">
        <div className="slip">
          <label htmlFor="slip-days" className="tl">
            <b>Every delivery late by <span className="slip-n">{days(late)}</span></b>
            <span>All {num(FIG.openReceipts)} open supplier deliveries and purchase order lines, moved back together</span>
          </label>
          <input id="slip-days" type="range" min={0} max={14} step={1} value={late} onChange={(e) => setLate(+e.target.value)}
                 style={{ ["--fill" as string]: `${(late / 14) * 100}%` }} aria-valuetext={`${days(late)} late`} />
          <div className="slip-ticks">
            <span aria-hidden="true">0</span>
            <button type="button" style={{ left: `${(FIG.worstSlip / 14) * 100}%` }} onClick={() => setLate(FIG.worstSlip)}
                    aria-label={`Set to the worst slip on record, ${FIG.worstSlip} days`}>worst on record</button>
            <span aria-hidden="true">14 days</span>
          </div>
        </div>
        <Toggle on={damp} set={setDamp} label={`All ${S.dampLots} lots in damp zones lost`} note="Every lot forecast above its humidity limit" />
      </div>
      <div className={"stress-out" + (holds ? "" : " broken")}>
        <span className="stress-n"><CountUp to={n} duration={0.6} /><span className="of"> of {all}</span></span>
        <span className="muted">Christmas orders still on the shelf in time</span>
        <StressCurve late={late} damp={damp} />
        <AnimatePresence mode="wait" initial={false}>
          <motion.p key={why} className="small stress-why" initial={{ opacity: 0, y: 4 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0 }} transition={{ duration: 0.15 }}>
            {why}
          </motion.p>
        </AnimatePresence>
      </div>
    </div>
  );
}

/** Christmas orders in time against days late: the plan's real margin, drawn as a step line. */
function StressCurve({ late, damp }: { late: number; damp: boolean }) {
  const S = FIG.stress, all = FIG.christmasOrders;
  const W = 400, H = 150, l = 8, r = 8, t = 18, b = 22;
  const x = (d: number) => l + ((W - l - r) * d) / 14;
  const y = (v: number) => t + (H - t - b) * (1 - v / all);
  const step = (c: number[]) => c.map((v, d) => (d ? `H${x(d - 0.5).toFixed(1)}V${y(v).toFixed(1)}` : `M${x(0)},${y(v).toFixed(1)}`)).join("") + `H${x(14)}`;
  const curve = damp ? S.lateByDamp : S.lateBy, other = damp ? S.lateBy : S.lateByDamp;
  const ref = useRef<SVGSVGElement>(null);
  const seen = useInView(ref, { once: true, margin: "0px 0px -10% 0px" });
  const breakX = x(S.holdsUpTo + 0.5);
  return (
    <svg ref={ref} className="stress-curve" viewBox={`0 0 ${W} ${H}`} role="img"
         aria-label={`Christmas orders in time by days late: all ${all} up to ${S.holdsUpTo} days, then ${S.lateBy[S.holdsUpTo + 1]}`}>
      <motion.rect x={breakX} y={t - 6} width={x(14) - breakX + r} height={H - t - b + 6} className="sc-break"
                   initial={{ opacity: 0 }} animate={{ opacity: seen ? 1 : 0 }} transition={{ duration: 0.6, delay: 1 }} />
      <motion.text x={x(14)} y={t - 8} textAnchor="end" className="sc-label hot" initial={{ opacity: 0 }} animate={{ opacity: seen ? 1 : 0 }} transition={{ delay: 1.2 }}>
        breaks at {S.holdsUpTo + 1} days
      </motion.text>
      <line x1={x(FIG.worstSlip)} x2={x(FIG.worstSlip)} y1={t - 6} y2={H - b} className="sc-worst" />
      <text x={x(FIG.worstSlip) + 4} y={H - b - 6} className="sc-label">worst on record</text>
      <line x1={l} x2={W - r} y1={H - b} y2={H - b} className="sc-axis" />
      {[0, 7, 14].map((d) => <text key={d} x={x(d)} y={H - 6} textAnchor={d === 0 ? "start" : d === 14 ? "end" : "middle"} className="sc-label">{d} d late</text>)}
      <motion.path className="sc-other" fill="none" initial={false} animate={{ d: step(other) }} transition={{ ...arrive, duration: 0.5 }} />
      <motion.path className="sc-line" fill="none" initial={{ d: step(curve), pathLength: 0 }} animate={{ d: step(curve), pathLength: seen ? 1 : 0 }}
                   transition={{ d: { ...arrive, duration: 0.5 }, pathLength: { duration: 1.2, ease: [0.22, 1, 0.36, 1] } }} />
      <motion.g initial={false} animate={{ x: x(late), y: y(curve[late]) }} transition={snappy}>
        <line y1={0} y2={H - b - y(curve[late])} className="sc-cursor" />
        <circle r={5} className={"sc-dot" + (curve[late] < all ? " hot" : "")} />
      </motion.g>
    </svg>
  );
}

function Toggle({ on, set, label, note }: { on: boolean; set: (v: boolean) => void; label: string; note: string }) {
  return (
    <button type="button" role="switch" aria-checked={on} className={"toggle" + (on ? " on" : "")} onClick={() => set(!on)}>
      <span className="sw"><motion.i layout transition={snappy} /></span>
      <span className="tl"><b>{label}</b><span>{note}</span></span>
    </button>
  );
}

// ------------------------------------------------------------------ questions
const FAQ: [string, string][] = [
  ["Where does the data come from?", "From InterSystems Supply Chain Orchestrator's own data model on the same IRIS instance: sales orders, inventory lots, receipts, shipments and products. Nothing is copied out; the plan is worked out in ObjectScript next to the data."],
  ["Why do 82 orders need re-promising?", "They are promised after Christmas but wanted by Christmas Eve. The plan gets them to the shelf in time, so the customer can be told the earlier date. Each customer gets one SCO Issue listing the new dates."],
  ["What does first expiring first out mean here?", "A basket takes the lot that expires soonest, but never one with 21 days or less to go on the day it is packed. The Lots page shows which lot ships next and why each earlier lot was skipped."],
  ["How is warehouse humidity worked out?", "From an hourly outdoor forecast (Open-Meteo): the same water content warmed to each zone's winter temperature. A zone is at risk when a lot stored there is above its own limit for 3 hours or more in a row."],
  ["Can I see the numbers behind it?", "Yes. The Show the math page explains every figure and lists the REST calls it comes from. The KPIs are SCO's own, with their thresholds, and also appear on an IRIS BI dashboard."],
  ["What does marking a decision done do?", "It closes the Issue in SCO with your note, through SCO's own API. Re-planning reads that and keeps it closed."],
];

export function Faq() {
  const [open, setOpen] = useState<number | null>(0);
  return (
    <div className="faq">
      {FAQ.map(([q, a], i) => (
        <div key={q} className={"faq-item" + (open === i ? " open" : "")}>
          <button type="button" aria-expanded={open === i} onClick={() => setOpen(open === i ? null : i)}>
            <span>{q}</span>
            <motion.span className="faq-plus" animate={{ rotate: open === i ? 45 : 0 }} transition={snappy} aria-hidden="true">
              <svg viewBox="0 0 16 16" width="16" height="16"><path d="M8 3v10M3 8h10" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" /></svg>
            </motion.span>
          </button>
          <AnimatePresence initial={false}>
            {open === i && (
              <motion.div className="faq-a" initial={{ height: 0, opacity: 0 }} animate={{ height: "auto", opacity: 1 }} exit={{ height: 0, opacity: 0 }} transition={settle}>
                <p>{a}</p>
              </motion.div>
            )}
          </AnimatePresence>
        </div>
      ))}
    </div>
  );
}

export { Icon };
