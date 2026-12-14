"use client";
// The frame around every desk page: the sign-in gate, the top bar, the footer and the message toast.
// It is rendered by app/(desk)/layout.tsx, so it stays mounted while the reader moves from page to page;
// that is what lets the tab marker slide from one tab to the next instead of jumping.
import Link from "next/link";
import { usePathname } from "next/navigation";
import { AnimatePresence, motion } from "motion/react";
import { useEffect, useState, type FormEvent, type ReactNode } from "react";
import { DeskProvider, SCO_DATA, useDesk } from "@/lib/desk";
import { dayName, parseDay } from "@/lib/format";
import { arrive, fade, snappy } from "@/lib/motion";
import type { Issue } from "@/lib/types";
import { Icon, type IconName } from "../icons";

export const PAGES: [string, string, IconName][] = [
  ["plan", "Plan", "plan"], ["decisions", "Decisions", "decisions"], ["suppliers", "Suppliers", "suppliers"],
  ["lots", "Lots", "lots"], ["humidity", "Humidity", "humidity"], ["math", "The math", "math"], ["print", "Print", "print"],
];

export default function Desk({ children }: { children: ReactNode }) {
  return (
    <DeskProvider>
      <Gate>{children}</Gate>
      <ToastSlot />
    </DeskProvider>
  );
}

function Gate({ children }: { children: ReactNode }) {
  const { auth } = useDesk();
  // Until the browser tab's saved login is read, show the empty sheet rather than flash the sign-in form.
  if (auth === undefined) return <div className="boot" aria-busy="true" />;
  return (
    <AnimatePresence mode="wait" initial={false}>
      {auth ? <Shell key="desk">{children}</Shell> : <SignIn key="signin" />}
    </AnimatePresence>
  );
}

// ------------------------------------------------------------------ sign in
function SignIn() {
  const { signIn, signinMessage } = useDesk();
  const [error, setError] = useState(signinMessage);
  const [busy, setBusy] = useState(false);
  const [shake, setShake] = useState(0);

  async function submit(ev: FormEvent<HTMLFormElement>) {
    ev.preventDefault();
    const f = ev.currentTarget;
    const user = (f.elements.namedItem("user") as HTMLInputElement).value;
    const password = f.elements.namedItem("password") as HTMLInputElement;
    setBusy(true);
    setError("");
    try {
      await signIn(user, password.value);
    } catch (e: any) {
      setError(e.message);
      setShake((n) => n + 1);
      password.select();
    } finally {
      setBusy(false);
    }
  }

  return (
    <motion.section className="signin" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={fade}>
      <motion.form
        key={shake}
        id="signin-form"
        className="card signin-card"
        onSubmit={submit}
        initial={shake ? { x: 0 } : { opacity: 0, y: 24, scale: 0.98 }}
        animate={shake ? { x: [0, -10, 9, -6, 4, 0] } : { opacity: 1, y: 0, scale: 1 }}
        transition={shake ? { duration: 0.4 } : arrive}
      >
        <span className="mark" aria-hidden="true">12</span>
        <h1>Twelve Days</h1>
        <p className="muted">The packing plan for Christmas, read from Supply Chain Orchestrator. Sign in with your SCO login.</p>
        <label>User <input name="user" autoComplete="username" required /></label>
        <label>Password <input name="password" type="password" autoComplete="current-password" required /></label>
        <button type="submit" className="primary" disabled={busy} aria-busy={busy || undefined}>{busy ? "Signing in…" : "Sign in"}</button>
        <AnimatePresence>
          {error && (
            <motion.p className="error" role="alert" initial={{ opacity: 0, height: 0 }} animate={{ opacity: 1, height: "auto" }} exit={{ opacity: 0, height: 0 }} transition={snappy}>
              {error}
            </motion.p>
          )}
        </AnimatePresence>
        <p className="muted small">The login is kept in this browser tab only and is gone when the tab closes.</p>
        <Link className="back" href="/"><Icon name="arrow" />Back to the home page</Link>
      </motion.form>
    </motion.section>
  );
}

