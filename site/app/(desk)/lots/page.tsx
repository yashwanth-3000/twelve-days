import type { Metadata } from "next";
import LotsView from "@/components/views/LotsView";

export const metadata: Metadata = { title: "Lots", description: "Which lot of an item ships next, and why the lots that expire sooner were skipped." };

export default function Page() {
  return <LotsView />;
}
