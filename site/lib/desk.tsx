"use client";
// The desk's shared state. It lives in the (desk) layout, and a layout stays mounted while the reader moves
// between its pages, so the login, the plan (fetched once) and any message on screen carry over from page to
// page instead of being read again on every page load.
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import type { Plan } from "./types";
import { setAsOf } from "./format";

export const TD = "/api/twelvedays/v1";
export const SCO_BI = "/api/SC/scbi/v1";
export const SCO_DATA = "/api/SC/scdata/v1";
const KEY = "td-auth";
const PLAN_FRESH_MS = 10_000;

export interface ApiOpts {
  method?: string; body?: unknown; blob?: boolean; allowError?: boolean;
  /** An XML document to send as the body (application/xml), such as a UBL ship notice. */
  xml?: string;
  /** Return the answer as text (an XML document) instead of reading it as JSON. */
  text?: boolean;
}
export interface Toast { id: number; text: string; bad: boolean }

interface DeskState {
  /** undefined while the browser tab's login is still being read, null when signed out. */
  auth: string | null | undefined;
  signinMessage: string;
  signIn(user: string, password: string): Promise<void>;
  signOut(message?: string): void;
  api<T = any>(path: string, opts?: ApiOpts): Promise<T>;
  plan(): Promise<Plan>;
  planData: Plan | null;
  /** Goes up by one after a re-plan; pages read their data again when it changes. */
  version: number;
  replan(): Promise<void>;
  replanning: boolean;
  toast: Toast | null;
  flash(text: string, bad?: boolean): void;
  dismiss(): void;
  printFrom: string | null;
  setPrintFrom(day: string | null): void;
}

const Ctx = createContext<DeskState | null>(null);

export function useDesk(): DeskState {
  const d = useContext(Ctx);
  if (!d) throw new Error("useDesk outside the desk");
  return d;
}

export class SignedOut extends Error { constructor() { super("not signed in"); } }

/** An answer the API refused, with its HTTP status and body (a 429 carries retryAfter). */
export class ApiError extends Error {
  constructor(message: string, public status: number, public body: any) { super(message); }
}

export const OFFLINE = "Can't reach the server. Check the connection, then try again.";

