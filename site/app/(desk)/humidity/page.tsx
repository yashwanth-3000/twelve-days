import type { Metadata } from "next";
import HumidityView from "@/components/views/HumidityView";

export const metadata: Metadata = { title: "Humidity", description: "Warehouse humidity by zone from the weather forecast, and the lots to move or pack first." };

export default function Page() {
  return <HumidityView />;
}
