// One motion vocabulary for the whole site. Springs are given by duration and bounce, so they read like
// tweens but settle naturally when interrupted.
import type { Transition } from "motion/react";

/** Controls changing state: tabs, chips, toggles, buttons. */
export const snappy: Transition = { type: "spring", bounce: 0.2, duration: 0.4 };
/** Things changing size or place: accordions, rows arriving or leaving, the day sheet. */
export const settle: Transition = { type: "spring", bounce: 0.1, duration: 0.5 };
/** Things arriving on screen once. */
export const arrive: Transition = { type: "spring", bounce: 0, duration: 0.6 };
/** Quick fades and colour changes. */
export const fade: Transition = { duration: 0.25, ease: [0.23, 1, 0.32, 1] };
export const EASE = [0.22, 1, 0.36, 1] as const;
