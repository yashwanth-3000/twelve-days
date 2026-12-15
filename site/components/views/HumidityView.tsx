"use client";
import { AnimatePresence, motion } from "motion/react";
import { useEffect, useRef, useState } from "react";
import { retryAfter, SCO_DATA, SignedOut, TD, useDesk, useLoad } from "@/lib/desk";
import { dayName, num, plural, TZ } from "@/lib/format";
import { arrive, snappy } from "@/lib/motion";
import type { Issue } from "@/lib/types";
import { Icon } from "../icons";
import { CountUp, Failed, Skeleton, Table, tabKeys } from "../ui";
import { Fact, PageHead, Panel, Section } from "../desk/Page";

interface ZoneLot { productId: string; name: string; effect: string; maxHumidity: number; quantity: number }
interface Zone {
  name: string; description: string; peakHumidity: number; hoursAtRisk: number; riskFrom?: string; riskTo?: string;
  lotsAtRisk?: ZoneLot[]; issue?: { status: string }; hourly: { hour: string; humidity: number }[];
}
interface Humidity { from: string; to: string; source: string; rule: string; receivedAt?: string; zones: Zone[] }

/** Each zone keeps its own line pattern in the chart and its legend, so the grey lines can be told apart. */
const DASH = ["", "7 4", "2 3", "10 3 2 3", "4 4"];

export default function HumidityView() {
  const { api, flash } = useDesk();
  const [bump, setBump] = useState(0);
  const hum = useLoad(() => api<Humidity>(TD + "/humidity"), [bump]);
  const issues = useLoad(() => api<Issue[]>(SCO_DATA + "/issues").then((all) => all.filter((i) => i.uid.startsWith("HUMIDITY-"))), [bump]);
  const [busy, setBusy] = useState(false);
  const d = hum.data;

  // Ask IRIS for a new forecast, then watch /humidity until it shows a newer receivedAt, and redraw the zones.
  async function refresh() {
    setBusy(true);
    const before = d?.receivedAt;
    try {
      await api(TD + "/humidity/refresh", { method: "POST" });
      flash("Fetching the forecast…");
      let got: Humidity | null = null;
      for (let k = 0; k < 15 && !got; k++) {
        await new Promise((r) => setTimeout(r, 1500));
        const h = await api<Humidity>(TD + "/humidity");
        if (h.receivedAt && h.receivedAt !== before) got = h;
      }
      setBump((n) => n + 1);
      if (got) flash(`Forecast received ${got.receivedAt!.slice(11, 16)} ${TZ}. The zones below are worked out again from it.`);
      else flash("The forecast has not arrived yet. The zones below show the last one; try again in a minute.", true);
    } catch (e: any) {
      const wait = retryAfter(e);
      if (wait) flash(`Fetched a moment ago; try again in ${wait} s.`);
      else if (!(e instanceof SignedOut)) flash("Could not fetch the forecast. " + e.message, true);
    } finally {
      setBusy(false);
    }
  }

  const atRisk = d ? d.zones.filter((z) => z.hoursAtRisk > 0) : [];
  const lots = atRisk.reduce((t, z) => t + (z.lotsAtRisk?.length || 0), 0);
  const both = hum.error && issues.error;
  return (
    <section id="view-humidity" className="view">
      <PageHead kicker="Desk / Humidity" title="Warehouse humidity"
                lead={<>The outdoor forecast for the warehouse in Harrisburg PA turned into humidity per zone, and the lots that would sit above their own limit for 3 hours or more.
                  Weather data by <a href="https://open-meteo.com/" target="_blank" rel="noopener">Open-Meteo.com</a>, CC BY 4.0.</>}
                aside={d && <>
                  <Fact label="Zones at risk">{atRisk.length} <small>of {d.zones.length}</small></Fact>
                  <Fact label="Lots at risk">{num(lots)}</Fact>
                  <Fact label="Peak">{Math.max(...d.zones.map((z) => z.peakHumidity))}%</Fact>
                </>} />
      {both ? (
        <div className="page-failed"><Failed what="the humidity forecast" error={hum.error} onRetry={() => { hum.retry(); issues.retry(); }} /></div>
      ) : (
        <>
          <Section n="01" title="Humidity by zone"
                   note={<span id="hum-source">{d ? <>Forecast {hourName(d.from)} to {hourName(d.to)}, Harrisburg time ({TZ}){d.receivedAt ? <>, received {hourName(d.receivedAt)} {TZ}</> : null}. Source: {d.source}. {d.rule}.</> : " "}</span>}
                   aside={<button id="hum-refresh" onClick={refresh} disabled={busy || !d} aria-busy={busy || undefined}>
                     <motion.span className="spin" animate={busy ? { rotate: 360 } : { rotate: 0 }} transition={busy ? { duration: 0.9, ease: "linear", repeat: Infinity } : { duration: 0 }}>
                       <Icon name="replan" />
                     </motion.span>
                     {busy ? "Fetching the forecast…" : "Fetch the forecast now"}
                   </button>}>
            {hum.error ? <Failed what="the humidity forecast" error={hum.error} onRetry={hum.retry} /> : d ? <Zones d={d} bump={bump} /> : <Skeleton height={420} />}
          </Section>
          <Section n="02" title="Humidity Issues in SCO" note="One SCO Issue per zone at risk, listed straight from SCO's Issue API. Close them on the Decisions page, under Damp zones.">
            {issues.error ? <Failed what="the humidity Issues" error={issues.error} onRetry={issues.retry} /> : !issues.data ? <Skeleton height={120} /> : (
              <Panel className="flush" id="hum-issues" title={`${issues.data.length} Issues`} meta={`${issues.data.filter((i) => i.status !== "closed").length} open`}>
                <Table stack head={["Issue", "Status", "What", "Note"]}
                       rows={issues.data.map((i) => [i.uid, <span key="s" className={"badge" + (i.status === "open" ? " open" : "")}>{i.status}</span>, i.description, i.resolutionNote || ""])}
                       empty="No humidity Issues." />
              </Panel>
            )}
          </Section>
        </>
      )}
    </section>
  );
}

