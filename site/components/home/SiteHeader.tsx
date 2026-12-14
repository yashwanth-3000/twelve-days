"use client";
// The home page's bar: the section links follow the reader down the page (a pill slides to the section in
// view), a pine rule along the bottom fills as the page is read, and "Open the desk" leads into the app.
import Link from "next/link";
import { motion, useScroll, useSpring } from "motion/react";
import { useEffect, useState } from "react";
import { snappy } from "@/lib/motion";

const LINKS: [string, string][] = [["what", "What it does"], ["how", "How it works"], ["found", "Findings"], ["stress", "Stress test"], ["pages", "Pages"], ["faq", "FAQ"]];

export default function SiteHeader() {
  const [active, setActive] = useState<string | null>(null);
  const { scrollYProgress } = useScroll();
  const progress = useSpring(scrollYProgress, { stiffness: 260, damping: 40, mass: 0.4 });

  useEffect(() => {
    const seen = new Map<string, number>();
    const io = new IntersectionObserver((entries) => {
      entries.forEach((e) => seen.set(e.target.id, e.isIntersecting ? e.intersectionRatio : 0));
      let best: string | null = null, top = 0;
      seen.forEach((r, id) => { if (r > top) { top = r; best = id; } });
      setActive(top > 0 ? best : null);
    }, { rootMargin: "-30% 0px -55% 0px", threshold: [0, 0.01, 0.25, 0.5, 1] });
    LINKS.forEach(([id]) => { const el = document.getElementById(id); if (el) io.observe(el); });
    return () => io.disconnect();
  }, []);

  return (
    <header className="top site-top">
      <div className="top-inner">
        <Link className="brand" href="/"><span className="mark" aria-hidden="true">12</span><strong>Twelve Days</strong></Link>
        <nav className="tabs site-tabs" aria-label="Sections">
          {LINKS.map(([id, label]) => (
            <a key={id} href={"#" + id} aria-current={active === id ? "true" : undefined}>
              {active === id && <motion.span layoutId="site-pill" className="site-pill" transition={snappy} />}
              <span className="lbl">{label}</span>
            </a>
          ))}
        </nav>
        <div className="top-end">
          <Link href="/plan" className="button slab small">Open the desk</Link>
        </div>
      </div>
      <motion.span className="read-progress" style={{ scaleX: progress }} aria-hidden="true" />
    </header>
  );
}
