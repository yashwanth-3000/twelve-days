"use client";
// Small pieces every page uses: counting numbers, ruled tables whose rows arrive in turn, things that rise
// into view once, and the error and loading states.
import { animate, motion, useInView, useReducedMotion, type HTMLMotionProps } from "motion/react";
import { useEffect, useLayoutEffect, useRef, type ReactNode } from "react";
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

/** Rises into place the first time it scrolls into view. */
export function Reveal({ children, delay = 0, y = 16, className, as = "div", ...rest }: {
  children: ReactNode; delay?: number; y?: number; className?: string; as?: "div" | "li" | "section" | "p" | "span";
} & Omit<HTMLMotionProps<"div">, "children">) {
  const M = motion[as] as typeof motion.div;
  return (
    <M className={className} initial={{ opacity: 0, y }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true, margin: "0px 0px -10% 0px" }}
       transition={{ ...arrive, delay }} {...rest}>
      {children}
    </M>
  );
}

export type Head = string | { label: string; num?: boolean };

/** A ruled table. Rows arrive one after another, quickly, so a long table still lands in well under a second. */
export function Table({ head, rows, empty = "Nothing here.", rowKey }: {
  head: Head[]; rows: ReactNode[][]; empty?: string; rowKey?: (i: number) => string;
}) {
  const isNum = (i: number) => typeof head[i] === "object" && (head[i] as { num?: boolean }).num;
  return (
    <div className="table-wrap">
      <table>
        <thead>
          <tr>{head.map((h, i) => <th key={i} className={isNum(i) ? "num" : undefined}>{typeof h === "string" ? h : h.label}</th>)}</tr>
        </thead>
        <tbody>
          {!rows.length && <tr><td colSpan={head.length} className="muted">{empty}</td></tr>}
          {rows.map((r, i) => (
            <motion.tr key={rowKey ? rowKey(i) : i} initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }}
                       transition={{ ...arrive, delay: Math.min(i, 14) * 0.025 }}>
              {r.map((c, j) => <td key={j} className={isNum(j) ? "num" : undefined}>{c}</td>)}
            </motion.tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

export function Failed({ error }: { error?: string }) {
  if (!error) return null;
  return <p className="error">Could not load this: {error}</p>;
}

export function Skeleton({ height = 120 }: { height?: number }) {
  return <div className="skeleton" style={{ minHeight: height }} aria-busy="true" />;
}

export function Status({ cls, text }: { cls: string; text: string }) {
  return <span className={"status " + cls}><i />{text}</span>;
}
