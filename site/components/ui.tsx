"use client";
// Small pieces every page uses: counting numbers, ruled tables whose rows arrive in turn, things that rise
// into view once, and the error and loading states.
import { animate, motion, useInView, useReducedMotion, type HTMLMotionProps } from "motion/react";
import { useEffect, useLayoutEffect, useRef, type KeyboardEvent, type ReactNode } from "react";
import { num } from "@/lib/format";
import { arrive, EASE } from "@/lib/motion";

const useIsoLayoutEffect = typeof window === "undefined" ? useEffect : useLayoutEffect;

/**
 * A number that counts to its value the first time it is on screen, and from its old value to a new one
 * when the data changes. The page's HTML holds the final value, so without script it still reads right.
 */
export function CountUp({ to, from = 0, format = (v: number) => num(v), decimals = 0, duration = 0.9, delay = 0 }: {
  to: number; from?: number; format?: (v: number) => string; decimals?: number; duration?: number; delay?: number;
}) {
  const ref = useRef<HTMLSpanElement>(null);
  const shown = useRef<number | null>(null);
  const reduce = useReducedMotion();
  const inView = useInView(ref, { once: true, margin: "0px 0px -8% 0px" });
  const round = (v: number) => Math.round(v * 10 ** decimals) / 10 ** decimals;

  // Before the first paint: put the starting value in place so the count starts from there.
  useIsoLayoutEffect(() => {
    if (shown.current == null && !reduce && ref.current) { ref.current.textContent = format(from); shown.current = from; }
  }, []);
  useEffect(() => {
    const el = ref.current;
    if (!el || !inView) return;
    const start = shown.current ?? from;
    if (reduce || start === to) { el.textContent = format(to); shown.current = to; return; }
    const c = animate(start, to, {
      duration, delay, ease: EASE as unknown as [number, number, number, number],
      onUpdate: (v) => { el.textContent = format(round(v)); shown.current = round(v); },
    });
    return () => c.stop();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [to, inView]);
  return <span ref={ref}>{format(to)}</span>;
}

/**
 * Rises into place the first time it scrolls into view. `data-reveal` marks it so a page can show it at
 * once when there is no script to run the arrival.
 */
export function Reveal({ children, delay = 0, y = 16, className, as = "div", ...rest }: {
  children: ReactNode; delay?: number; y?: number; className?: string; as?: "div" | "li" | "section" | "p" | "span";
} & Omit<HTMLMotionProps<"div">, "children">) {
  const M = motion[as] as typeof motion.div;
  return (
    <M data-reveal="" className={className} initial={{ opacity: 0, y }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true, margin: "0px 0px -10% 0px" }}
       transition={{ ...arrive, delay }} {...rest}>
      {children}
    </M>
  );
}

export type Head = string | { label: string; num?: boolean };

/** A ruled table. Rows arrive one after another, quickly, so a long table still lands in well under a second. */
export function Table({ head, rows, empty = "Nothing here.", rowKey, stack = false }: {
  head: Head[]; rows: ReactNode[][]; empty?: string; rowKey?: (i: number) => string;
  /** On a phone, show each row as a small block of "label: value" lines instead of a table that scrolls sideways. */
  stack?: boolean;
}) {
  const isNum = (i: number) => typeof head[i] === "object" && (head[i] as { num?: boolean }).num;
  const label = (i: number) => (typeof head[i] === "string" ? (head[i] as string) : (head[i] as { label: string }).label);
  return (
    <div className={"table-wrap" + (stack ? " stack" : "")}>
      <table>
        <thead>
          <tr>{head.map((h, i) => <th key={i} className={isNum(i) ? "num" : undefined}>{typeof h === "string" ? h : h.label}</th>)}</tr>
        </thead>
        <tbody>
          {!rows.length && <tr><td colSpan={head.length} className="muted">{empty}</td></tr>}
          {rows.map((r, i) => (
            <motion.tr key={rowKey ? rowKey(i) : i} initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }}
                       transition={{ ...arrive, delay: Math.min(i, 14) * 0.025 }}>
              {r.map((c, j) => <td key={j} className={isNum(j) ? "num" : undefined} data-label={stack ? label(j) : undefined}>{c}</td>)}
            </motion.tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

/** One plain message for a load that failed, with a button that tries again. */
export function Failed({ error, onRetry, what = "this" }: { error?: string; onRetry?: () => void; what?: string }) {
  if (!error) return null;
  return (
    <div className="failed" role="alert">
      <p><b>Could not load {what}.</b> {error}</p>
      {onRetry && <button type="button" onClick={onRetry}>Try again</button>}
    </div>
  );
}

/**
 * Keyboard for a row of tabs (the WAI-ARIA tabs pattern): the arrow keys, Home and End move to a tab and pick
 * it, and focus follows. Only the picked tab is in the Tab order.
 */
export function tabKeys(ev: KeyboardEvent<HTMLElement>, index: number, count: number, pick: (i: number) => void) {
  const k = ev.key;
  const next = k === "ArrowRight" || k === "ArrowDown" ? (index + 1) % count : k === "ArrowLeft" || k === "ArrowUp" ? (index - 1 + count) % count
    : k === "Home" ? 0 : k === "End" ? count - 1 : -1;
  if (next < 0) return;
  ev.preventDefault();
  pick(next);
  const tabs = ev.currentTarget.parentElement?.querySelectorAll<HTMLElement>("[role=tab]");
  tabs?.[next]?.focus();
}

export function Skeleton({ height = 120 }: { height?: number }) {
  return <div className="skeleton" style={{ minHeight: height }} aria-busy="true" />;
}

export function Status({ cls, text }: { cls: string; text: string }) {
  return <span className={"status " + cls}><i />{text}</span>;
}
