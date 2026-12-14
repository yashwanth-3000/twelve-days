import Link from "next/link";

export const metadata = { title: "Page not found" };

export default function NotFound() {
  return (
    <div className="not-found">
      <span className="cal" aria-hidden="true"><i>Dec</i><b>?</b></span>
      <h1>This page is not on the plan</h1>
      <p className="muted">The address may be old. The desk and the home page are below.</p>
      <p><Link href="/" className="button">Home</Link> <Link href="/plan" className="button">The desk</Link></p>
    </div>
  );
}
