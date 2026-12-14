import type { Metadata } from "next";
import PrintView from "@/components/views/PrintView";

export const metadata: Metadata = { title: "Print", description: "Print the packing plan for the warehouse floor." };

export default function Page() {
  return <PrintView />;
}
