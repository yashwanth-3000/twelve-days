"use client";
// "What it does": six small pictures of the desk's pages, each one quietly doing its job on a loop, drawn
// from the real figures. A loop only runs while its picture is on screen, and not at all when the reader has
// asked for less motion: then each picture shows its last frame.
import { AnimatePresence, motion, useInView } from "motion/react";
import { useEffect, useRef, useState, type ReactNode } from "react";
import { FIG } from "@/lib/figures";
import { arrive, settle, snappy } from "@/lib/motion";
import { Icon } from "../icons";
import { useStill } from "./useStill";

/** Steps 0..n-1 every `ms` while `ref` is on screen; holds on `last` when less motion is asked for. */
function useLoop(n: number, ms: number, last = n - 1) {
  const ref = useRef<HTMLDivElement>(null);
  const inView = useInView(ref, { margin: "-10% 0px -10% 0px" });
  const still = useStill();
  const [step, setStep] = useState(0);
  useEffect(() => {
    if (!inView || still) return;
    const t = setInterval(() => setStep((s) => (s + 1) % n), ms);
    return () => clearInterval(t);
  }, [inView, still, n, ms]);
  return { ref, step: still ? last : step, inView, still };
}

function Cell({ children, lead, text, index }: { children: ReactNode; lead: string; text: string; index: number }) {
  return (
    <motion.div className="cell" initial={{ opacity: 0, y: 20 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true, margin: "0px 0px -10% 0px" }}
                transition={{ ...arrive, delay: (index % 3) * 0.08 }}>
      <div className="art">{children}</div>
      <p><b>{lead}</b> {text}</p>
    </motion.div>
  );
}

export default function LiveCells() {
  return (
    <div className="cells c3">
      <Cell index={0} lead="Plan." text="Every Christmas basket packed on the day that still gets it to the store, within a normal day's packing."><PlanArt /></Cell>
      <Cell index={1} lead="Decisions." text="What it takes to get the rest there, as SCO Issues: pack early, re-promise, chase. Mark one done and SCO closes it."><DecisionsArt /></Cell>
      <Cell index={2} lead="Suppliers." text="On-time delivery from SCO's own KPI, and every delivery a Christmas basket waits for, tested at the supplier's worst."><SuppliersArt /></Cell>
      <Cell index={3} lead="Lots." text="The next lot to ship, first expiring first out: the batch that expires soonest goes first, skipping any with 21 days or less to go."><LotsArt /></Cell>
      <Cell index={4} lead="Humidity." text="The weather forecast turned into humidity per warehouse zone, and the lots that would sit too damp."><HumidityArt /></Cell>
      <Cell index={5} lead="Print." text="The plan as a PDF for the warehouse floor: scoreboard, decisions, damp zones and day sheets."><PrintArt /></Cell>
    </div>
  );
}

// ------------------------------------------------------------------ plan: bars with a day being packed
function PlanArt() {
  const days = FIG.days.slice(0, 10);
  const { ref, step } = useLoop(days.length, 1000);
  const max = 139;
  return (
    <div ref={ref} className="mock plan-art">
      <div className="mock-head"><span>Baskets packed each day</span><span className="mono">{days[step][0]} Dec &middot; {days[step][1]}</span></div>
      <div className="mini-bars">
        {days.map(([d, all, x], i) => (
          <div key={d} className={"mb" + (i === step ? " on" : "")}>
            <motion.i className="all" style={{ height: `${(100 * all) / max}%` }} initial={{ scaleY: 0 }} whileInView={{ scaleY: 1 }} viewport={{ once: true }} transition={{ ...arrive, delay: i * 0.05 }} />
            <motion.i className="xm" style={{ height: `${(100 * x) / max}%` }} initial={{ scaleY: 0 }} whileInView={{ scaleY: 1 }} viewport={{ once: true }} transition={{ ...arrive, delay: 0.1 + i * 0.05 }} />
            {i === step && <motion.span layoutId="plan-art-sel" className="sel" transition={snappy} />}
          </div>
        ))}
      </div>
      <div className="mini-axis"><span>11 Dec</span><span>20 Dec</span></div>
    </div>
  );
}

// ------------------------------------------------------------------ decisions: a note typed, marked done, moved down
const DECISIONS = [
  "Pack 2eb6feb2 on 20 Dec, not 21 Dec",
  "Re-promise 9 orders: shelf by 24 Dec",
  "Pack 57039c28 on 20 Dec, not 23 Dec",
];
const NOTE = "Night shift packed it";