function byProduct(lots: ZoneLot[]) {
  const g: Record<string, { name: string; effect: string; maxHumidity: number; lots: number; units: number }> = {};
  lots.forEach((l) => {
    const x = (g[l.productId] = g[l.productId] || { name: l.name, effect: l.effect, maxHumidity: l.maxHumidity, lots: 0, units: 0 });
    x.lots++; x.units += l.quantity;
  });
  return Object.values(g).sort((a, b) => b.units - a.units);
}

/** "2026-12-13 17:00" as "Sun 13 Dec 17:00" (warehouse local time). */
function hourName(h?: string) {
  return h ? dayName(h) + " " + h.slice(11, 16) : "";
}

function Zones({ d, bump }: { d: Humidity; bump: number }) {
  const [pick, setPick] = useState(() => Math.max(0, d.zones.findIndex((z) => z.hoursAtRisk > 0)));
  const z = d.zones[Math.min(pick, d.zones.length - 1)];
  const groups = byProduct(z.lotsAtRisk || []);
  const [touch, setTouch] = useState(false);
  useEffect(() => { setTouch(window.matchMedia("(hover: none)").matches); }, []);
  return (
    <>
      <div className="zone-pick" role="tablist" aria-label="Zones" id="zones">
        {d.zones.map((x, i) => (
          <motion.button key={x.name} type="button" role="tab" id={"zone-tab-" + i} aria-controls="zone-panel" aria-selected={i === pick}
                         tabIndex={i === pick ? 0 : -1} className="zp" onClick={() => setPick(i)} onKeyDown={(ev) => tabKeys(ev, i, d.zones.length, setPick)}
                         initial={{ opacity: 0, y: 10 }} animate={{ opacity: 1, y: 0 }} transition={{ ...arrive, delay: 0.05 + i * 0.06 }}>
            {i === pick && <motion.span layoutId="zone-mark" className="zp-mark" transition={snappy} />}
            <span className="zp-head">
              <span className="zp-name"><i className={"zone-dot" + (x.hoursAtRisk ? " hot" : "")} />{x.name}</span>
              {x.issue && <span className={"badge" + (x.issue.status === "open" ? " open" : "")}>Issue {x.issue.status}</span>}
            </span>
            <span className="zp-fig"><b><CountUp to={x.peakHumidity} />%</b><span>peak</span></span>
            <span className="meter" aria-hidden="true">
              <motion.i style={{ background: x.hoursAtRisk ? "var(--critical)" : "var(--brand)", originX: 0 }} initial={{ scaleX: 0 }}
                        animate={{ scaleX: x.peakHumidity / 100 }} transition={{ ...arrive, duration: 0.9, delay: 0.2 + i * 0.06 }} />
            </span>
            <span className={"zp-risk" + (x.hoursAtRisk ? " hot" : "")}>{x.hoursAtRisk ? `${num(x.hoursAtRisk)} h above a lot's limit` : "No lot above its limit"}</span>
          </motion.button>
        ))}
      </div>
      <div role="tabpanel" id="zone-panel" aria-labelledby={"zone-tab-" + pick}>
        <Panel className="chart-card" title={<>Hourly humidity <span className="pnl-meta">{z.name}: {z.description}</span></>}
               meta={touch ? "Tap the chart to read every zone at one hour" : "Hover to read every zone at one hour"}>
          <HumidityChart d={d} pick={pick} onPick={setPick} key={bump} />
        </Panel>
        <AnimatePresence mode="wait" initial={false}>
          <motion.div key={z.name} initial={{ opacity: 0, y: 10, filter: "blur(4px)" }} animate={{ opacity: 1, y: 0, filter: "blur(0px)" }}
                      exit={{ opacity: 0, y: -6, filter: "blur(4px)" }} transition={{ ...arrive, duration: 0.35 }}>
            <Panel className="flush" id="zone-lots"
                   title={z.hoursAtRisk ? <>Lots at risk in {z.name} <span className="pnl-meta">{hourName(z.riskFrom)} to {hourName(z.riskTo)} {TZ}</span></> : <>{z.name}</>}
                   meta={z.hoursAtRisk ? `${plural(z.lotsAtRisk?.length || 0, "lot")}, ${plural(groups.length, "product")}` : undefined}>
              {groups.length ? (
                <Table stack head={["Product", { label: "Lots", num: true }, { label: "Units", num: true }, { label: "Limit", num: true }, "Above its limit"]}
                       rows={groups.map((g) => [g.name, num(g.lots), num(g.units), g.maxHumidity + "%", g.effect])} />
              ) : (
                <p className="zone-dry">No lot stored here goes above its own humidity limit in this forecast. {z.name} peaks at {z.peakHumidity}%.</p>
              )}
            </Panel>
          </motion.div>
        </AnimatePresence>
      </div>
    </>
  );
}

