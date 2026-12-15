import type { Metadata } from "next";
import Link from "next/link";
import Calendar from "@/components/home/Calendar";
import HeroField from "@/components/home/HeroField";
import LiveCells from "@/components/home/LiveCells";
import { Faq, Found, How, Stress } from "@/components/home/Sections";
import SiteHeader from "@/components/home/SiteHeader";
import Words from "@/components/home/Words";
import { Icon, type IconName } from "@/components/icons";
import { CountUp, Reveal } from "@/components/ui";
import { FIG } from "@/lib/figures";
import { Mark } from "@/components/mark";
import "./home.css";

export const metadata: Metadata = {
  title: { absolute: "Twelve Days · Christmas packing plan for SCO" },
  description: "Plans the warehouse's packing day by day so every Christmas basket is on the shelf by Christmas Eve, on InterSystems Supply Chain Orchestrator.",
};

// Without script nothing would run the arrivals, so everything that starts hidden or drawn at zero is shown
// as it ends. With script this block is never applied.
const NO_SCRIPT = `
.home .word, .home [data-reveal], .home .cell, .home .how li > *, .home .leaf, .home .stack i, .home .trip-line, .home .trip-label,
.home .mb i, .home .sb-track i, .home .paper, .home .paper i, .home .sc-break, .home .sc-label, .home .dec-list li
  { opacity: 1 !important; transform: none !important; filter: none !important; }
.home .sc-line, .home .hum-art polyline { stroke-dasharray: none !important; stroke-dashoffset: 0 !important; }
.home .sup-track i, .home .rank-track i { width: var(--w) !important; }
.home .h-in, .home .words-intro .word { animation: none !important; }
.home .seg [role=tab]:not([aria-selected=true]) { display: none; }
`;

const PAGES: [string, string, IconName, string][] = [
  ["plan", "Plan", "plan", "The scoreboard, SCO's KPIs, baskets packed each day and a day sheet for each"],
  ["decisions", "Decisions", "decisions", "Pack early, re-promise and chase, priced by SCO and answered there"],
  ["suppliers", "Suppliers", "suppliers", "On-time delivery by supplier, and the inbound Christmas waits for"],
  ["lots", "Lots", "lots", "The next lot of an item to ship, and why earlier lots were skipped"],
  ["humidity", "Humidity", "humidity", "The forecast per warehouse zone and the lots that would get damp"],
  ["math", "The math", "math", "How every number is worked out, and the calls it comes from"],
  ["print", "Print", "print", "The plan as a PDF for the warehouse floor, in the order you choose"],
];

