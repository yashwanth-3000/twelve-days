import type { Metadata } from "next";
import MathView from "@/components/views/MathView";

export const metadata: Metadata = { title: "The math", description: "Every number in the plan, how it is worked out, and the data behind it." };

export default function Page() {
  return <MathView />;
}