function DecisionsArt() {
  const { ref, inView, still } = useLoop(1, 1e9);
  const [phase, setPhase] = useState<"type" | "done" | "move">("type");
  const [typed, setTyped] = useState(0);
  const [rows, setRows] = useState([0, 1, 2]);
  // Less motion: the last frame, the first decision marked done and moved to the bottom.
  useEffect(() => {
    if (still) { setPhase("move"); setRows([1, 2, 0]); setTyped(0); }
  }, [still]);
  useEffect(() => {
    if (!inView || still) return;
    let t: ReturnType<typeof setTimeout>;
    if (phase === "type") {
      t = typed < NOTE.length ? setTimeout(() => setTyped((n) => n + 1), 45) : setTimeout(() => setPhase("done"), 500);
    } else if (phase === "done") {
      t = setTimeout(() => { setPhase("move"); setRows((r) => [...r.slice(1), r[0]]); }, 1100);
    } else {
      t = setTimeout(() => { setTyped(0); setPhase("type"); }, 1600);
    }
    return () => clearTimeout(t);
  }, [inView, still, phase, typed]);
  const top = rows[0];
  return (
    <div ref={ref} className="mock dec-art">
      <div className="mock-head"><span>Today&apos;s decisions</span><span className="mono">SCO Issues</span></div>
      <div className="dec-rows">
        {rows.map((r, k) => {
          const done = (phase === "move" && k === rows.length - 1) || (phase === "done" && r === top);
          return (
            <motion.div key={r} layout="position" transition={settle} className={"dec-row" + (done ? " done" : "")}>
              <span className="dec-text">{DECISIONS[r]}</span>
              <AnimatePresence mode="popLayout" initial={false}>
                {done
                  ? <motion.span key="d" className="tick" initial={{ scale: 0 }} animate={{ scale: 1 }} transition={{ type: "spring", bounce: 0.5, duration: 0.5 }}><Icon name="check" /></motion.span>
                  : <motion.span key="o" className="open-dot" exit={{ scale: 0 }} />}
              </AnimatePresence>
              {k === 0 && phase === "type" && (
                <div className="dec-note"><span>{NOTE.slice(0, typed)}<motion.i className="caret" animate={{ opacity: [1, 0] }} transition={{ duration: 0.5, repeat: Infinity, repeatType: "mirror" }} /></span><b>Mark done</b></div>
              )}
            </motion.div>
          );
        })}
      </div>
    </div>
  );
}

// ------------------------------------------------------------------ suppliers: bars against SCO's two lines
// The KPI's own thresholds: below 90% is "watch", below 75% is "warning".
const WATCH = 90, WARNING = 75;
/** A supplier's name without the trade word, short enough for the picture. */
const short = (name: string) => name.replace(/\s+(Packaging|Confections|Nut Co\.|Chocolatiers|Bakery|Snacks)$/, "");

function SuppliersArt() {
  const { ref, step } = useLoop(2, 2600, 0);
  const line = (p: number) => ({ left: `calc(96px + (100% - 96px - 52px) * ${p / 100})` });
  return (
    <div ref={ref} className="mock sup-art">
      <div className="mock-head"><span>On-time delivery</span><span className="mono" title={`SCO watches a supplier below ${WATCH}% and warns below ${WARNING}%`}>watch &lt;{WATCH}% &middot; warn &lt;{WARNING}%</span></div>
      <div className="sup-rows">
        {FIG.suppliers.map(([name, rate], i) => (
          <div key={name} className="sup-row">
            <span className="sup-name" title={name}>{short(name)}</span>
            <span className="sup-track">
              <motion.i className={rate >= WATCH ? "ok" : rate >= WARNING ? "watch" : "warn"} style={{ ["--w" as string]: `${rate}%` }}
                        initial={{ width: 0 }} whileInView={{ width: `${rate}%` }} viewport={{ once: true }}
                        animate={step && rate < WATCH ? { opacity: [1, 0.45, 1] } : { opacity: 1 }} transition={{ ...arrive, duration: 0.9, delay: i * 0.08 }} />
            </span>
            <span className="mono sup-v">{rate.toFixed(1)}%</span>
          </div>
        ))}
        <span className="target" style={line(WATCH)} />
        <span className="target warning" style={line(WARNING)} />
      </div>
    </div>
  );
}

