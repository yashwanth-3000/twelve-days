import type { Metadata } from "next";
import NoticesView from "@/components/views/NoticesView";

export const metadata: Metadata = { title: "Shipping notices", description: "OASIS UBL ship notices: sent to the stores from the plan, received from suppliers into SCO." };

export default function Page() {
  return <NoticesView />;
}