/** What the reader sees for a refused call: the API's own words when they are meant for people, else a plain line. */
function messageFor(status: number, body: any): string {
  const said = String(body?.error || body?.summary || "");
  if (said && !/^ERROR #|^\d{3}\b|<html/i.test(said)) return said.charAt(0).toUpperCase() + said.slice(1) + (/[.?]$/.test(said) ? "" : ".");
  return status >= 500 ? `The server could not answer just now (error ${status}).` : `The server refused the request (error ${status}).`;
}

/** Seconds to wait after a 429, from the body or the Retry-After header. */
export function retryAfter(e: unknown): number | null {
  return e instanceof ApiError && e.status === 429 ? Math.max(1, Math.ceil(Number(e.body?.retryAfter) || 20)) : null;
}

export function DeskProvider({ children }: { children: ReactNode }) {
  const [auth, setAuth] = useState<string | null | undefined>(undefined);
  const [signinMessage, setSigninMessage] = useState("");
  const [planData, setPlanData] = useState<Plan | null>(null);
  const [version, setVersion] = useState(0);
  const [replanning, setReplanning] = useState(false);
  const [toast, setToast] = useState<Toast | null>(null);
  const [printFrom, setPrintFrom] = useState<string | null>(null);
  const authRef = useRef<string | null>(null);
  const planRef = useRef<Promise<Plan> | null>(null);
  const planAt = useRef(0);
  const toastTimer = useRef<ReturnType<typeof setTimeout> | null>(null);

  // The login is kept in sessionStorage: this browser tab only, gone when the tab closes.
  useEffect(() => {
    const saved = sessionStorage.getItem(KEY);
    authRef.current = saved;
    setAuth(saved);
  }, []);

  const signOut = useCallback((message = "") => {
    sessionStorage.removeItem(KEY);
    authRef.current = null;
    planRef.current = null;
    setPlanData(null);
    setSigninMessage(message);
    setAuth(null);
  }, []);

  const api = useCallback(async <T,>(path: string, opts: ApiOpts = {}): Promise<T> => {
    const headers: Record<string, string> = { Authorization: "Basic " + authRef.current };
    if (opts.body) headers["Content-Type"] = "application/json";
    if (opts.xml != null) headers["Content-Type"] = "application/xml";
    let r: Response;
    try {
      r = await fetch(path, { method: opts.method || "GET", headers, body: opts.xml != null ? opts.xml : opts.body ? JSON.stringify(opts.body) : undefined });
    } catch {
      throw new ApiError(OFFLINE, 0, null);
    }
    if (r.status === 401) { signOut("Your login was not accepted. Sign in again."); throw new SignedOut(); }
    if (opts.blob && r.ok) return (await r.blob()) as T;
    if (opts.text && r.ok) return (await r.text()) as T;
    const t = await r.text();
    let body: any;
    try { body = t ? JSON.parse(t) : {}; } catch { body = { error: r.status + " " + r.statusText }; }
    if (opts.allowError) return { status: r.status, body } as T;
    if (!r.ok) {
      if (r.status === 429 && body && body.retryAfter == null) body.retryAfter = Number(r.headers.get("Retry-After")) || undefined;
      throw new ApiError(messageFor(r.status, body), r.status, body);
    }
    return body as T;
  }, [signOut]);

  const plan = useCallback(() => {
    // A decision or a supplier notice makes SCO plan again on the server, so a copy older than a few
    // seconds is read again: the Plan page then shows the plan as it stands, without a reload.
    if (!planRef.current || Date.now() - planAt.current > PLAN_FRESH_MS) {
      planAt.current = Date.now();
      planRef.current = api<Plan>(TD + "/plan").then((p) => { setAsOf(p.asOf); setPlanData(p); return p; });
      planRef.current.catch(() => { planRef.current = null; });
    }
    return planRef.current;
  }, [api]);

  const signIn = useCallback(async (user: string, password: string) => {
    const token = btoa(user + ":" + password);
    let r: Response;
    try { r = await fetch(TD + "/plan", { headers: { Authorization: "Basic " + token } }); } catch { throw new Error(OFFLINE); }
    if (!r.ok) throw new Error(r.status === 401 ? "User or password not accepted." : `The server could not answer just now (error ${r.status}).`);
    sessionStorage.setItem(KEY, token);
    authRef.current = token;
    const p = (await r.json()) as Plan;
    setAsOf(p.asOf);
    planRef.current = Promise.resolve(p);
    planAt.current = Date.now();
    setPlanData(p);
    setSigninMessage("");
    setAuth(token);
  }, []);

  const flash = useCallback((text: string, bad = false) => {
    if (toastTimer.current) clearTimeout(toastTimer.current);
    setToast({ id: Date.now(), text, bad });
    // Problems stay longer, and every message has a close button and closes on Escape.
    toastTimer.current = setTimeout(() => setToast(null), bad ? 15000 : 6000);
  }, []);
  const dismiss = useCallback(() => { if (toastTimer.current) clearTimeout(toastTimer.current); setToast(null); }, []);

  const replan = useCallback(async () => {
    setReplanning(true);
    flash("Planning again from the current SCO data…");
    try {
      const r = await api<{ summary: { withDecisions: number; christmasOrders: number } }>(TD + "/plan/refresh", { method: "POST" });
      planRef.current = null;
      await plan();
      setVersion((v) => v + 1);
      flash("Plan updated: " + r.summary.withDecisions + " of " + r.summary.christmasOrders + " Christmas orders on the shelf in time.");
    } catch (e: any) {
      const wait = retryAfter(e);
      if (wait) flash(`Planned a moment ago; try again in ${wait} s.`);
      else if (!(e instanceof SignedOut)) flash("Re-planning failed. " + e.message, true);
    } finally {
      setReplanning(false);
    }
  }, [api, plan, flash]);

  const value = useMemo<DeskState>(() => ({
    auth, signinMessage, signIn, signOut, api, plan, planData, version, replan, replanning, toast, flash, dismiss, printFrom, setPrintFrom,
  }), [auth, signinMessage, signIn, signOut, api, plan, planData, version, replan, replanning, toast, flash, dismiss, printFrom]);

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

/** Runs a load when the page opens and again after a re-plan. Keeps the last data on screen while a new load runs. */
export function useLoad<T>(load: () => Promise<T>, deps: unknown[] = []) {
  const { version } = useDesk();
  const [tries, setTries] = useState(0);
  const [state, setState] = useState<{ data?: T; error?: string; loading: boolean }>({ loading: true });
  const retry = useCallback(() => setTries((n) => n + 1), []);
  useEffect(() => {
    let live = true;
    setState((s) => ({ ...s, loading: true, error: undefined }));
    load().then(
      (data) => { if (live) setState({ data, loading: false }); },
      (e) => { if (live && !(e instanceof SignedOut)) setState((s) => ({ ...s, error: e.message, loading: false })); },
    );
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [version, tries, ...deps]);
  return { ...state, retry };
}