// ------------------------------------------------------------------ lots: first expiring first out, 21 days
function LotsArt() {
  const all = [...FIG.lots.skipped.map(([lot, exp, why]) => ({ lot, exp, why: why === "expired" ? "expired" : why.replace(" days left", " d left"), ships: false })), { lot: FIG.lots.ships.lot, exp: FIG.lots.ships.expires, why: "ships", ships: true }];
  const { ref, step } = useLoop(all.length + 2, 700, all.length + 1);
  return (
    <div ref={ref} className="mock lots-art">
      <div className="mock-head"><span>{FIG.lots.item}</span><span className="mono">ship 11 Dec</span></div>
      <div className="lots-row">
        {all.map((l, i) => {
          const checked = step > i, picked = l.ships && checked;
          return (
            <motion.div key={l.lot} className={"lot" + (picked ? " picked" : "") + (checked && !l.ships ? " no" : "")}
                        animate={picked ? { y: -8 } : { y: 0 }} transition={snappy}>
              <b>{l.exp}</b>
              <span>{checked ? l.why : " "}</span>
              {checked && !l.ships && <motion.i className="strike" initial={{ scaleX: 0 }} animate={{ scaleX: 1 }} transition={arrive} />}
            </motion.div>
          );
        })}
      </div>
      <div className="lots-answer-slot">
        <AnimatePresence>
          {step >= all.length && (
            <motion.p className="lots-answer" initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0 }} transition={snappy}>
              Ship lot <b>{FIG.lots.ships.lot}</b>
            </motion.p>
          )}
        </AnimatePresence>
      </div>
    </div>
  );
}

// ------------------------------------------------------------------ humidity: the dock's real night of 13 to 14 Dec
// Hourly humidity at the receiving dock from 14:00 on Sun 13 Dec, against the lowest lot limit stored there (60%).
const HUM = [54, 57, 60, 61, 63, 72, 73, 73, 73, 73, 80, 93, 100, 100, 100, 100, 100, 100, 100, 92, 88, 82, 67, 55, 47, 32];
function HumidityArt() {
  // The still frame is 12:00 on Monday, the last hour above the limit: 20 hours in a row.
  const { ref, step } = useLoop(HUM.length, 340, 22);
  const W = 300, H = 110, LIMIT = 60;
  const x = (i: number) => (i * W) / (HUM.length - 1), y = (v: number) => H - 6 - ((v - 25) / 80) * (H - 12);
  const pts = HUM.map((v, i) => `${x(i).toFixed(1)},${y(v).toFixed(1)}`).join(" ");
  let run = 0;
  for (let i = 0; i <= step; i++) run = HUM[i] > LIMIT ? run + 1 : 0;
  return (
    <div ref={ref} className="mock hum-art">
      <div className="mock-head"><span>Receiving dock</span><motion.span key={run >= 3 ? "risk" : "ok"} className={"mono " + (run >= 3 ? "risk" : "")} initial={{ opacity: 0 }} animate={{ opacity: 1 }}>{run >= 3 ? `${run} h above the limit` : "below the limit"}</motion.span></div>
      <div className="hum-plot">
      <svg viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none">
        <line x1={0} x2={W} y1={y(LIMIT)} y2={y(LIMIT)} className="limit" />
        <motion.polyline points={pts} fill="none" stroke="var(--brand)" strokeWidth={2} vectorEffect="non-scaling-stroke"
                         initial={{ pathLength: 0 }} whileInView={{ pathLength: 1 }} viewport={{ once: true }} transition={{ duration: 1.6, ease: [0.22, 1, 0.36, 1] }} />
        <motion.line y1={0} y2={H} className="scrub" animate={{ x1: x(step), x2: x(step) }} transition={snappy} vectorEffect="non-scaling-stroke" />
        <motion.circle r={4} animate={{ cx: x(step), cy: y(HUM[step]) }} transition={snappy} className={HUM[step] > LIMIT ? "hot" : ""} />
      </svg>
      <span className="limit-label" style={{ top: `${(100 * y(LIMIT)) / H}%` }}>lot limit {LIMIT}%</span>
      </div>
      <div className="mini-axis"><span>Sun 13 Dec, 14:00</span><span>Mon 14 Dec, 15:00</span></div>
    </div>
  );
}

// ------------------------------------------------------------------ print: a sheet printing line by line
function PrintArt() {
  const LINES = 7;
  const { ref, step } = useLoop(LINES + 4, 380, LINES + 2);
  return (
    <div ref={ref} className="mock print-art">
      <div className="printer"><span /></div>
      <AnimatePresence mode="wait">
        {step < LINES + 3 && (
          <motion.div key="sheet" className="paper" initial={{ y: -30, opacity: 0 }} animate={{ y: 0, opacity: 1 }} exit={{ y: 40, opacity: 0, transition: { duration: 0.35 } }} transition={settle}>
            <b>Packing plan</b>
            <span className="paper-sub">Fri 11 Dec &middot; 216 of 216 on the shelf</span>
            {Array.from({ length: LINES }).map((_, i) => (
              <motion.i key={i} style={{ width: `${[92, 70, 84, 60, 88, 74, 50][i]}%` }} initial={{ scaleX: 0 }} animate={{ scaleX: step > i ? 1 : 0 }} transition={arrive} />
            ))}
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}
