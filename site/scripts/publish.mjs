// Copies the static build (out/) into the repository's web/ folder, which IRIS serves at /twelvedays/ and the
// IPM package installs. web/ is replaced as a whole, so a page that was removed from the site disappears too.
import { cpSync, existsSync, readdirSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const site = join(dirname(fileURLToPath(import.meta.url)), "..");
const out = join(site, "out");
const web = join(site, "..", "web");

if (!existsSync(join(out, "index.html"))) {
  console.error("publish: no build in out/; run next build first");
  process.exit(1);
}
if (existsSync(web)) for (const f of readdirSync(web)) rmSync(join(web, f), { recursive: true, force: true });
cpSync(out, web, { recursive: true });
console.log("publish: out/ copied to " + web);
