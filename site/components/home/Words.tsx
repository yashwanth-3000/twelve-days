"use client";
// A heading that arrives word by word: each word rises out of a blur, one after another.
import { motion } from "motion/react";
import { Fragment } from "react";
import { arrive } from "@/lib/motion";

export default function Words({ text, as = "h2", className, delay = 0, onView = true }: {
  text: string; as?: "h1" | "h2" | "p"; className?: string; delay?: number; onView?: boolean;
}) {
  const Tag = motion[as];
  const show = { opacity: 1, y: 0, filter: "blur(0px)" };
  return (
    <Tag className={className} initial="hidden" {...(onView ? { whileInView: "show", viewport: { once: true, margin: "0px 0px -10% 0px" } } : { animate: "show" })}
         transition={{ staggerChildren: 0.06, delayChildren: delay }} aria-label={text}>
      {text.split(" ").map((w, i) => (
        <Fragment key={i}>
          {i > 0 && " "}
          <motion.span aria-hidden="true" className="word" variants={{ hidden: { opacity: 0, y: "0.35em", filter: "blur(8px)" }, show }} transition={arrive}>{w}</motion.span>
        </Fragment>
      ))}
    </Tag>
  );
}
