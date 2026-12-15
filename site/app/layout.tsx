import type { Metadata, Viewport } from "next";
import localFont from "next/font/local";
import Motion from "@/components/Motion";
import "./globals.css";

// The three faces ship with the site (no font service): Inter for reading, Space Grotesk for headings and
// figures, Geist Mono for chart labels. next/font preloads them and sets fallback metrics so text does not jump.
const inter = localFont({ src: "./fonts/inter-latin.woff2", weight: "400 600", variable: "--font-inter", display: "swap" });
const display = localFont({ src: "./fonts/space-grotesk-latin.woff2", weight: "300 700", variable: "--font-display", display: "swap" });
const mono = localFont({ src: "./fonts/geist-mono-latin.woff2", weight: "100 900", variable: "--font-mono", display: "swap" });

export const metadata: Metadata = {
  title: { default: "Twelve Days · the Christmas packing plan", template: "%s · Twelve Days" },
  description: "Which store orders reach the shelf by Christmas Eve, and the decisions that get the rest there, read from InterSystems Supply Chain Orchestrator.",
  icons: { icon: "/twelvedays/icon.png", apple: "/twelvedays/apple-icon.png" },
};
export const viewport: Viewport = { themeColor: "#ffffff", width: "device-width", initialScale: 1 };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={`${inter.variable} ${display.variable} ${mono.variable}`}>
      <body>
        <Motion>{children}</Motion>
      </body>
    </html>
  );
}
