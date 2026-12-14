"use client";
import { MotionConfig } from "motion/react";
/** reducedMotion="user": every Motion animation follows the reader's reduce-motion setting. */
export default function Motion({ children }: { children: React.ReactNode }) {
  return <MotionConfig reducedMotion="user">{children}</MotionConfig>;
}
