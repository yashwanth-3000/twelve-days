"use client";
import { AnimatePresence, LayoutGroup, motion } from "motion/react";
import { useEffect, useId, useState, type FormEvent } from "react";
import { SCO_DATA, SignedOut, TD, useDesk, useLoad } from "@/lib/desk";
import { MIDDOT, dayName, parseDay, usd } from "@/lib/format";
import { arrive, settle, snappy } from "@/lib/motion";
import type { DecisionChange, DecisionOption, Issue, Plan, PlanDecision } from "@/lib/types";
import { Icon } from "../icons";
import { Failed, Skeleton, Table } from "../ui";
import { Fact, PageHead, Section } from "../desk/Page";

/** SCO keeps a closing note of up to 512 characters; the API takes 500, so the reader is told before sending. */
const NOTE_MAX = 500;

/** How many days earlier the plan packs the "pack early" orders, read from the plan: "1 to 3 days". */
function earlyText(p: Plan | null): string {
  const moves = (p?.orders || []).filter((o) => o.decidedPackDay && o.decidedPackDay < o.packDay)
    .map((o) => Math.round((parseDay(o.packDay).getTime() - parseDay(o.decidedPackDay!).getTime()) / 864e5));
  if (!moves.length) return "a few days";
  const lo = Math.min(...moves), hi = Math.max(...moves);
  return lo === hi ? `${lo} ${lo === 1 ? "day" : "days"}` : `${lo} to ${hi} days`;
}

function groups(p: Plan | null): [string, string, string][] {
  return [
    ["PLAN-EARLY-", "Pack early", `Orders whose requested ship day is too late for the trip to the store. Packing them ${earlyText(p)} earlier gets them on the shelf by Christmas Eve.`],
    ["PLAN-REPROMISE-", "Re-promise", "Customers whose orders are promised after Christmas but that the plan gets there in time. One Issue per customer; a new promise moves each order's committed delivery date in SCO."],
    ["PLAN-CHASE-", "Chase", "Inbound deliveries that Christmas baskets wait for and that would be too late if the supplier ran as late as it ever has."],
    ["HUMIDITY-", "Damp zones", "Warehouse zones where the forecast keeps stored lots above their own humidity limit for 3 hours or more. One Issue per zone: move those lots or pack them first."],
  ];
}

const EMPTY: Record<string, string> = {
  "PLAN-CHASE-": "None today: every delivery a Christmas basket waits for arrives in time, even at its supplier's worst.",
  "HUMIDITY-": "None today: no zone keeps a lot above its humidity limit in the current forecast.",
};

