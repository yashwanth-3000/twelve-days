"""Checks the humidity feature end to end against an answer worked out independently from the
recorded weather (weather-replay/), our own data files (data/) and productInventory.csv.

It checks GET /api/twelvedays/v1/humidity, the SCO Issues raised for it, the two humidity KPIs,
that a refresh really runs (the weather is received again) and that it updates the same Issues
instead of adding new ones.

Usage: python3 tests/check_humidity.py <dataset dir> [base url]
"""
import base64
import csv
import json
import math
import os
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta

DATASET = sys.argv[1]
DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "data")
BASE = sys.argv[2] if len(sys.argv) > 2 else "http://localhost:52773"
# The login the checks sign in with: IRIS_USER / IRIS_PASSWORD, or the image's SuperUser / SYS.
AUTH = "Basic " + base64.b64encode((os.environ.get("IRIS_USER", "SuperUser") + ":" + os.environ.get("IRIS_PASSWORD", "SYS")).encode()).decode()
START = datetime(2026, 12, 11, 6)
END = START + timedelta(hours=96)
SHIFT = timedelta(days=360)
MIN_HOURS = 3
failures = []


def call(method, path):
    req = urllib.request.Request(BASE + path, method=method, headers={"Authorization": AUTH})
    try:
        with urllib.request.urlopen(req) as resp:
            return resp.status, json.load(resp)
    except urllib.error.HTTPError as err:
        return err.code, json.load(err)


def check(name, got, want):
    ok = got == want
    print(f"{'PASS' if ok else 'FAIL'}  {name}: {got}" + ("" if ok else f" (expected {want})"))
    if not ok:
        failures.append(name)


def rh(dew, temp):
    es = lambda t: 6.112 * math.exp(17.62 * t / (243.12 + t))
    return int(round(min(100.0, 100.0 * es(dew) / es(temp))))


def read_csv(path, encoding="utf-8"):
    with open(path, newline="", encoding=encoding) as f:
        return list(csv.DictReader(f))


def damp_stretch(values, limit):
    """True if the humidity is above limit for at least MIN_HOURS hours in a row."""
    run = 0
    for v in values:
        run = run + 1 if v > limit else 0
        if run >= MIN_HOURS:
            return True
    return False


def expected(first=START):
    """Per zone, over [first, END). The API window starts at START; the cube and KPIs also hold
    the MIN_HOURS hours before it, so a damp stretch already under way is seen."""
    weather = json.load(open("weather-replay/harrisburg-2025-12-16.json"))["hourly"]
    hours = [(datetime.fromisoformat(t) + SHIFT, dp) for t, dp in zip(weather["time"], weather["dew_point_2m"])]
    hours = [(h, dp) for h, dp in hours if first <= h < END and dp is not None]
    limits = {r["productId"]: int(r["maxHumidity"]) for r in read_csv(os.path.join(DATA, "humidity-limits.csv"))}
    stock = {r["id"]: (r["ProductId"], float(r["Quantity"]), r["ExpirationDate"][:10])
             for r in read_csv(f"{DATASET}/productInventory.csv", "utf-8-sig")}
    in_zone = {}
    for r in read_csv(os.path.join(DATA, "lot-zones.csv")):
        part, qty, expires = stock[r["lotUid"]]
        # A lot already expired on the snapshot day is not at risk: it cannot ship anyway.
        if qty > 0 and expires >= f"{START:%Y-%m-%d}":
            in_zone.setdefault(r["zone"], []).append(limits[part])
    out = {}
    for z in read_csv(os.path.join(DATA, "warehouse-zones.csv")):
        zone, temp = z["zone"], float(z["winterTempC"])
        series = []
        for h, dp in hours:
            value = rh(dp, temp)
            if zone == "CLIMATE":
                value = min(value, 50)
            series.append((h, value, sum(1 for lim in in_zone.get(zone, []) if value > lim)))
        peak = max(v for _, v, _ in series)
        risky = [s for s in series if s[2] > 0]
        run, issue_start = [], None
        for h, _, n in series + [(None, 0, 0)]:
            if n:
                run.append(h)
                continue
            if len(run) >= MIN_HOURS:
                issue_start = run[0]
                break
            run = []
        out[zone] = {
            "peak": peak,
            "hoursAtRisk": len(risky),
            "lotsAtRisk": sum(1 for lim in in_zone.get(zone, []) if damp_stretch([v for _, v, _ in series], lim)),
            "issue": f"HUMIDITY-{zone}-{issue_start:%Y%m%d}" if issue_start else None,
        }
    return out


