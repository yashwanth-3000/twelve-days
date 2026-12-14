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
import "./home.css";

export const metadata: Metadata = {
  title: { absolute: "Twelve Days · Christmas packing plan for SCO" },
  description: "Plans the warehouse's packing day by day so every Christmas basket is on the shelf by Christmas Eve, on InterSystems Supply Chain Orchestrator.",
};

const PAGES: [string, string, IconName, string][] = [
  ["plan", "Plan", "plan", "The scoreboard, SCO's KPIs, baskets packed each day and a day sheet for each"],
  ["decisions", "Decisions", "decisions", "Pack early, re-promise and chase, as SCO Issues you can mark done"],
  ["suppliers", "Suppliers", "suppliers", "On-time delivery by supplier, and the inbound Christmas waits for"],
  ["lots", "Lots", "lots", "The next lot of an item to ship, and why earlier lots were skipped"],
  ["humidity", "Humidity", "humidity", "The forecast per warehouse zone and the lots that would get damp"],
  ["math", "The math", "math", "How every number is worked out, and the calls it comes from"],
  ["print", "Print", "print", "The plan as a PDF for the warehouse floor, in the order you choose"],
];

export default function Home() {
  return (
    <div className="home">
      <SiteHeader />

      <section className="h-hero">
        <HeroField />
        <div className="h-hero-in">
          <p className="h-eyebrow"><span className="dot" aria-hidden="true" />For InterSystems Supply Chain Orchestrator &middot; data as of {FIG.asOf}</p>
          <Words as="h1" onView={false} delay={0.1} text="Every Christmas basket on the shelf by Christmas Eve" />
          <Reveal as="p" className="h-lead" delay={0.5}>
            Twelve Days plans the warehouse&apos;s packing day by day, from the orders, lots and deliveries already in SCO.
            It finds what it takes to get every Christmas order there, and raises each step as an SCO Issue.
          </Reveal>
          <Reveal className="h-actions" delay={0.65}>
            <Link href="/plan" className="button slab">Open the desk <Icon name="arrow" /></Link>
            <a href="#how" className="button quiet-link">How a plan is made</a>
          </Reveal>
        </div>
        <div className="h-visual"><Calendar /></div>
      </section>

      <section className="h-stats" aria-label="The plan in numbers">
        <div className="stat"><b><CountUp to={FIG.withDecisions} /><span className="of"> of {FIG.christmasOrders}</span></b><span>Christmas orders on the shelf in time</span></div>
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
          <Reveal as="p" className="muted sec-lead">Six steps, run in ObjectScript on the IRIS instance that holds SCO&apos;s data. Re-plan runs them again in a few seconds.</Reveal>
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
          <Reveal as="p" className="muted sec-lead">Every time the plan is made, it is made again 33 times in worse worlds: deliveries later, damp lots lost, or both. These are the real results.</Reveal>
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
            <Reveal key={href} delay={(i % 4) * 0.05}>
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

      <footer className="h-foot">
        <span className="brand"><span className="mark" aria-hidden="true">12</span><strong>Twelve Days</strong></span>
        <span className="muted small">Built on InterSystems IRIS and Supply Chain Orchestrator. Weather data by <a href="https://open-meteo.com/" target="_blank" rel="noopener">Open-Meteo.com</a>, CC BY 4.0.</span>
        <nav className="small"><Link href="/plan">Desk</Link><Link href="/math">The math</Link><a href="#faq">FAQ</a></nav>
      </footer>
    </div>
  );
}
