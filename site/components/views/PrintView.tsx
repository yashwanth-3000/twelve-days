"use client";
import { AnimatePresence, motion, Reorder, useDragControls } from "motion/react";
import { useEffect, useState, type FormEvent } from "react";
import { SignedOut, TD, useDesk } from "@/lib/desk";
import { settle, snappy } from "@/lib/motion";
import { Icon } from "../icons";
import { PageHead, Panel, Section } from "../desk/Page";
import { dayName } from "@/lib/format";

const SECTIONS: [string, string][] = [
  ["scoreboard", "Scoreboard: Christmas orders on the shelf"],
  ["decisions", "Today's decisions"],
  ["humidity", "Damp zones: lots to move or pack first"],
  ["days", "Day sheets: receive, pick, pack"],
];

type Widget = { name: string; title: string; pivot: string; chart: string };

export default function PrintView() {
  const { api, plan, printFrom } = useDesk();
  const [order, setOrder] = useState(SECTIONS.map((s) => s[0]));
  const [on, setOn] = useState<Record<string, boolean>>(() => Object.fromEntries(SECTIONS.map((s) => [s[0], true])));
  // The IRIS BI dashboard's widgets join the list after the plan's parts, unticked.
  const [labels, setLabels] = useState<Record<string, string>>(() => Object.fromEntries(SECTIONS));
  useEffect(() => {
    api<Widget[]>(TD + "/plan/sheet/widgets").then((ws) => {
      const keys = ws.map((w) => "widget:" + w.name);
      setLabels((l) => ({ ...l, ...Object.fromEntries(ws.map((w) => ["widget:" + w.name, "Dashboard: " + w.title])) }));
      setOrder((o) => [...o, ...keys.filter((k) => !o.includes(k))]);
    }).catch(() => {});
  }, [api]);
  const [from, setFrom] = useState(printFrom || "");
  // Kept as typed, so the field can be cleared and retyped; it is checked when the PDF is asked for.
  const [daysText, setDaysText] = useState("3");
  const daysN = Number(daysText);
  const daysOk = Number.isInteger(daysN) && daysN >= 1 && daysN <= 14;
  const days = daysOk ? daysN : 3;
  const [building, setBuilding] = useState(false);
  const [status, setStatus] = useState<{ text: string; url?: string; bad?: boolean } | null>(null);
  useEffect(() => { if (!from) plan().then((p) => setFrom(printFrom || p.asOf)).catch(() => {}); }, [plan, printFrom, from]);

  function move(key: string, by: number) {
    setOrder((o) => {
      const i = o.indexOf(key), j = i + by;
      if (j < 0 || j >= o.length) return o;
      const n = o.slice(); [n[i], n[j]] = [n[j], n[i]]; return n;
    });
  }

  async function submit(ev: FormEvent<HTMLFormElement>) {
    ev.preventDefault();
    if (building) return;
    const sections = order.filter((k) => on[k]);
    if (!sections.length) { setStatus({ text: "Pick at least one part to print.", bad: true }); return; }
    if (!daysOk) {
      setStatus({ text: "Day sheets: enter a whole number from 1 to 14.", bad: true });
      (ev.currentTarget.elements.namedItem("days") as HTMLInputElement | null)?.focus();
      return;
    }
    // Open the tab now, while the click still counts as the reader's, then put the PDF in it.
    const win = window.open("", "_blank");
    const title = `Packing plan for Christmas, from ${dayName(from)}`;
    if (win) win.document.title = title;
    setBuilding(true);
    setStatus({ text: "Building the PDF…" });
    try {
      const blob = await api<Blob>(`${TD}/plan/sheet?sections=${sections.join(",")}&from=${from}&days=${days}`, { blob: true });
      const url = URL.createObjectURL(blob);
      if (win && !win.closed) {
        // The new tab is a page of this site holding the PDF, so the tab carries a readable title
        // instead of the PDF's blob address.
        const doc = win.document;
        doc.title = title;
        doc.body.style.margin = "0";
        const frame = doc.createElement("iframe");
        frame.src = url;
        frame.title = title;
        frame.style.cssText = "border:0;width:100vw;height:100vh;display:block";
        doc.body.replaceChildren(frame);
        setStatus({ text: "Opened in a new tab.", url });
      } else setStatus({ text: "Your browser kept the new tab from opening.", url });
    } catch (e: any) {
      win?.close();
      if (!(e instanceof SignedOut)) setStatus({ text: "Could not build the PDF. " + e.message, bad: true });
    } finally {
      setBuilding(false);
    }
  }

  const picked = order.filter((k) => on[k]);
  return (
    <section id="view-print" className="view">
      <PageHead kicker="Desk / Print" title="Print the plan" lead={<>The plan as a PDF for the warehouse floor. Pick the parts and the IRIS BI dashboard widgets, put them in the order you want, and open it.
                  This follows the InterSystems community idea <a href="https://ideas.intersystems.com/ideas/DPI-I-282" target="_blank" rel="noopener">DPI-I-282</a>: put dashboard widgets in a list and print them.</>} />
      <Section n="01" title="Parts and order" note="Drag a part by its handle, or use the arrows. The preview follows. IRIS BI runs each dashboard widget when the PDF is made.">
        <form id="print-form" onSubmit={submit}>
          <div className="print-grid">
            <Panel className="flush" title="Parts of the plan" meta={`${picked.length} of ${order.length} picked`}>
              <Reorder.Group as="ol" axis="y" values={order} onReorder={setOrder} className="print-sections" id="print-sections">
                {order.map((key, i) => (
                  <Row key={key} id={key} index={i} label={labels[key] || key} name={shortName(key, labels[key] || key)} checked={!!on[key]} first={i === 0} last={i === order.length - 1}
                       onCheck={(v) => setOn((o) => ({ ...o, [key]: v }))} onMove={(by) => move(key, by)} />
                ))}
              </Reorder.Group>
              <div className="print-form-foot">
                <label>First pack day <input name="from" type="date" required value={from} onChange={(e) => setFrom(e.target.value)} /></label>
                <label>Day sheets <input name="days" type="number" inputMode="numeric" min={1} max={14} step={1} value={daysText}
                       aria-invalid={!daysOk || undefined} onChange={(e) => setDaysText(e.target.value)} /></label>
                <span className="grow" />
                <button type="submit" className="primary" disabled={building} aria-busy={building || undefined}><Icon name="print" />{building ? "Building the PDF…" : "Open PDF"}</button>
              </div>
            </Panel>
            <Panel className="flush" title="Preview" meta="A4, portrait">
              <div className="preview-wrap">
                <div className="sheet-preview" aria-hidden="true">
                  <span className="sp-title">Packing plan for Christmas</span>
                  <span className="sp-sub">{from ? "from " + dayName(from) : "\u00a0"}</span>
                  <AnimatePresence initial={false}>
                    {picked.map((k) => (
                      <motion.div key={k} layout className="sp-block" initial={{ opacity: 0, scale: 0.9 }} animate={{ opacity: 1, scale: 1 }} exit={{ opacity: 0, scale: 0.9 }} transition={settle}>
                        <b>{shortName(k, labels[k] || k)}<span>{k === "days" ? `${days} ${days === 1 ? "day" : "days"}` : ""}</span></b>
                        {Array.from({ length: k === "days" ? 3 : 2 }).map((_, j) => <i key={j} style={{ width: `${[90, 64, 78][j]}%` }} />)}
                      </motion.div>
                    ))}
                  </AnimatePresence>
                  {!picked.length && <span className="sp-empty">Pick a part to print</span>}
                </div>
              </div>
            </Panel>
          </div>
          <AnimatePresence mode="wait">
            {status && (
              <motion.p key={status.text + (status.url || "")} id="print-status" className={status.bad ? "error small" : "muted small"} role={status.bad ? "alert" : "status"}
                        initial={{ opacity: 0, y: 4 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0 }} transition={snappy}>
                {status.text}{status.url && <> <a href={status.url} download={`packing-plan-${from}.pdf`}>Download the PDF</a></>}
              </motion.p>
            )}
          </AnimatePresence>
        </form>
      </Section>
    </section>
  );
}