export default function DecisionsView() {
  const { api, plan } = useDesk();
  const [bump, setBump] = useState(0);
  // Plan decisions with SCO's analysis of each (GET /decisions); humidity alerts straight from SCO's Issues.
  const { data, error, retry } = useLoad(async () => {
    const [decisions, issues] = await Promise.all([api<PlanDecision[]>(TD + "/decisions"), api<Issue[]>(SCO_DATA + "/issues")]);
    return [...decisions, ...issues.filter((i) => i.uid.startsWith("HUMIDITY-"))] as (Issue | PlanDecision)[];
  }, [bump]);
  const [p, setP] = useState<Plan | null>(null);
  useEffect(() => { plan().then(setP).catch(() => {}); }, [plan, bump]);
  const mine = data || [];
  // While SCO is still pricing a decision or carrying out an answer, look again every few seconds.
  const working = mine.some((i) => "analysis" in i && i.status !== "closed" && !(i.status === "workflow" && i.analysis?.status === "workflow"));
  useEffect(() => {
    if (!working) return;
    const t = setTimeout(() => setBump((n) => n + 1), 3000);
    return () => clearTimeout(t);
  }, [working, data]);
  const openAll = mine.filter((i) => i.status !== "closed").length;
  return (
    <section id="view-decisions" className="view">
      <PageHead kicker="Desk / Decisions" title="Today's decisions"
                lead="Each decision is an Issue in SCO. SCO's issue analysis prices how it can end and waits for your answer, as a workflow task (also in the Management Portal's Workflow inbox). Record what happened: SCO writes the new dates to its orders or shipments, closes the decision with your note, and the plan is made again. Undo puts the dates back."
                aside={data && <>
                  <Fact label="Open">{openAll}</Fact>
                  <Fact label="Done">{mine.length - openAll}</Fact>
                  <Fact label="In SCO">{mine.length} <small>Issues</small></Fact>
                </>} />
      {error && <div className="page-failed"><Failed what="the decisions" error={error} onRetry={retry} /></div>}
      <div id="decisions">
        {!data && !error && <Skeleton height={320} />}
        {data && groups(p).map(([prefix, title, text], gi) => {
          const list = mine.filter((i) => i.uid.startsWith(prefix))
            .sort((a, b) => (a.status === "closed" ? 1 : 0) - (b.status === "closed" ? 1 : 0) || a.urgency - b.urgency);
          const open = list.filter((i) => i.status !== "closed").length, done = list.length - open;
          return (
            <Section key={prefix} id={"dec-" + prefix.toLowerCase().replace(/-$/, "")} n={String(gi + 1).padStart(2, "0")} title={title} note={text}
                     aside={list.length > 0 && (
                       <span className="dec-progress">
                         <span className="track"><motion.i initial={{ scaleX: 0 }} animate={{ scaleX: done / list.length }} transition={settle} /></span>
                         <motion.span key={open} initial={{ opacity: 0, y: -4 }} animate={{ opacity: 1, y: 0 }} transition={snappy}>{done} of {list.length} done</motion.span>
                       </span>
                     )}>
              <div className="decision-group dec-list-panel">
                {!list.length && <p className="dec-empty">{EMPTY[prefix] || "None today."}</p>}
                <LayoutGroup id={prefix}>
                  {list.map((i, k) => "analysis" in i
                    ? <Answerable key={i.uid} d={i} index={k} onChanged={() => setBump((n) => n + 1)} />
                    : <Decision key={i.uid} issue={i} index={k} onClosed={() => setBump((n) => n + 1)} />)}
                </LayoutGroup>
              </div>
            </Section>
          );
        })}
      </div>
    </section>
  );
}

function Decision({ issue: i, index, onClosed }: { issue: Issue; index: number; onClosed: () => void }) {
  const { api, flash } = useDesk();
  const [busy, setBusy] = useState(false);
  const [justDone, setJustDone] = useState(false);
  const [note, setNote] = useState("");
  const [failed, setFailed] = useState("");
  const closed = i.status === "closed" || justDone;
  const noteId = "note-" + i.uid;

  async function submit(ev: FormEvent<HTMLFormElement>) {
    ev.preventDefault();
    const comment = note.trim().slice(0, NOTE_MAX);
    setBusy(true);
    setFailed("");
    try {
      // The API answers 200 only once SCO shows the Issue closed; anything else is shown and the row stays open.
      await api(TD + "/decisions/" + encodeURIComponent(i.uid) + "/close", { method: "POST", body: { comment: comment || "Done" } });
      setJustDone(true);
      flash("Closed in SCO. Re-planning keeps it closed.");
      // Let the tick land before the row moves down among the done ones.
      setTimeout(onClosed, 700);
    } catch (e: any) {
      if (!(e instanceof SignedOut)) setFailed("SCO did not close it. " + e.message);
      setBusy(false);
    }
  }

  return (
    <motion.div layout="position" className={"card decision" + (closed ? " closed" : "")} aria-busy={busy && !justDone ? true : undefined}
                initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ ...settle, delay: Math.min(index, 10) * 0.03 }}>
      <span className="state">
        <AnimatePresence mode="popLayout" initial={false}>
          {closed ? (
            <motion.span key="done" className="done-mark" initial={{ scale: 0.4, opacity: 0 }} animate={{ scale: 1, opacity: 1 }} transition={{ type: "spring", bounce: 0.5, duration: 0.5 }}>
              <Icon name="check" />
            </motion.span>
          ) : (
            <motion.span key="open" className="open-ring" exit={{ scale: 0.4, opacity: 0 }} title={i.status} />
          )}
        </AnimatePresence>
      </span>
      <p>{i.description}</p>
      <span className="meta">
        {i.impactedObjectType} {i.impactedObjectId} {MIDDOT} urgency {i.urgency}
        {i.status === "closed" && i.resolutionNote ? ` ${MIDDOT} note: ${i.resolutionNote}` : ""}
      </span>
      <AnimatePresence initial={false} mode="popLayout">
        {closed ? (
          <motion.span key="d" className="done-note" initial={{ opacity: 0 }} animate={{ opacity: 1 }}>Closed in SCO</motion.span>
        ) : (
          <motion.form key="f" data-uid={i.uid} onSubmit={submit} exit={{ opacity: 0, x: 12 }} transition={settle}>
            <span className="note-field">
              <input id={noteId} name="note" placeholder="Note for SCO (optional)" aria-label="Note for SCO" maxLength={NOTE_MAX}
                     value={note} onChange={(e) => setNote(e.target.value)} aria-describedby={noteId + "-n"} />
              <span id={noteId + "-n"} className={"note-count" + (note.length >= NOTE_MAX - 50 ? " near" : "")}>
                {note.length ? `${note.length} of ${NOTE_MAX}` : ""}
              </span>
            </span>
            <button type="submit" disabled={busy}>{busy ? "Closing…" : "Mark done"}</button>
            {failed && <p className="error small dec-error" role="alert">{failed}</p>}
          </motion.form>
        )}
      </AnimatePresence>
    </motion.div>
  );
}

