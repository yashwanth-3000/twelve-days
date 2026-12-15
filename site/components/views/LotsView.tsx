"use client";
import { AnimatePresence, motion } from "motion/react";
import { useEffect, useState, type FormEvent } from "react";
import { ApiError, SCO_DATA, SignedOut, TD, useDesk, useLoad } from "@/lib/desk";
import { dayYear, MIDDOT, num, plural } from "@/lib/format";
import { arrive, settle, snappy } from "@/lib/motion";
import { Failed, Table } from "../ui";
import { Fact, PageHead, Panel, Section } from "../desk/Page";

interface Lot { lotNumber: string; quantity: number; expires: string; daysLeft: number }
interface Answer {
  name?: string; rule?: string; error?: string; lot?: Lot; shippableLots?: number; shippableQuantity?: number;
  pick?: { requested: number; picked: number; short: number; lots: { lotNumber: string; take: number; expires: string }[] };
  skipped?: (Lot & { reason: string })[];
}

export default function LotsView() {
  const { api, plan } = useDesk();
  const products = useLoad(() => api<{ uid: string; name: string; type: string }[]>(SCO_DATA + "/products")
    .then((all) => all.filter((x) => x.type === "Part").sort((a, b) => (a.uid < b.uid ? -1 : 1))));
  const [shipDate, setShipDate] = useState("");
  const [answer, setAnswer] = useState<{ key: number; d: Answer } | null>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  useEffect(() => { plan().then((p) => setShipDate((s) => s || p.asOf)).catch(() => {}); }, [plan]);

  async function submit(ev: FormEvent<HTMLFormElement>) {
    ev.preventDefault();
    const f = ev.currentTarget, v = (n: string) => (f.elements.namedItem(n) as HTMLInputElement).value;
    const qs = "?shipDate=" + encodeURIComponent(v("shipDate")) + "&minDays=" + encodeURIComponent(v("minDays")) + (v("quantity") ? "&quantity=" + encodeURIComponent(v("quantity")) : "");
    setBusy(true);
    setError("");
    try {
      const r = await api<{ status: number; body: Answer }>(TD + "/lots/next/" + encodeURIComponent(v("item")) + qs, { allowError: true });
      // A 404 with a reason ("no shippable lot") is an answer; a server error is not, and is shown as one.
      if (r.status >= 500 || (r.status >= 400 && !r.body?.error)) throw new ApiError(`The server could not answer just now (error ${r.status}).`, r.status, r.body);
      setAnswer({ key: Date.now(), d: r.body });
    } catch (e: any) {
      if (!(e instanceof SignedOut)) { setError(e.message); setAnswer(null); }
    } finally {
      setBusy(false);
    }
  }

  return (
    <section id="view-lots" className="view">
      <PageHead kicker="Desk / Lots" title="Next lot to ship"
                lead="Which in-stock lot of an item ships next, first expiring first out, and why each lot that expires sooner was skipped."
                aside={<><Fact label="Rule">FEFO</Fact><Fact label="Shelf life left">&gt; 21 <small>days</small></Fact></>} />
      <Section n="01" title="Ask" note="Pick an item and the day it ships. Leave the quantity empty for the single next lot.">
        <Panel title="Lot query" meta={<>GET <code>/api/twelvedays/v1/lots/next/&#123;item&#125;</code></>}>
          <form id="lot-form" className="form-row" onSubmit={submit}>
            <label>Item
              <select name="item" required defaultValue="PART008" key={products.data ? "ready" : "loading"} disabled={!products.data}>
                {products.data ? products.data.map((x) => <option key={x.uid} value={x.uid}>{x.uid} {MIDDOT} {x.name}</option>)
                  : <option value="">{products.error ? "Items could not be loaded" : "Loading items from SCO…"}</option>}
              </select>
            </label>
            <label>Ship date <input name="shipDate" type="date" required value={shipDate} onChange={(e) => setShipDate(e.target.value)} /></label>
            <label>Min days left <input name="minDays" type="number" min={0} max={999} defaultValue={21} required /></label>
            <label>Quantity <input name="quantity" type="number" min={0} placeholder="any" /></label>
            <button type="submit" className="primary" disabled={busy || !products.data} aria-busy={busy || undefined}>{busy ? "Finding\u2026" : "Find lot"}</button>
          </form>
        </Panel>
        <Failed what="the items" error={products.error} onRetry={products.retry} />
        {error && <p className="error" role="alert">Could not find a lot. {error}</p>}
      </Section>
      <div id="lot-result">
        <AnimatePresence mode="wait">
          {answer && <Result key={answer.key} d={answer.d} />}
        </AnimatePresence>
      </div>
    </section>
  );
}

/** The API's rule with its ISO date read out: "ships only if it expires after Fri 1 Jan 2027". */
const ruleText = (r?: string) => (r || "").replace(/\d{4}-\d{2}-\d{2}/g, (m) => dayYear(m));

function Result({ d }: { d: Answer }) {
  // The shelf: lots in expiry order. The ones that expire too soon fall back and are struck out; the one that
  // ships lifts out of the row.
  const shelf = [...(d.skipped || []).map((s) => ({ ...s, ships: false })), ...(d.lot ? [{ ...d.lot, ships: true, reason: "" }] : [])];
  return (
    <motion.div initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: -8 }} transition={settle}>
      <Section n="02" title="Answer" note={d.name ? `${d.name}: ${ruleText(d.rule)}` : ruleText(d.rule)}>
        {shelf.length > 0 && (
          <div className="lot-shelf" aria-hidden="true">
            {shelf.map((l, i) => (
              <motion.div key={l.lotNumber} className={"lot-chip" + (l.ships ? " ships" : " skipped")}
                          initial={{ opacity: 0, y: 10 }} animate={l.ships ? { opacity: 1, y: -6 } : { opacity: 0.55, y: 0 }}
                          transition={{ ...snappy, delay: 0.1 + i * 0.08 }}>
                <b>{l.lotNumber.split("-").slice(-2).join("-")}</b>
                <span>{dayYear(l.expires)}</span>
                {!l.ships && <motion.i className="strike" initial={{ scaleX: 0 }} animate={{ scaleX: 1 }} transition={{ ...arrive, delay: 0.35 + i * 0.08 }} />}
              </motion.div>
            ))}
          </div>
        )}
        <div className="lot-answer lot-pick">
          {d.lot ? (
            <>
              <div>
                <p className="rule">Ship lot</p>
                <p className="big">{d.lot.lotNumber}</p>
                <p className="rule">Expires {dayYear(d.lot.expires)}, {plural(d.lot.daysLeft, "day")} after the ship date</p>
              </div>
              <div className="facts">
                <Fact label="Units in lot">{num(d.lot.quantity)}</Fact>
                <Fact label="Lots that can ship">{num(d.shippableLots)}</Fact>
                <Fact label="Units that can ship">{num(d.shippableQuantity)}</Fact>
              </div>
            </>
          ) : (
            <div>
              <p className="rule">{d.error === "unknown item" ? "Unknown item" : "No lot can ship"}</p>
              <p className="big big-text">{d.error === "unknown item" ? "SCO has no part with this code." : `Every lot ${d.name ? "of " + d.name + " " : ""}expires too soon for this rule.`}</p>
              {d.rule && <p className="rule">Rule: {ruleText(d.rule)}.</p>}
            </div>
          )}
        </div>
        {d.pick && d.pick.requested > 0 && (
          <Panel className="flush" title={<>For {num(d.pick.requested)} units, pick {num(d.pick.picked)}{d.pick.short > 0 && <>, <span className="bad">{num(d.pick.short)} short</span>: no other lot can ship by this rule</>}</>}>
            <Table head={["Lot", { label: "Take", num: true }, "Expires"]} rows={d.pick.lots.map((l) => [l.lotNumber, num(l.take), dayYear(l.expires)])} />
          </Panel>
        )}
        {d.skipped && d.skipped.length > 0 && (
          <Panel className="flush" title={d.lot ? "Skipped because they expire sooner" : "Lots in stock, none can ship"} meta={plural(d.skipped.length, "lot")}>
            <Table stack head={["Lot", { label: "Units", num: true }, "Expires", { label: "Days left", num: true }, "Why"]}
                   rows={d.skipped.map((s) => [s.lotNumber, num(s.quantity), dayYear(s.expires), num(s.daysLeft), s.reason.charAt(0).toUpperCase() + s.reason.slice(1)])} />
          </Panel>
        )}
      </Section>
    </motion.div>
  );
}