/** A part's short name: "Scoreboard", or a dashboard widget's title. */
function shortName(key: string, label: string) {
  return key.startsWith("widget:") ? label.slice("Dashboard: ".length).split(/[:(]/)[0].trim() : label.split(":")[0];
}

function Row({ id, index, label, name, checked, first, last, onCheck, onMove }: {
  id: string; index: number; label: string; name: string; checked: boolean; first: boolean; last: boolean; onCheck: (v: boolean) => void; onMove: (by: number) => void;
}) {
  const drag = useDragControls();
  return (
    <Reorder.Item value={id} data-s={id} dragListener={false} dragControls={drag} transition={settle} tabIndex={-1}
                  whileDrag={{ scale: 1.01, boxShadow: "0 12px 28px rgba(0,0,0,0.12)", backgroundColor: "#ffffff", zIndex: 2 }} style={{ position: "relative" }}>
      <span className="ord">{String(index + 1).padStart(2, "0")}</span>
      <span className="grip" onPointerDown={(e) => drag.start(e)} aria-hidden="true">
        <svg viewBox="0 0 8 14" width="8" height="14"><g fill="currentColor"><circle cx="2" cy="2" r="1.2" /><circle cx="6" cy="2" r="1.2" /><circle cx="2" cy="7" r="1.2" /><circle cx="6" cy="7" r="1.2" /><circle cx="2" cy="12" r="1.2" /><circle cx="6" cy="12" r="1.2" /></g></svg>
      </span>
      <label><input type="checkbox" checked={checked} onChange={(e) => onCheck(e.target.checked)} /> {label}</label>
      <button type="button" aria-label={`Move ${name} up`} disabled={first} onClick={() => onMove(-1)}><Icon name="arrowUp" /></button>
      <button type="button" aria-label={`Move ${name} down`} disabled={last} onClick={() => onMove(1)}><Icon name="arrowDown" /></button>
    </Reorder.Item>
  );
}
