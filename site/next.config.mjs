// @ts-check
import { PHASE_DEVELOPMENT_SERVER } from "next/constants.js";

/**
 * The site is built into plain files (output: "export") that IRIS serves at /twelvedays/ and that any
 * static host can serve. There is no Next.js server in production: every number on the pages comes from
 * the browser calling the IRIS REST APIs. Only `next dev` proxies /api to the local IRIS, so the pages can
 * be worked on with hot reload.
 */
export default function config(phase) {
  const dev = phase === PHASE_DEVELOPMENT_SERVER;
  /** @type {import('next').NextConfig} */
  const base = {
    basePath: "/twelvedays",
    // Every address ends in "/" (/twelvedays/plan/ is plan/index.html). IRIS routes a request to the web
    // application by the prefix "/twelvedays/", so the home page's own address must keep its slash too.
    trailingSlash: true,
    reactStrictMode: true,
    images: { unoptimized: true },
    poweredByHeader: false,
  };
  if (!dev) return { ...base, output: "export" };
  const iris = process.env.IRIS_URL || "http://localhost:52773";
  return {
    ...base,
    async rewrites() {
      return [{ source: "/api/:path*", destination: iris + "/api/:path*", basePath: false }];
    },
  };
}
