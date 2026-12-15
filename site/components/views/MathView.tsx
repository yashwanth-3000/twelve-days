"use client";
import { motion } from "motion/react";
import { useState } from "react";
import { SCO_DATA, TD, useDesk, useLoad } from "@/lib/desk";
import { dayName, num, pctText } from "@/lib/format";
import { kpiExact, type KpiValue } from "@/lib/kpi";
import { arrive } from "@/lib/motion";
import { Failed, Skeleton } from "../ui";
import { PageHead, Panel, Section } from "../desk/Page";

export default function MathView() {
  const { plan, api } = useDesk();
  const { data: p, error, retry } = useLoad(plan);
  // Two percentage KPIs as SCO's KPI API returns them (rounded), next to the share the desk works out.
  const { data: kp } = useLoad(() => Promise.all(["ChristmasOrdersOnShelf", "SupplierOnTimeDelivery"].map((n) =>
    api<{ values: KpiValue[] }>(TD + "/kpi/" + n).then((k) => k.values?.[0] || null, () => null))));
  const s = p?.summary;
  const items: [string, string][] = !p || !s ? [] : [
    ["Christmas orders", `Open sales orders (Open or partly shipped) whose requested delivery is on or before ${dayName(p.christmasEve)}: ${num(s.christmasOrders)}. "Promised in time" counts those whose committed delivery is also on or before it: ${num(s.asPromised)}.`],
    ["Trip to the store", `The longest trip any delivered sales shipment took (arrival minus ship date): ${s.transitDays} days. An order is on the shelf in time when it is packed at least that many days before Christmas Eve.`],
    ["Packing capacity", `The median number of baskets shipped per day in the shipment history: ${s.capacity}. The plan never packs more than that in a day; it never needed to.`],
    ["Which stock a basket uses", "Lots first expiring first out, only if the lot still has more than 21 days to go on the day it is packed (the contest rule), then inbound deliveries in the order they are expected. A basket is packed only when every part is there."],
    ["The plan", `Day by day from ${dayName(p.asOf)}, each basket is packed on its order's requested ship day, or today if that is past. ${num(s.plan)} Christmas orders reach the shelf in time that way.`],
    ["Decisions", `Pack early: a Christmas order packed on the last day its trip still arrives, if stock allows (${num(s.shipEarly)}). Re-promise: an order promised after Christmas that the plan gets there in time (${num(s.repromise)}). Chase: a delivery that a Christmas basket needs and that would be too late if its supplier were as late as it has ever been (${num(s.toChase)} of ${num(s.receiptsChecked)} checked).`],
    ["Pricing a decision", "SCO's issue analysis runs Twelve Days' business process on each decision and keeps the result in SCO, one action scenario per way it can end. Cost is the value of Christmas orders that still miss Christmas (for a re-promise, the orders left promised after Christmas); time is the days from the snapshot day to the last day to act. Answering one writes the new date to SCO's sales order, shipment or purchase order, closes the Issue and plans again; every changed field is kept, so undo can put it back."],
    ["Stress tests", `Planned again with every supplier as late as it has ever been: ${num(s.stress.suppliersAtWorst)} on time. With all ${num(s.stress.dampLots)} lots in zones forecast to get damp lost: ${num(s.stress.dampLotsLost)}. Both at once: ${num(s.stress.both)}.${s.stress.lateBy ? ` Planned again with every open delivery 0 to 14 days late: every Christmas order makes it up to ${s.stress.holdsUpTo} days late; at ${(s.stress.holdsUpTo ?? 0) + 1} days, ${num(s.stress.lateBy[(s.stress.holdsUpTo ?? 0) + 1] ?? 0)} do (${num(s.stress.lateByDamp?.[(s.stress.holdsUpTo ?? 0) + 1] ?? 0)} with the damp lots lost too).` : ""}`],
    ["Supplier on-time", "Delivered supply shipments that arrived on or before the requested day, counted by day (the warehouse receives by the day)."],
    ["KPI rounding", kp && kp[0] && kp[1] && kp[0].details && kp[1].details
      ? `SCO's KPI API gives a percentage KPI as a whole number: Christmas orders on the shelf before decisions comes back as ${num(kp[0].value)}, supplier on-time delivery as ${num(kp[1].value)}. The desk divides SCO's own counts instead and shows one decimal: ${pctText(kpiExact(kp[0]))} (${num(kp[0].details.rawValue)} of ${num(kp[0].details.baseValue)} orders) and ${pctText(kpiExact(kp[1]))} (${num(kp[1].details.rawValue)} of ${num(kp[1].details.baseValue)} shipments). Each status is judged on that exact share, so 89.5% is not called on target against a 90% threshold.`
      : "SCO's KPI API gives a percentage KPI as a whole number. The desk divides SCO's own counts (numerator and denominator, which the API also returns) and shows one decimal, and judges each status on that exact share."],
    ["Damp zones", "Indoor humidity per zone from the outdoor forecast: the same water content (dew point), warmed to the zone's winter temperature (Magnus formula). A zone is at risk when a stored lot is above its own humidity limit for 3 hours or more."],
  ];
  return (
    <section id="view-math" className="view">
      <PageHead kicker="Desk / The math" title="The math" lead="Every number on these pages, how it is worked out, and the data behind it." />
      {error && !p && <div className="page-failed"><Failed what="the plan" error={error} onRetry={retry} /></div>}
      <Section n="01" title="Each number, step by step">
        <div id="math" className="math-rows">
          {!p && !error && <Skeleton height={400} />}
          {items.map(([h, t], i) => (
            <motion.div key={h} className="math-row math-item" initial={{ opacity: 0, y: 10 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true, margin: "0px 0px -5% 0px" }} transition={{ ...arrive, delay: (i % 3) * 0.04 }}>
              <span className="math-n">{String(i + 1).padStart(2, "0")}</span>
              <h3>{h}</h3>
              <p>{t}</p>
            </motion.div>
          ))}
        </div>
      </Section>
      {p && (
        <Section n="02" title="The data behind it" note="Every number here comes from these calls, which any SCO user can make with their own login. Copy one as a curl command; curl asks for the password.">
          <Panel className="math-item" title="REST calls" meta="GET, Basic auth">
            <ul className="calls">
              {[TD + "/plan", TD + "/plan/day/" + p.asOf, TD + "/humidity", TD + "/lots/next/PART008", TD + "/kpi/ChristmasOrdersOnShelf", TD + "/decisions", SCO_DATA + "/issues"]
                .map((u) => <li key={u}><span className="verb">GET</span><span className="u">{u}</span><CopyCurl path={u} /></li>)}
            </ul>
            <details className="json"><summary>Plan summary as JSON</summary><pre>{JSON.stringify(s, null, 2)}</pre></details>
          </Panel>
        </Section>
      )}
    </section>
  );
}

