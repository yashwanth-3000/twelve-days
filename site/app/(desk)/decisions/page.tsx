import type { Metadata } from "next";
import DecisionsView from "@/components/views/DecisionsView";

export const metadata: Metadata = { title: "Decisions", description: "Today's decisions as SCO Issues: pack early, re-promise and chase." };

export default function Page() {
  return <DecisionsView />;
}
