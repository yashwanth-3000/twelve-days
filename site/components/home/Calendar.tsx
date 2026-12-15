"use client";
// The hero's picture of the plan: fourteen calendar leaves from the data's day to Christmas Eve. Each leaf
// turns down in order, the day's baskets stack up on it (pine for those wanted by Christmas, grey for the
// rest, one square for every four baskets), and the four-day trip to the store is drawn from the last day
// that still reaches the shelf. Then a "packing today" ring walks the days; with less motion asked for, the
// ring rests on the last day to pack.
import { motion, useInView } from "motion/react";
import { useEffect, useRef, useState } from "react";
import { FIG } from "@/lib/figures";
import { arrive, snappy } from "@/lib/motion";
import { useStill } from "./useStill";

const PER = 4;
const WEEKDAY = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

export default function Calendar() {
  const ref = useRef<HTMLDivElement>(null);
  const inView = useInView(ref, { once: false, margin: "0px 0px -10% 0px" });
  const seen = useInView(ref, { once: true, margin: "0px 0px -10% 0px" });
  const [today, setToday] = useState(-1);
  const still = useStill();
  const lastPack = FIG.days.findIndex((d) => d[0] === 20);

  // After the leaves have landed, a ring walks the packing days, only while the picture is on screen.
  useEffect(() => {
    if (still) { setToday(lastPack); return; }
    if (!seen || !inView) return;
    let i = today < 0 ? 0 : today, tick: ReturnType<typeof setInterval> | undefined;
    const start = setTimeout(() => {
      setToday(i);
      tick = setInterval(() => { i = (i + 1) % FIG.days.length; setToday(i); }, 1100);
    }, today < 0 ? 2600 : 0);
    return () => { clearTimeout(start); clearInterval(tick); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [seen, inView, still]);

  return (
    <div className="calendar" ref={ref} role="img" aria-label="Baskets packed each day from 11 to 24 December: 343 wanted by Christmas, all packed by 20 December">
      <div className="cal-row">
        {FIG.days.map(([day, all, xmas], i) => {
          const sq = Math.ceil(all / PER), sx = Math.ceil(xmas / PER);
          const eve = day === 24, wd = WEEKDAY[new Date(2026, 11, day).getDay()];
          return (
            <motion.div key={day} className={"leaf" + (eve ? " eve" : "") + (i > lastPack ? " late" : "")}
                        initial={{ rotateX: -92, opacity: 0 }} animate={seen ? { rotateX: 0, opacity: 1 } : undefined}
                        transition={{ type: "spring", bounce: 0.25, duration: 0.7, delay: 0.3 + i * 0.07 }} style={{ transformOrigin: "50% 0%" }}>
              <span className="leaf-head">{wd}</span>
              <b className="leaf-day">{day}</b>
              <span className="stack">
                {Array.from({ length: sq }).map((_, k) => (
                  <motion.i key={k} className={k < sx ? "x" : undefined} initial={{ opacity: 0, y: -10, scale: 0.6 }}
                            animate={seen ? { opacity: 1, y: 0, scale: 1 } : undefined}
                            transition={{ ...snappy, delay: 0.8 + i * 0.07 + Math.min(k, 40) * 0.012 }} />
                ))}
              </span>
              <span className="leaf-n">{all}</span>
              {today === i && <motion.span layoutId="today-ring" className="today" transition={snappy} />}
            </motion.div>
          );
        })}
      </div>
      <div className="trip" style={{ ["--from" as string]: lastPack, ["--n" as string]: FIG.days.length }}>
        <motion.span className="trip-line" initial={{ scaleX: 0 }} animate={seen ? { scaleX: 1 } : undefined} transition={{ ...arrive, duration: 1, delay: 2 }} />
        <motion.span className="trip-label" initial={{ opacity: 0, y: 6 }} animate={seen ? { opacity: 1, y: 0 } : undefined} transition={{ ...arrive, delay: 2.4 }}>
          4-day trip to the store: 20 Dec is the last day to pack for Christmas Eve
        </motion.span>
      </div>
      <div className="cal-legend">
        <span><i className="x" />Wanted by Christmas</span><span><i />Other orders</span><span className="muted">1 square = {PER} baskets</span>
      </div>
    </div>
  );
}
