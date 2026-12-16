"use client";
import { AnimatePresence, motion } from "motion/react";
import { useEffect, useState } from "react";
import { SignedOut, TD, useDesk, useLoad } from "@/lib/desk";
import { dayName, num, plural, shortId } from "@/lib/format";
import { arrive } from "@/lib/motion";
import type { UblMessage, UblMoved } from "@/lib/types";
import { Failed, Skeleton, Table } from "../ui";
import { Fact, PageHead, Panel, Section } from "../desk/Page";

const STATUS: Record<string, string> = { sent: "sent", queued: "sending", applied: "applied", accepted: "nothing to change", rejected: "rejected" };
const FIELD: Record<string, string> = { estimatedTimeOfArrival: "arrives", quantityShipped: "quantity", "*": "created" };

/** "2026-12-16T09:00:00Z" as "Wed 16 Dec"; a quantity or anything else as it is. */
const valueOf = (v: string) => (/^\d{4}-\d{2}-\d{2}/.test(v) ? dayName(v) : v || "–");

/** The XML of a stored notice (GET /ubl/{id}) or of one built for an order (GET /ubl/despatch-advice/{order}), shown as text. */
function Xml({ path }: { path: string }) {
  const { api } = useDesk();
  const [xml, setXml] = useState<string | null>(null);
  const [error, setError] = useState("");
  useEffect(() => {
    let live = true;
    api<string>(path, { text: true }).then((t) => { if (live) setXml(t); }, (e) => { if (live && !(e instanceof SignedOut)) setError(e.message); });
    return () => { live = false; };
  }, [api, path]);
  if (error) return <p className="error small">{error}</p>;
  return xml == null ? <Skeleton height={120} /> : <pre>{xml}</pre>;
}

/** A row's "XML" toggle: the document opens under the table, one at a time. */
function useViewer() {
  const [open, setOpen] = useState<{ path: string; title: string } | null>(null);
  const button = (path: string, title: string) => (
    <button key="x" type="button" className="link-btn" aria-pressed={open?.path === path} onClick={() => setOpen(open?.path === path ? null : { path, title })}>XML</button>
  );
  const view = open && (
    <details className="json" open>
      <summary>{open.title}</summary>
      <Xml path={open.path} />
    </details>
  );
  return { button, view, show: setOpen };
}

