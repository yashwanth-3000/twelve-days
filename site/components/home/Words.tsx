"use client";
// A heading that arrives word by word: each word rises out of a blur, one after another.
// `intro` draws the same arrival with CSS from the first paint, so a heading at the top of the page is never
// hidden while the page's script loads (or when there is no script at all).
import { motion } from "motion/react";
import { Fragment, type CSSProperties } from "react";
import { arrive } from "@/lib/motion";

export default function Words({ text, as = "h2", className, delay = 0, onView = true, intro = false }: {
  text: string; as?: "h1" | "h2" | "p"; className?: string; delay?: number; onView?: boolean; intro?: boolean;
}) {
  const words = text.split(" ");
  if (intro) {
    const Plain = as;
    return (
      <Plain className={(className ? className + " " : "") + "words-intro"} aria-label={text}>
        {words.map((w, i) => (
          <Fragment key={i}>
            {i > 0 && " "}
            <span aria-hidden="true" className="word" style={{ "--d": `${delay + i * 0.06}s` } as CSSProperties}>{w}</span>
          </Fragment>
        ))}
      </Plain>
    );
  }
  const Tag = motion[as];
  const show = { opacity: 1, y: 0, filter: "blur(0px)" };
  return (
    <Tag className={className} initial="hidden" {...(onView ? { whileInView: "show", viewport: { once: true, margin: "0px 0px -10% 0px" } } : { animate: "show" })}
         transition={{ staggerChildren: 0.06, delayChildren: delay }} aria-label={text}>
      {words.map((w, i) => (
        <Fragment key={i}>
          {i > 0 && " "}
          <motion.span aria-hidden="true" className="word" variants={{ hidden: { opacity: 0, y: "0.35em", filter: "blur(8px)" }, show }} transition={arrive}>{w}</motion.span>
        </Fragment>
      ))}
    </Tag>
  );
}
