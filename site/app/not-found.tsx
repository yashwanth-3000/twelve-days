import Link from "next/link";
import { Mark } from "@/components/mark";

export const metadata = { title: "Page not found" };

export default function NotFound() {
  return (
    <div className="not-found-page">
      <header className="top">
        <div className="top-inner">
          <Link className="brand" href="/"><Mark /><strong>Twelve Days</strong></Link>
        </div>
      </header>
      <main className="not-found">
        <span className="cal" aria-hidden="true"><i>Dec</i><b>?</b></span>
        <h1>This page is not on the plan</h1>
        <p className="muted">The address may be old. The desk and the home page are below.</p>
        <p className="actions"><Link href="/" className="button">Home</Link><Link href="/plan" className="button">The desk</Link></p>
      </main>
    </div>
  );
}