// ------------------------------------------------------------------ the bar, the sheet, the footer
function Shell({ children }: { children: ReactNode }) {
  const { planData, plan, replan, replanning, signOut, api, version } = useDesk();
  // The bar's calendar and countdown come from the plan, so every page asks for it (it is fetched once and shared).
  useEffect(() => { plan().catch(() => {}); }, [plan, version]);
  const path = usePathname();
  const [open, setOpen] = useState<number | null>(null);

  // The Decisions tab carries how many decisions are still open in SCO.
  useEffect(() => {
    let live = true;
    api<Issue[]>(SCO_DATA + "/issues")
      .then((all) => { if (live) setOpen(all.filter((i) => i.uid.startsWith("PLAN-") && i.status !== "closed").length); })
      .catch(() => {});
    return () => { live = false; };
  }, [api, version, path]);

  const left = planData ? Math.round((parseDay(planData.christmasEve).getTime() - parseDay(planData.asOf).getTime()) / 864e5) : null;

  return (
    <motion.div id="app" className="shell" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} transition={fade}>
      <header className="top">
        <div className="top-inner">
          <Link className="brand" href="/"><span className="mark" aria-hidden="true">12</span><strong>Twelve Days</strong></Link>
          <nav className="tabs" aria-label="Pages">
            {PAGES.map(([key, label, icon]) => {
              const current = path.replace(/\/$/, "") === "/" + key;
              return (
                <Link key={key} href={"/" + key} aria-current={current ? "page" : undefined} data-v={key}>
                  <Icon name={icon} />
                  <span>{label}</span>
                  {key === "decisions" && open != null && (
                    <motion.span className="count" key={open} initial={{ scale: 0.6, opacity: 0 }} animate={{ scale: 1, opacity: 1 }} transition={snappy}>{open}</motion.span>
                  )}
                  {current && <motion.span layoutId="tab-ink" className="tab-ink" transition={snappy} />}
                </Link>
              );
            })}
          </nav>
          <div className="top-end">
            <div className="countdown" title="Counted from the day of the data">
              <span className="cal" aria-hidden="true">
                <i>Dec</i>
                <AnimatePresence mode="popLayout" initial={false}>
                  <motion.b key={planData?.christmasEve || "-"} initial={{ y: -12, opacity: 0 }} animate={{ y: 0, opacity: 1 }} transition={snappy}>
                    {planData ? parseDay(planData.christmasEve).getDate() : " "}
                  </motion.b>
                </AnimatePresence>
              </span>
              <span>
                <b id="countdown-text">{left == null ? " " : left > 0 ? left + (left === 1 ? " day" : " days") + " to Christmas Eve" : "Christmas Eve"}</b>
                <span className="muted" id="asof">{planData ? "Data as of " + dayName(planData.asOf) : " "}</span>
              </span>
            </div>
            <button className="primary small" id="replan" title="Plan again from the current SCO data" onClick={replan} disabled={replanning} aria-busy={replanning || undefined}>
              <motion.span className="spin" animate={replanning ? { rotate: 360 } : { rotate: 0 }} transition={replanning ? { duration: 0.9, ease: "linear", repeat: Infinity } : { duration: 0 }}>
                <Icon name="replan" />
              </motion.span>
              <span>Re-plan</span>
            </button>
            <button id="signout" className="quiet icon" title="Sign out" onClick={() => signOut("")}><Icon name="signout" /><span className="sr">Sign out</span></button>
          </div>
        </div>
        <span className="joints" aria-hidden="true" />
      </header>
      <div className="sheet">
        <main>{children}</main>
      </div>
      <footer className="desk-foot">
        <div>
          <span>Twelve Days &middot; the packing plan for Christmas on InterSystems Supply Chain Orchestrator</span>
          <nav>
            <Link href="/">Home</Link>
            <a href="/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Twelve%20Days/Holiday%20Rush.dashboard">IRIS BI dashboard</a>
            <Link href="/math">How it is worked out</Link>
          </nav>
        </div>
      </footer>
    </motion.div>
  );
}

// ------------------------------------------------------------------ messages
function ToastSlot() {
  const { toast, dismiss } = useDesk();
  return (
    <AnimatePresence>
      {toast && (
        <motion.p
          key={toast.id}
          id="flash"
          className={"flash" + (toast.bad ? " bad" : "")}
          role="status"
          onClick={dismiss}
          initial={{ opacity: 0, y: 16, scale: 0.98 }}
          animate={{ opacity: 1, y: 0, scale: 1 }}
          exit={{ opacity: 0, y: 8, transition: { duration: 0.15 } }}
          transition={snappy}
        >
          {toast.text}
        </motion.p>
      )}
    </AnimatePresence>
  );
}