/** "Copy as curl": the call with the signed-in user's name and no password; curl prompts for it. */
function CopyCurl({ path }: { path: string }) {
  const { auth } = useDesk();
  const [done, setDone] = useState<"" | "ok" | "no">("");
  let user = "USER";
  try { user = (auth ? atob(auth) : "").split(":")[0] || "USER"; } catch { /* keep USER */ }
  const cmd = `curl -u ${/^[\w.@-]+$/.test(user) ? user : "USER"} "${typeof location === "undefined" ? "" : location.origin}${path}"`;
  async function copy() {
    try {
      await navigator.clipboard.writeText(cmd);
      setDone("ok");
    } catch {
      // Without the clipboard API (plain http on another host), copy through a selected text field.
      const t = document.createElement("textarea");
      t.value = cmd; t.setAttribute("readonly", ""); t.style.cssText = "position:fixed;opacity:0";
      document.body.appendChild(t); t.select();
      setDone(document.execCommand("copy") ? "ok" : "no");
      t.remove();
    }
    setTimeout(() => setDone(""), 2000);
  }
  return (
    <button type="button" className="copy-curl" onClick={copy} title={cmd} aria-label={`Copy ${path} as a curl command`}>
      <span aria-live="polite">{done === "ok" ? "Copied" : done === "no" ? "Copy failed" : "Copy as curl"}</span>
    </button>
  );
}