export default function NoticesView() {
  const { api, flash } = useDesk();
  const [bump, setBump] = useState(0);
  const { data, error, retry } = useLoad(() => api<UblMessage[]>(TD + "/ubl"), [bump]);
  const all = data || [];
  const inbound = all.filter((m) => m.direction === "in");
  const outbound = all.filter((m) => m.direction === "out");
  // While the plan's notices are still being sent, look again every few seconds.
  const sending = outbound.some((m) => m.status === "queued");
  useEffect(() => {
    if (!sending) return;
    const t = setTimeout(() => setBump((n) => n + 1), 3000);
    return () => clearTimeout(t);
  }, [sending, data]);

  const [busy, setBusy] = useState(false);
  const [last, setLast] = useState<UblMessage | null>(null);
  async function sendSample() {
    setBusy(true);
    try {
      const xml = await api<string>(TD + "/ubl/sample", { text: true });
      flash("Sending the supplier's ship notice through SCO's production; the plan is made again…");
      const r = await api<{ status: number; body: UblMessage & { moved?: UblMoved } }>(TD + "/ubl", { method: "POST", xml, allowError: true });
      if (r.status === 429) { flash(`A ship notice was applied a moment ago; try again in ${Number((r.body as any)?.retryAfter) || 20} s.`); return; }
      if (r.status >= 400 && !r.body?.status) { flash("The notice was not taken. " + ((r.body as any)?.error || `Error ${r.status}.`), true); return; }
      setLast({ ...r.body, direction: "in" } as UblMessage);
      flash(r.body.status === "rejected" ? "Rejected: " + r.body.note : r.body.note, r.body.status === "rejected");
      setBump((n) => n + 1);
    } catch (e: any) {
      if (!(e instanceof SignedOut)) flash("Sending the notice failed. " + e.message, true);
    } finally {
      setBusy(false);
    }
  }
  async function undo(m: UblMessage) {
    setBusy(true);
    try {
      const r = await api<{ restored: number; message: string }>(`${TD}/ubl/${m.id}/undo`, { method: "POST" });
      flash(`${plural(r.restored, "change")} put back in SCO. ${r.message}`);
      if (last?.id === m.id) setLast(null);
      setBump((n) => n + 1);
    } catch (e: any) {
      if (!(e instanceof SignedOut)) flash("Undo failed. " + e.message, true);
    } finally {
      setBusy(false);
    }
  }

  const inView = useViewer(), outView = useViewer();
  // The plan's day sheet links here as /notices#order={uid}: that order's notice opens, built from the plan as it stands.
  const [order, setOrder] = useState<string | null>(null);
  useEffect(() => {
    const read = () => {
      const m = /order=([\w-]+)/.exec(window.location.hash);
      setOrder(m ? m[1] : null);
      // Bring it into view once the page has laid out.
      if (m) setTimeout(() => document.getElementById("order-notice")?.scrollIntoView({ behavior: "smooth", block: "start" }), 400);
    };
    read();
    window.addEventListener("hashchange", read);
    return () => window.removeEventListener("hashchange", read);
  }, []);
  const [limit, setLimit] = useState(25);
  const shown = outbound.slice(0, limit);
  const latest = last && all.find((m) => m.id === last.id) ? { ...last, ...all.find((m) => m.id === last.id)! } : last;

  return (
    <section id="view-notices" className="view">
      <PageHead kicker="Desk / Shipping notices" title="Shipping notices"
                lead="Advance ship notices as OASIS UBL 2.1 DespatchAdvice documents, through SCO's production. Each store gets one for every order the plan despatches on its first day, with the lots in it and when it is on the shelf. Suppliers send theirs, and each one changes SCO's supply shipment and moves the plan."
                aside={data && <>
                  <Fact label="Sent to stores">{num(outbound.length)}</Fact>
                  <Fact label="From suppliers">{num(inbound.length)}</Fact>
                  <Fact label="Rejected">{num(inbound.filter((m) => m.status === "rejected").length)}</Fact>
                </>} />
      {error && !data ? <div className="page-failed"><Failed what="the shipping notices" error={error} onRetry={retry} /></div> : (
        <>
          <Section n="01" title="From suppliers"
                   note={<>A supplier&apos;s DespatchAdvice names its purchase order, the shipment, when it arrives and the order lines on it. Dropped in the production&apos;s in folder or posted to <code>POST /api/twelvedays/v1/ubl</code>, it creates or updates the shipment in SCO and the plan is made again. A notice that does not match SCO is rejected with the reason. Undo puts SCO back.</>}>
            <Panel title="Try it" meta="made up for this project, for a real open purchase order">
              <p>Ribbon &amp; Box Packaging says its shipment <span className="mono">190f9f52</span>, due Thu 10 Dec, left on Mon 14 Dec and arrives Wed 16 Dec, with the peppermint bark still open on the order.</p>
              <p><button type="button" className="primary" onClick={sendSample} disabled={busy} aria-busy={busy || undefined}>{busy ? "Working…" : "Send the sample supplier notice"}</button></p>
              <AnimatePresence>
                {latest && latest.direction === "in" && (
                  <motion.div key={latest.id} initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0 }} transition={arrive}>
                    <Moved m={latest} />
                    {latest.canUndo !== false && latest.status === "applied" && !latest.undoneAt && (
                      <p><button type="button" onClick={() => undo(latest)} disabled={busy}>Undo this notice</button></p>
                    )}
                  </motion.div>
                )}
              </AnimatePresence>
            </Panel>
            {!data ? <Skeleton height={120} /> : (
              <Panel className="flush" id="notices-in" title={`${plural(inbound.length, "notice")} received`} meta="newest first">
                <Table stack head={["Received", "Supplier", "Purchase order", "Shipment", "Status", "What it did", ""]}
                       rowKey={(i) => String(inbound[i].id)}
                       rows={inbound.map((m) => [
                         when(m.createdAt), m.party || "–", <span key="o" className="mono">{m.orderId ? shortId(m.orderId) : "–"}</span>,
                         <span key="s" className="mono">{m.shipmentId ? shortId(m.shipmentId) : "–"}</span>,
                         <span key="t" className={"badge" + (m.status === "rejected" ? " late" : m.status === "applied" ? " open" : "")}>{m.undoneAt ? "undone" : STATUS[m.status] || m.status}</span>,
                         <span key="n" className="small">{m.note}</span>,
                         <span key="a">{inView.button(`${TD}/ubl/${m.id}`, `${m.docId || "Notice " + m.id} as received`)}{m.canUndo && <> · <button type="button" className="link-btn" onClick={() => undo(m)} disabled={busy}>Undo</button></>}</span>,
                       ])}
                       empty="No supplier notice yet. Send the sample above, or drop a DespatchAdvice in the production's in folder." />
                {inView.view}
              </Panel>
            )}
          </Section>
          <Section n="02" title="To stores"
                   note="After every plan, each order it despatches on its first day goes to the store as a DespatchAdvice: the warehouse, the store, the SCO sales order, each line with its baskets and the lots their parts are picked from (lot number and expiry), the despatch day and the day on the shelf. A notice that has not changed is not sent again.">
            {order && (
              <Panel id="order-notice" title={`Ship notice for order ${shortId(order)}`} meta="built from the plan as it stands">
                <details className="json" open>
                  <summary>DespatchAdvice</summary>
                  <Xml path={`${TD}/ubl/despatch-advice/${order}`} />
                </details>
              </Panel>
            )}
            {!data ? <Skeleton height={160} /> : (
              <Panel className="flush" id="notices-out" title={`${plural(outbound.length, "notice")} sent`} meta={`${num(shown.length)} of ${num(outbound.length)} shown`}>
                <Table stack head={["Sent", "Notice", "Store", "Order", "Status", "Plan", ""]}
                       rowKey={(i) => String(shown[i].id)}
                       rows={shown.map((m) => [
                         when(m.createdAt), <span key="d" className="mono">{m.docId}</span>, m.party,
                         <span key="o" className="mono">{shortId(m.orderId)}</span>,
                         <span key="t" className={"badge" + (m.status === "sent" ? " open" : "")}>{STATUS[m.status] || m.status}</span>,
                         <span key="n" className="small">{planNote(m.note)}</span>,
                         outView.button(`${TD}/ubl/${m.id}`, `${m.docId} as sent`),
                       ])}
                       empty="None sent yet: the plan sends them after it is made (press Re-plan)." />
                {outView.view}
                {outbound.length > limit && (
                  <p className="more"><button type="button" onClick={() => setLimit((l) => l + 50)}>Show {num(Math.min(50, outbound.length - limit))} more of {num(outbound.length - limit)}</button></p>
                )}
              </Panel>
            )}
          </Section>
        </>
      )}
    </section>
  );
}