const FIELD: Record<string, string> = { requestedShipDate: "ship date", committedDeliveryDate: "promised delivery",
  estimatedTimeOfArrival: "arrival", requestedDeliveryDate: "delivery date" };
const OBJECT: Record<string, string> = { SalesOrder: "Order", SupplyShipment: "Shipment", PurchaseOrder: "Purchase order" };
const dateOf = (v: string) => (v && v !== "None" ? dayName(v.slice(0, 10)) : "–");

/** What an option leaves off the shelf, and how long there is to act. */
function figures(o: DecisionOption, uid: string): string {
  const promise = uid.startsWith("PLAN-REPROMISE-");
  const left = o.costImpact > 0.5 ? usd(o.costImpact) + (promise ? " still promised after Christmas" : " of Christmas orders miss Christmas") : "nothing misses Christmas";
  const time = o.timeImpact > 0 ? o.timeImpact + (o.timeImpact === 1 ? " day" : " days") + " to act" : "act today";
  return left + " " + MIDDOT + " " + time;
}

/** A plan decision: SCO's analysis, its priced options and Sam's answer. */
function Answerable({ d, index, onChanged }: { d: PlanDecision; index: number; onChanged: () => void }) {
  const { api, flash } = useDesk();
  const a = d.analysis;
  const closed = d.status === "closed";
  const waiting = d.status === "workflow" && a?.status === "workflow";
  const recommended = a?.options.find((o) => o.recommended)?.optionNumber || a?.options[0]?.optionNumber || "";
  const [pick, setPick] = useState(recommended);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState("");
  const group = useId();
  const noteId = "note-" + d.uid;
  useEffect(() => { if (!pick && recommended) setPick(recommended); }, [pick, recommended]);
  const chosen = a?.options.find((o) => o.optionNumber === pick);

  async function decide(ev: FormEvent<HTMLFormElement>) {
    ev.preventDefault();
    if (!chosen) return;
    setBusy(true);
    setFailed("");
    try {
      await api(TD + "/decisions/" + encodeURIComponent(d.uid) + "/decide", { method: "POST", body: { option: chosen.optionNumber, comment: note.trim().slice(0, NOTE_MAX) } });
      flash("Sent to SCO: " + chosen.optionNumber + ". " + chosen.optionName + ". SCO carries it out and closes the decision in a few seconds.");
    } catch (e: any) {
      if (!(e instanceof SignedOut)) setFailed("SCO did not take the answer. " + e.message);
    } finally {
      setBusy(false);
      onChanged();
    }
  }
  async function undo() {
    setBusy(true);
    setFailed("");
    try {
      const r = await api<{ restored: number }>(TD + "/decisions/" + encodeURIComponent(d.uid) + "/undo", { method: "POST" });
      flash("Undone: " + r.restored + (r.restored === 1 ? " date" : " dates") + " put back in SCO. SCO prices the decision again.");
    } catch (e: any) {
      if (!(e instanceof SignedOut)) setFailed("Could not undo it. " + e.message);
    } finally {
      setBusy(false);
      onChanged();
    }
  }

  const ans = d.decision && !d.decision.reverted ? d.decision : null;
  const at = ans?.at ? new Date(ans.at.replace(" ", "T") + "Z").toLocaleString(undefined, { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) : "";
  return (
    <motion.div layout="position" className={"card decision answerable" + (closed ? " closed" : "")} aria-busy={busy || undefined}
                initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ ...settle, delay: Math.min(index, 10) * 0.03 }}>
      <span className="state">
        <AnimatePresence mode="popLayout" initial={false}>
          {closed ? (
            <motion.span key="done" className="done-mark" initial={{ scale: 0.4, opacity: 0 }} animate={{ scale: 1, opacity: 1 }} transition={{ type: "spring", bounce: 0.5, duration: 0.5 }}>
              <Icon name="check" />
            </motion.span>
          ) : (
            <motion.span key="open" className="open-ring" exit={{ scale: 0.4, opacity: 0 }} title={d.status} />
          )}
        </AnimatePresence>
      </span>
      <p>{d.description}</p>
      <span className="meta">
        {d.impactedObjectType} {d.impactedObjectId} {MIDDOT} urgency {d.urgency}
        {closed ? "" : " " + MIDDOT + " " + (waiting ? "waiting for your answer" : "SCO working")}
      </span>
      {!closed && a?.rootCause && (
        <div className="dec-why">
          <p>{a.rootCause}</p>
          {a.impact && <p className="muted">{a.impact}</p>}
        </div>
      )}
      {waiting && a && (
        <form className="dec-options" onSubmit={decide}>
          <fieldset>
            <legend>How did it end? <span className="src">SCO issue analysis {MIDDOT} run {a.run}</span></legend>
            <div className="opts">
              {a.options.map((o) => (
                <label key={o.optionNumber} className={"opt" + (o.optionNumber === pick ? " on" : "")}>
                  <input type="radio" name={group} value={o.optionNumber} checked={o.optionNumber === pick} onChange={() => setPick(o.optionNumber)} />
                  <span className="opt-mark" aria-hidden>{o.optionNumber}</span>
                  <span className="opt-body">
                    <span className="opt-name">{o.optionName}{o.recommended && <span className="tag">recommended</span>}</span>
                    <span className="opt-text">{o.description}</span>
                    <span className="opt-data">{o.supportingData}</span>
                    <span className="opt-figs">{figures(o, d.uid)}</span>
                  </span>
                </label>
              ))}
            </div>
          </fieldset>
          <div className="dec-answer">
            <span className="note-field">
              <input id={noteId} name="note" placeholder="Note for SCO (optional)" aria-label="Note for SCO" maxLength={NOTE_MAX}
                     value={note} onChange={(e) => setNote(e.target.value)} aria-describedby={noteId + "-n"} />
              <span id={noteId + "-n"} className={"note-count" + (note.length >= NOTE_MAX - 50 ? " near" : "")}>
                {note.length ? `${note.length} of ${NOTE_MAX}` : ""}
              </span>
            </span>
            <button type="submit" className="primary" disabled={busy || !chosen}>{busy ? "Sending…" : "Record " + (chosen?.optionNumber || "") + " in SCO"}</button>
          </div>
          {failed && <p className="error small dec-error" role="alert">{failed}</p>}
        </form>
      )}
      {!closed && !waiting && <p className="dec-wait">{d.status === "open" ? "SCO is pricing the options…" : "SCO is carrying out the answer…"}</p>}
      {closed && (
        <div className="dec-outcome">
          {ans ? (
            <>
              <p><b>{ans.option}. {ans.optionName}.</b> {ans.changes.length ? ans.changes.length + (ans.changes.length === 1 ? " date" : " dates") + " changed in SCO" : "Nothing in SCO to change"}
                {ans.by ? " " + MIDDOT + " " + ans.by : ""}{at ? " " + MIDDOT + " " + at : ""}</p>
              {ans.comment && <p className="muted">Note: {ans.comment}</p>}
              {ans.changes.length > 0 && (
                <details><summary>What changed in SCO</summary>
                  <Table head={["SCO object", "Field", "Before", "After"]}
                         rows={ans.changes.map((c: DecisionChange) => [(OBJECT[c.objectType] || c.objectType) + " " + c.objectId.slice(0, 8), FIELD[c.field] || c.field, dateOf(c.before), dateOf(c.after)])} />
                </details>
              )}
              <button type="button" onClick={undo} disabled={busy}>{busy ? "Undoing…" : "Undo"}</button>
              {failed && <p className="error small dec-error" role="alert">{failed}</p>}
            </>
          ) : (
            d.resolutionNote && <p className="muted">Closed. {d.resolutionNote}</p>
          )}
        </div>
      )}
    </motion.div>
  );
}