function HumidityChart({ d, pick, onPick }: { d: Humidity; pick: number; onPick: (i: number) => void }) {
  const box = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  const [at, setAt] = useState<number | null>(null);
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const ro = new ResizeObserver(() => setWidth(el.clientWidth));
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  const hours = d.zones[0].hourly.map((h) => h.hour);
  // Drawn at the width of its box, phone included, so the risk window is always in view.
  const W = Math.max(280, width), H = W < 560 ? 240 : 300, left = 40, right = 10, bottom = 30, top = 30, narrow = W < 560;
  const x = (i: number) => left + ((W - left - right) * i) / (hours.length - 1);
  const y = (v: number) => top + (H - top - bottom) * (1 - v / 100);
  const z = d.zones[pick];
  const pts = (zz: Zone) => zz.hourly.map((h, i) => x(i).toFixed(1) + "," + y(h.humidity).toFixed(1));
  const linePath = (zz: Zone) => "M" + pts(zz).join(" L");
  const areaPath = (zz: Zone) => linePath(zz) + ` L${x(hours.length - 1).toFixed(1)},${y(0).toFixed(1)} L${x(0).toFixed(1)},${y(0).toFixed(1)} Z`;
  // Where the picked zone is at risk: from the first to the last hour of its risk window.
  const ri = z.riskFrom ? hours.indexOf(z.riskFrom) : -1, rj = z.riskTo ? hours.indexOf(z.riskTo) : -1;
  const limit = z.lotsAtRisk?.length ? Math.min(...z.lotsAtRisk.map((l) => l.maxHumidity)) : null;
  const peakI = z.hourly.reduce((b, h, i) => (h.humidity > z.hourly[b].humidity ? i : b), 0);
  // Midnight lines, labelled while there is room: "Sun 13 Dec", or "Sun 13" on a phone.
  const midnights = hours.map((h, i) => (h.slice(11, 13) === "00" ? i : -1)).filter((i) => i >= 0);
  const labelW = narrow ? 44 : 76;

  // Mouse, pen or a tap: the nearest hour is read out for every zone.
  function read(ev: React.PointerEvent<SVGSVGElement>) {
    const r = ev.currentTarget.getBoundingClientRect();
    const i = Math.round(((ev.clientX - r.left - left) / (W - left - right)) * (hours.length - 1));
    setAt(i < 0 || i >= hours.length ? null : i);
  }

  return (
    <div className="chart" id="hum-chart" ref={box}>
      <div className="legend">
        {d.zones.map((zz, k) => (
          <button key={zz.name} type="button" className={"legend-btn" + (k === pick ? " on" : "")} aria-pressed={k === pick} onClick={() => onPick(k)}>
            <svg width="20" height="10" aria-hidden="true"><line x1="0" x2="20" y1="5" y2="5" strokeWidth={k === pick ? 2.5 : 1.5}
              stroke={k === pick ? "var(--brand)" : "var(--zone-3)"} strokeDasharray={k === pick ? undefined : DASH[k % DASH.length] || undefined} /></svg>
            {zz.name}
          </button>
        ))}
      </div>
      {width > 0 && (
        <div style={{ position: "relative" }}>
          <svg width={W} height={H} role="img" aria-label={`Humidity by zone, ${z.name} picked: peaks at ${z.peakHumidity}% on ${hourName(z.hourly[peakI].hour)} ${TZ}`}
               onPointerMove={(ev) => { if (ev.pointerType === "mouse") read(ev); }} onPointerDown={read}
               onPointerLeave={(ev) => { if (ev.pointerType === "mouse") setAt(null); }} style={{ touchAction: "pan-y" }}>
            <defs>
              <linearGradient id="hum-fill" x1="0" x2="0" y1="0" y2="1">
                <stop offset="0%" stopColor="var(--brand)" stopOpacity={0.22} />
                <stop offset="100%" stopColor="var(--brand)" stopOpacity={0} />
              </linearGradient>
            </defs>
            {[0, 20, 40, 60, 80, 100].map((t) => (
              <g key={t}><line className="gridline" x1={left} x2={W - right} y1={y(t)} y2={y(t)} /><text x={left - 6} y={y(t) + 4} textAnchor="end">{t}%</text></g>
            ))}
            {midnights.map((i) => (
              <g key={hours[i]}>
                <line className="gridline" x1={x(i)} x2={x(i)} y1={top} y2={y(0)} />
                {x(i) + labelW <= W && <text x={x(i) + 3} y={H - bottom + 14}>{narrow ? dayName(hours[i]).split(" ").slice(0, 2).join(" ") : dayName(hours[i])}</text>}
              </g>
            ))}
            {/* The risk window of the picked zone: a red wash that opens out from its first hour. */}
            <AnimatePresence>
              {ri >= 0 && rj >= ri && (
                <motion.rect key={z.name} className="risk-band" x={x(ri)} y={top} height={y(0) - top} initial={{ width: 0, opacity: 0 }}
                             animate={{ width: Math.max(2, x(rj) - x(ri)), opacity: 1 }} exit={{ opacity: 0 }} transition={{ ...arrive, duration: 0.7, delay: 0.3 }} />
              )}
            </AnimatePresence>
            {ri >= 0 && rj >= ri && (
              <text className="risk-t" x={Math.min(x(ri) + 4, W - right - 70)} y={y(0) - 6} pointerEvents="none">at risk {num(z.hoursAtRisk)} h</text>
            )}
            {/* The other zones, thin, each with its own dash pattern (as in the legend). */}
            {d.zones.map((zz, k) => k !== pick && (
              <motion.path key={zz.name} d={linePath(zz)} fill="none" className="hum-other" strokeDasharray={DASH[k % DASH.length] || undefined}
                           initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.6, delay: 0.1 + k * 0.1 }} onClick={() => onPick(k)} />
            ))}
            {/* The picked zone: its area and line morph from zone to zone. */}
            <motion.path className="hum-area" fill="url(#hum-fill)" pointerEvents="none" initial={{ d: areaPath(z), opacity: 0 }} animate={{ d: areaPath(z), opacity: 1 }}
                         transition={{ d: { ...arrive, duration: 0.6 }, opacity: { duration: 0.8, delay: 0.6 } }} />
            <motion.path className="hum-pick" fill="none" pointerEvents="none" initial={{ d: linePath(z), pathLength: 0 }} animate={{ d: linePath(z), pathLength: 1 }}
                         transition={{ d: { ...arrive, duration: 0.6 }, pathLength: { duration: 1.4, ease: [0.22, 1, 0.36, 1] } }} />
            {limit != null && (
              <motion.g key={"lim" + z.name} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ delay: 0.4 }} pointerEvents="none">
                <line className="limit-line" x1={left} x2={W - right} y1={y(limit)} y2={y(limit)} />
                <text className="limit-t" x={W - right - 4} y={y(limit) - 5} textAnchor="end">{narrow ? `lowest limit ${limit}%` : `lowest lot limit here: ${limit}%`}</text>
              </motion.g>
            )}
            {/* The peak: a marker with a ring that spreads out twice. */}
            <motion.g initial={false} animate={{ x: x(peakI), y: y(z.hourly[peakI].humidity) }} transition={{ ...arrive, duration: 0.6 }} pointerEvents="none">
              <motion.circle key={"ring" + z.name} r={5} className="peak-ring" initial={{ scale: 1, opacity: 0.6 }} animate={{ scale: 3.2, opacity: 0 }}
                             transition={{ duration: 1.4, repeat: 1, delay: 1, ease: "easeOut" }} />
              <circle r={4.5} className="peak-dot" />
              <text y={-12} textAnchor={x(peakI) > W - 50 ? "end" : x(peakI) < left + 40 ? "start" : "middle"} className="peak-t">peak {z.peakHumidity}%</text>
            </motion.g>
            {at != null && (
              <g pointerEvents="none">
                <line x1={x(at)} x2={x(at)} y1={top} y2={y(0)} stroke="var(--ink)" strokeOpacity={0.4} />
                {d.zones.map((zz, k) => <circle key={zz.name} cx={x(at)} cy={y(zz.hourly[at].humidity)} r={k === pick ? 4 : 3} fill="#fff" stroke={k === pick ? "var(--brand)" : "var(--zone-3)"} strokeWidth={2} />)}
              </g>
            )}
          </svg>
          <AnimatePresence>
            {at != null && (
              <motion.div className="tooltip chart-tip" style={{ position: "absolute", left: x(at) + 220 <= W ? x(at) + 12 : Math.max(0, x(at) - 220), top: 8 }}
                          initial={{ opacity: 0, y: 4 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0 }} transition={snappy}>
                <b>{hourName(hours[at])} {TZ}</b>
                {d.zones.map((zz, k) => <div key={zz.name} style={{ fontWeight: k === pick ? 600 : 400 }}>{zz.name}: {num(zz.hourly[at].humidity)}%</div>)}
              </motion.div>
            )}
          </AnimatePresence>
        </div>
      )}
    </div>
  );
}
