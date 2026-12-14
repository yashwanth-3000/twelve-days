"use client";
import { AnimatePresence, LayoutGroup, motion } from "motion/react";
import { useState, type FormEvent } from "react";
import { SCO_BI, SCO_DATA, SignedOut, useDesk, useLoad } from "@/lib/desk";
import { MIDDOT } from "@/lib/format";
import { arrive, settle, snappy } from "@/lib/motion";
import type { Issue } from "@/lib/types";
import { Icon } from "../icons";
import { Failed, Skeleton } from "../ui";
import { Fact, PageHead, Section } from "../desk/Page";

const GROUPS: [string, string, string][] = [
  ["PLAN-SHIPEARLY-", "Pack early", "Orders whose requested ship day is too late for the trip to the store. Packing them a day or two earlier gets them on the shelf by Christmas Eve."],
  ["PLAN-REPROMISE-", "Re-promise", "Customers whose orders are promised after Christmas but that the plan gets there in time. One Issue per customer, listing the new dates."],
  ["PLAN-CHASE-", "Chase", "Inbound deliveries that Christmas baskets wait for and that would be too late if the supplier ran as late as it ever has."],
];

export default function DecisionsView() {
  const { api } = useDesk();
  const [bump, setBump] = useState(0);
  const { data, error } = useLoad(() => api<Issue[]>(SCO_DATA + "/issues"), [bump]);
  const mine = (data || []).filter((i) => i.uid.startsWith("PLAN-"));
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
      <Failed error={error} />
      <div id="decisions">
        {!data && !error && <Skeleton height={320} />}
        {data && GROUPS.map(([prefix, title, text], gi) => {
          const list = mine.filter((i) => i.uid.startsWith(prefix))
            .sort((a, b) => (a.status === "closed" ? 1 : 0) - (b.status === "closed" ? 1 : 0) || a.urgency - b.urgency);
          const open = list.filter((i) => i.status !== "closed").length, done = list.length - open;
          return (
            <Section key={prefix} n={String(gi + 1).padStart(2, "0")} title={title} note={text}
                     aside={
                       <span className="dec-progress">
                         <span className="track"><motion.i initial={{ scaleX: 0 }} animate={{ scaleX: list.length ? done / list.length : 0 }} transition={settle} /></span>
                         <motion.span key={open} initial={{ opacity: 0, y: -4 }} animate={{ opacity: 1, y: 0 }} transition={snappy}>{done} of {list.length} done</motion.span>
                       </span>
                     }>
              <div className="decision-group dec-list-panel">
                {!list.length && <p className="dec-empty">{prefix === "PLAN-CHASE-" ? "None today: every delivery a Christmas basket waits for arrives in time, even at its supplier's worst." : "None today."}</p>}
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
  const closed = i.status === "closed" || justDone;

  async function submit(ev: FormEvent<HTMLFormElement>) {
    ev.preventDefault();
    const note = (ev.currentTarget.elements.namedItem("note") as HTMLInputElement).value.trim();
    setBusy(true);
    try {
      await api(SCO_BI + "/closeissue/" + encodeURIComponent(i.uid), { method: "POST", body: { comment: note || "Done" } });
      setJustDone(true);
      flash("Closed in SCO. Re-planning keeps it closed.");
      // Let the tick land before the row moves down among the done ones.
      setTimeout(onClosed, 700);
    } catch (e: any) {
      if (!(e instanceof SignedOut)) flash("SCO did not close it: " + e.message, true);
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
            <input name="note" placeholder="Note for SCO, e.g. who did it" aria-label="Note" />
            <button type="submit" disabled={busy}>{busy ? "Closing\u2026" : "Mark done"}</button>
          </motion.form>
        )}
      </AnimatePresence>
    </motion.div>
  );
}
