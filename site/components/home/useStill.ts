"use client";
// True when the reader has asked for less motion. It starts false, as the server renders it, and is read
// after the first paint, so the page hydrates cleanly and then settles on one still frame.
import { useEffect, useState } from "react";

export function useStill() {
  const [still, setStill] = useState(false);
  useEffect(() => {
    const q = window.matchMedia("(prefers-reduced-motion: reduce)");
    const on = () => setStill(q.matches);
    on();
    q.addEventListener("change", on);
    return () => q.removeEventListener("change", on);
  }, []);
  return still;
}
