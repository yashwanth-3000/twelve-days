"use client";
import { motion } from "motion/react";
import { arrive } from "@/lib/motion";

// A template, unlike the layout, is mounted afresh on every navigation: each page rises in once when opened.
export default function DeskTemplate({ children }: { children: React.ReactNode }) {
  return (
    <motion.div initial={{ opacity: 0, y: 10 }} animate={{ opacity: 1, y: 0 }} transition={arrive}>
      {children}
    </motion.div>
  );
}