want = expected()

status, report = call("GET", "/api/twelvedays/v1/humidity")
check("GET /humidity status", status, 200)
check("forecast window", (report["from"], report["to"]), ("2026-12-11 06:00", "2026-12-15 06:00"))
check("outdoor hours in window", len(report["outdoor"]), 96)
zones = {z["zone"]: z for z in report["zones"]}
check("zones", sorted(zones), sorted(want))
for zone, w in want.items():
    z = zones[zone]
    check(f"{zone} peak humidity", z["peakHumidity"], w["peak"])
    check(f"{zone} hours at risk", z["hoursAtRisk"], w["hoursAtRisk"])
    check(f"{zone} lots at risk", len(z["lotsAtRisk"]), w["lotsAtRisk"])
    check(f"{zone} open issue", z["issue"] and z["issue"]["uid"], w["issue"])

status, issues = call("GET", "/api/SC/scdata/v1/issues")
check("GET SCO issues status", status, 200)
items = issues if isinstance(issues, list) else issues.get("items", issues.get("data", []))
ours = {i["uid"]: i for i in items if i["uid"].startswith("HUMIDITY-")}
check("humidity issues in SCO", sorted(ours), sorted(w["issue"] for w in want.values() if w["issue"]))
check("all open", sorted({i["status"] for i in ours.values()}), ["open"])

want_kpi = expected(START - timedelta(hours=MIN_HOURS))
for kpi, key in (("ZoneHumidityPeak", "peak"), ("ZoneHoursAtRisk", "hoursAtRisk")):
    status, values = call("GET", f"/api/SC/scbi/v1/kpi/values/{kpi}?expandDimension=zone")
    check(f"KPI {kpi} answers", status, 200)
    check(f"KPI {kpi} by zone", {v["label"]: v["value"] for v in values.get("values", [])},
          {z: w[key] for z, w in want_kpi.items()})

status, _ = call("GET", "/api/twelvedays/v1/humidity?location=NOWHERE")
check("unknown location returns 404", status, 404)

received = report["receivedAt"]
status, _ = call("POST", "/api/twelvedays/v1/humidity/refresh")
check("POST /humidity/refresh status", status, 202)
for _ in range(30):
    time.sleep(1)
    status, again = call("GET", "/api/twelvedays/v1/humidity")
    if again["receivedAt"] != received:
        break
check("refresh received the weather again", again["receivedAt"] != received, True)

# The production plans again after storing the weather (zones, cubes, plan, Issues). Waiting for that
# plan leaves nothing running behind this check, so the next check plans from settled data.
for _ in range(300):
    status, plan = call("GET", "/api/twelvedays/v1/plan")
    if status == 200 and (plan.get("plannedAt") or "") >= again["receivedAt"]:
        break
    time.sleep(1)
check("the plan was made again after the new weather", (plan.get("plannedAt") or "") >= again["receivedAt"], True)
time.sleep(2)
status, issues = call("GET", "/api/SC/scdata/v1/issues")
items = issues if isinstance(issues, list) else issues.get("items", issues.get("data", []))
check("no duplicate issues after refresh",
      sorted(i["uid"] for i in items if i["uid"].startswith("HUMIDITY-")), sorted(ours))

print()
print("All checks passed" if not failures else f"{len(failures)} check(s) failed: {', '.join(failures)}")
sys.exit(1 if failures else 0)
