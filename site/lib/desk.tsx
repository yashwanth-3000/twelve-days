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

export interface ApiOpts { method?: string; body?: unknown; blob?: boolean; allowError?: boolean }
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
    const r = await fetch(path, { method: opts.method || "GET", headers, body: opts.body ? JSON.stringify(opts.body) : undefined });
    if (r.status === 401) { signOut("Your login was not accepted. Sign in again."); throw new SignedOut(); }
    if (opts.blob && r.ok) return (await r.blob()) as T;
    const t = await r.text();
    let body: any;
    try { body = t ? JSON.parse(t) : {}; } catch { body = { error: r.status + " " + r.statusText }; }
    if (opts.allowError) return { status: r.status, body } as T;
    if (!r.ok) throw new Error(body.error || body.summary || r.status + " " + r.statusText);
    return body as T;
  }, [signOut]);

  const plan = useCallback(() => {
    if (!planRef.current) {
      planRef.current = api<Plan>(TD + "/plan").then((p) => { setAsOf(p.asOf); setPlanData(p); return p; });
      planRef.current.catch(() => { planRef.current = null; });
    }
    return planRef.current;
  }, [api]);

  const signIn = useCallback(async (user: string, password: string) => {
    const token = btoa(user + ":" + password);
    const r = await fetch(TD + "/plan", { headers: { Authorization: "Basic " + token } });
    if (!r.ok) throw new Error(r.status === 401 ? "User or password not accepted." : "The server answered " + r.status + ".");
    sessionStorage.setItem(KEY, token);
    authRef.current = token;
    const p = (await r.json()) as Plan;
    setAsOf(p.asOf);
    planRef.current = Promise.resolve(p);
    setPlanData(p);
    setSigninMessage("");
    setAuth(token);
  }, []);

  const flash = useCallback((text: string, bad = false) => {
    if (toastTimer.current) clearTimeout(toastTimer.current);
    setToast({ id: Date.now(), text, bad });
    if (!bad) toastTimer.current = setTimeout(() => setToast(null), 6000);
  }, []);
  const dismiss = useCallback(() => setToast(null), []);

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
      if (!(e instanceof SignedOut)) flash("Re-planning failed: " + e.message, true);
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
  const [state, setState] = useState<{ data?: T; error?: string; loading: boolean }>({ loading: true });
  useEffect(() => {
    let live = true;
    setState((s) => ({ ...s, loading: true, error: undefined }));
    load().then(
      (data) => { if (live) setState({ data, loading: false }); },
      (e) => { if (live && !(e instanceof SignedOut)) setState((s) => ({ ...s, error: e.message, loading: false })); },
    );
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [version, ...deps]);
  return state;
}
