import type { Metadata } from "next";
import SuppliersView from "@/components/views/SuppliersView";

export const metadata: Metadata = { title: "Suppliers", description: "Supplier on-time delivery and the inbound that Christmas baskets wait for." };

export default function Page() {
  return <SuppliersView />;
}
