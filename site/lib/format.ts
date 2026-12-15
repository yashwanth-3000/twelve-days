// Number and date formats used on every page: one place, so "$1,234" and "Thu 14 Jan" read the same everywhere.
export const NDASH = "–";
export const MIDDOT = "·";

export function num(v: number | string | null | undefined, digits = 0): string {
  if (v == null || v === "") return NDASH;
  return Number(v).toLocaleString("en-US", { maximumFractionDigits: digits, minimumFractionDigits: digits });
}
export const usd = (v: number | null | undefined) => (v == null ? NDASH : "$" + num(v, 0));

/** A share as a percentage: whole when it is whole, else to one decimal (89.5%). */
export function pctText(v: number | null | undefined): string {
  if (v == null) return NDASH;
  const r = Math.round(Number(v) * 10) / 10;
  return num(r, r % 1 ? 1 : 0) + "%";
}

export function parseDay(s: string): Date {
  const p = String(s).slice(0, 10).split("-");
  return new Date(+p[0], +p[1] - 1, +p[2]);
}

let asOf = "2026-12-11";
export function setAsOf(day: string) { asOf = day; }

/** "Thu 14 Jan"; dates more than about six months from the data's day also get their year. */
export function dayName(s: string | null | undefined, withWeekday = true): string {
  if (!s) return NDASH;
  const d = parseDay(s);
  const o: Intl.DateTimeFormatOptions = withWeekday ? { weekday: "short", day: "numeric", month: "short" } : { day: "numeric", month: "short" };
  if (Math.abs(d.getTime() - parseDay(asOf).getTime()) > 180 * 864e5) o.year = "numeric";
  return d.toLocaleDateString("en-GB", o).replace(",", "");
}

export const shortId = (uid: string) => String(uid).slice(0, 8);

/** "Mon 11 Jan 2027": always with the year, for expiry dates. */
export function dayYear(s: string | null | undefined): string {
  if (!s) return NDASH;
  return parseDay(s).toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "short", year: "numeric" }).replace(",", "");
}

/** "1 lot", "3 lots". */
export const plural = (n: number, one: string, many = one + "s") => num(n) + " " + (n === 1 ? one : many);

/** Warehouse hours (Harrisburg PA) are given in America/New_York local time. */
export const TZ = "ET";