export default function Home() {
  return (
    <div className="home">
      <noscript><style>{NO_SCRIPT}</style></noscript>
      <a className="skip" href="#main">Skip to content</a>
      <SiteHeader />

      <main id="main" className="h-main" tabIndex={-1}>
      <section className="h-hero">
        <HeroField />
        <div className="h-hero-in">
          <p className="h-eyebrow"><span className="dot" aria-hidden="true" />For InterSystems Supply Chain Orchestrator (SCO) &middot; data as of {FIG.asOf}</p>
          <Words as="h1" intro delay={0.1} text="Every Christmas basket on the shelf by Christmas Eve" />
          <p className="h-lead h-in" style={{ ["--d" as string]: "0.5s" }}>
            Twelve Days plans the warehouse&apos;s packing day by day, from the orders, lots (batches of a product that share
            an expiry date) and deliveries already in SCO. It finds what it takes to get every Christmas order there, and
            raises each step as an SCO Issue.
          </p>
          <div className="h-actions h-in" style={{ ["--d" as string]: "0.65s" }}>
            <Link href="/plan" className="button slab">Open the desk <Icon name="arrow" /></Link>
            <a href="#how" className="button quiet-link">How a plan is made</a>
          </div>
        </div>
        <div className="h-visual"><Calendar /></div>
      </section>

      <section className="h-stats" aria-label="The plan in numbers">
        <div className="stat"><b><CountUp to={FIG.withDecisions} /><span className="of"> of {FIG.christmasOrders}</span></b><span>Christmas orders on the shelf in time, with today&apos;s decisions</span></div>
        <div className="stat"><b><CountUp to={FIG.asPromised} /></b><span>promised in time before the plan</span></div>
        <div className="stat"><b><CountUp to={FIG.decisions} /></b><span>decisions raised as SCO Issues</span></div>
        <div className="stat"><b><CountUp to={FIG.transitDays} /> days</b><span>the longest trip to a store</span></div>
        <div className="stat"><b><CountUp to={FIG.capacity} /></b><span>baskets in a typical day</span></div>
      </section>

      <section id="what" className="h-sec">
        <div className="sec-head">
          <p className="kicker">What it does</p>
          <Words text="Six jobs, one packing plan" />
          <Reveal as="p" className="muted sec-lead">Each page answers one question the warehouse has in the last two weeks before Christmas. The pictures run on the real figures.</Reveal>
        </div>
        <LiveCells />
      </section>

      <section id="how" className="h-sec">
        <div className="sec-head">
          <p className="kicker">How it works</p>
          <Words text="How a plan is made" />
          <Reveal as="p" className="muted sec-lead">Six steps, run in Embedded Python inside IRIS, next to SCO&apos;s data. Re-plan runs them again in a few seconds.</Reveal>
        </div>
        <How />
      </section>

      <section id="found" className="h-sec">
        <div className="sec-head">
          <p className="kicker">Findings</p>
          <Words text="What it found in the contest data" />
        </div>
        <Found />
      </section>

      <section id="stress" className="h-sec">
        <div className="sec-head">
          <p className="kicker">Stress test</p>
          <Words text="Try to break the plan" />
          <Reveal as="p" className="muted sec-lead">Every time the plan is made, it is made again in 31 worse worlds: every supplier as late as it has ever been, every delivery 1 to 14 days late, the damp lots lost, and the damp lots lost on top of each of those. These are the real results.</Reveal>
        </div>
        <Stress />
      </section>

      <section id="pages" className="h-sec">
        <div className="sec-head">
          <p className="kicker">Pages</p>
          <Words text="Inside the desk" />
        </div>
        <div className="page-grid">
          {PAGES.map(([href, label, icon, text], i) => (
            <Reveal key={href} delay={(i % 4) * 0.05} className={i === 0 ? "wide" : undefined}>
              <Link href={"/" + href} className="page-card">
                <span className="pc-ico"><Icon name={icon} /></span>
                <b>{label}</b>
                <span className="muted">{text}</span>
                <span className="pc-go" aria-hidden="true"><Icon name="arrow" /></span>
              </Link>
            </Reveal>
          ))}
        </div>
      </section>

      <section id="faq" className="h-sec">
        <div className="sec-head">
          <p className="kicker">FAQ</p>
          <Words text="Questions" />
        </div>
        <Faq />
      </section>

      <section className="h-cta">
        <Words text="Every basket planned. Open the desk." />
        <Reveal className="h-actions" delay={0.2}>
          <Link href="/plan" className="button slab">Open the desk <Icon name="arrow" /></Link>
        </Reveal>
        <p className="small cta-note">Sign in with an SCO user. The desk reads SCO&apos;s REST APIs with that login.</p>
      </section>
      </main>

      <footer className="h-foot">
        <span className="brand"><Mark /><strong>Twelve Days</strong></span>
        <span className="muted small">Built on InterSystems IRIS and Supply Chain Orchestrator. Weather data by <a href="https://open-meteo.com/" target="_blank" rel="noopener">Open-Meteo.com</a>, CC BY 4.0.</span>
        <nav className="small" aria-label="Footer"><Link href="/plan">Desk</Link><Link href="/math">The math</Link><a href="#faq">FAQ</a><a href="https://github.com/yashwanth-3000/twelve-days" target="_blank" rel="noopener">Source on GitHub</a></nav>
      </footer>
    </div>
  );
}
