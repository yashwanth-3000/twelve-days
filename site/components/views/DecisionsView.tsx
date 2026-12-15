"use client";
import { AnimatePresence, LayoutGroup, motion } from "motion/react";
import { useEffect, useState, type FormEvent } from "react";
import { SCO_DATA, SignedOut, TD, useDesk, useLoad } from "@/lib/desk";
import { MIDDOT, parseDay } from "@/lib/format";
import { arrive, settle, snappy } from "@/lib/motion";
import type { Issue, Plan } from "@/lib/types";
import { Icon } from "../icons";
import { Failed, Skeleton } from "../ui";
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
    ["PLAN-SHIPEARLY-", "Pack early", `Orders whose requested ship day is too late for the trip to the store. Packing them ${earlyText(p)} earlier gets them on the shelf by Christmas Eve.`],
    ["PLAN-REPROMISE-", "Re-promise", "Customers whose orders are promised after Christmas but that the plan gets there in time. One Issue per customer, listing the new dates."],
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
  const { data, error, retry } = useLoad(() => api<Issue[]>(SCO_DATA + "/issues"), [bump]);
  const [p, setP] = useState<Plan | null>(null);
  useEffect(() => { plan().then(setP).catch(() => {}); }, [plan]);
  const mine = (data || []).filter((i) => i.uid.startsWith("PLAN-") || i.uid.startsWith("HUMIDITY-"));
  const openAll = mine.filter((i) => i.status !== "closed").length;
  return (
    <section id="view-decisions" className="view">
      <PageHead kicker="Desk / Decisions" title="Today's decisions"
                lead="Each decision is an Issue in SCO, listed straight from SCO's Issue API. Marking one done closes it in SCO with your note, and re-planning keeps it closed."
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
                  {list.map((i, k) => <Decision key={i.uid} issue={i} index={k} onClosed={() => setBump((n) => n + 1)} />)}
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