/** "Despatched 2026-12-11, on the shelf 2026-12-15" as "Despatched Fri 11 Dec, on the shelf Tue 15 Dec". */
function planNote(note: string) {
  return note.replace(/\d{4}-\d{2}-\d{2}/g, (d) => dayName(d));
}

function when(at: string | null) {
  if (!at) return "–";
  const t = new Date(at);
  return t.toLocaleString("en-GB", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
}

/** What a supplier's notice did: its note, the changes in SCO and the orders that moved in the plan. */
function Moved({ m }: { m: UblMessage }) {
  const mv = m.moved;
  const parts = mv ? Array.from(new Set([mv.packedFrom.before, mv.packedFrom.after].flatMap((by) => Object.values(by).flatMap((x) => Object.keys(x))))).sort() : [];
  return (
    <div className="dec-outcome">
      <p><b>{m.status === "rejected" ? "Rejected." : m.status === "applied" ? "Applied in SCO." : "Nothing to change."}</b> {m.note}</p>
      {mv && mv.changes.length > 0 && (
        <Table head={["In SCO", "Field", "Before", "After"]}
               rows={mv.changes.map((c) => [c.objectType === "SupplyShipment" ? "Shipment " + shortId(c.objectId) : "Shipment " + shortId(c.objectId) + ", line " + c.objectId.split("-").pop(),
                 FIELD[c.field] || c.field, c.field === "*" ? "–" : valueOf(c.before), c.field === "*" ? "new" : valueOf(c.after)])} />
      )}
      {mv && parts.length > 0 && (
        <Table head={["Part", "The plan packed from this delivery", "Now"]}
               rows={parts.map((part) => [part, span(mv.packedFrom.before, part), span(mv.packedFrom.after, part)])} />
      )}
      {mv && mv.orders.length > 0 && (
        <Table head={["Order", "Customer", "Pack", "On the shelf"]}
               rows={mv.orders.map((o) => [<span key="o" className="mono">{shortId(o.salesOrderId)}</span>, o.customer,
                 <><s>{dayName(o.packBefore)}</s> {dayName(o.packAfter)}</>, <><s>{dayName(o.shelfBefore)}</s> {dayName(o.shelfAfter)}</>])} />
      )}
    </div>
  );
}

/** The days the plan packs a part from the delivery: "Fri 11 Dec to Sun 20 Dec, 134 units", or "not at all". */
function span(byDay: Record<string, Record<string, number>>, part: string) {
  const days = Object.keys(byDay).filter((d) => byDay[d][part]).sort();
  if (!days.length) return "not at all";
  const units = days.reduce((t, d) => t + byDay[d][part], 0);
  return (days.length === 1 ? dayName(days[0]) : `${dayName(days[0])} to ${dayName(days[days.length - 1])}`) + `, ${num(units)} units`;
}
