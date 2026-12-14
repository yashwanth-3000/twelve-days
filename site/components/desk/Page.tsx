"use client";
// The parts every desk page is built from, in the home page's style: a dotted head with the page's title
// arriving word by word, numbered sections on dashed rules, and panels with a header strip.
import { motion } from "motion/react";
import type { ReactNode } from "react";
import { arrive } from "@/lib/motion";
import Words from "../home/Words";

export function PageHead({ kicker, title, lead, aside }: { kicker: string; title: string; lead?: ReactNode; aside?: ReactNode }) {
  return (
    <header className="page-head">
      <div className="ph-text">
        <p className="kicker">{kicker}</p>
        <Words as="h1" onView={false} text={title} />
        {lead && (
          <motion.p className="ph-lead" initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ ...arrive, delay: 0.25 }}>{lead}</motion.p>
        )}
      </div>
      {aside && (
        <motion.div className="ph-aside" initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ ...arrive, delay: 0.35 }}>{aside}</motion.div>
      )}
    </header>
  );
}

/** A fact in the page head: a small label over a figure. */
export function Fact({ label, children }: { label: string; children: ReactNode }) {
  return <div className="fact"><span>{label}</span><b>{children}</b></div>;
}

export function Section({ n, title, note, aside, id, children }: {
  n: string; title: string; note?: ReactNode; aside?: ReactNode; id?: string; children: ReactNode;
}) {
  return (
    <section className="dsec" id={id}>
      <motion.div className="dsec-head" initial={{ opacity: 0, y: 10 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true, margin: "0px 0px -10% 0px" }} transition={arrive}>
        <span className="dsec-n">{n}</span>
        <div className="dsec-title">
          <h2>{title}</h2>
          {note && <p>{note}</p>}
        </div>
        {aside && <div className="dsec-aside">{aside}</div>}
      </motion.div>
      {children}
    </section>
  );
}

export function Panel({ title, meta, children, className = "", id }: { title?: ReactNode; meta?: ReactNode; children: ReactNode; className?: string; id?: string }) {
  return (
    <div className={"pnl " + className} id={id}>
      {(title || meta) && <div className="pnl-head"><span>{title}</span>{meta && <span className="pnl-meta">{meta}</span>}</div>}
      <div className="pnl-body">{children}</div>
    </div>
  );
}
