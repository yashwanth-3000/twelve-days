"""Checks the web pages: every page and the files it loads are served to anyone, as UTF-8, at its clean
address; the data behind them only with a login; and every API call the pages make answers.

Usage: python3 tests/check_web.py [base url]
"""
import base64
import os
import re
import sys
import urllib.request

BASE = sys.argv[1] if len(sys.argv) > 1 else "http://localhost:52773"
# The login the checks sign in with: IRIS_USER / IRIS_PASSWORD, or the image's SuperUser / SYS.
AUTH = "Basic " + base64.b64encode((os.environ.get("IRIS_USER", "SuperUser") + ":" + os.environ.get("IRIS_PASSWORD", "SYS")).encode()).decode()
PAGES = ["", "plan", "decisions", "suppliers", "lots", "humidity", "notices", "math", "print"]
failures = []


def fetch(path, auth=True, method="GET"):
    req = urllib.request.Request(BASE + path, method=method, headers={"Authorization": AUTH} if auth else {})
    try:
        with urllib.request.urlopen(req) as resp:
            return resp.status, resp.headers, resp.read()
    except urllib.error.HTTPError as e:
        return e.code, e.headers, e.read()


def check(name, got, want):
    ok = got == want
    print(f"{'PASS' if ok else 'FAIL'}  {name}: {got}" + ("" if ok else f" (expected {want})"))
    if not ok:
        failures.append(name)


assets = set()
for page in PAGES:
    path = "/twelvedays/" + (page + "/" if page else "")
    status, headers, body = fetch(path, auth=False)
    check(f"{path} served without a login", status, 200)
    check(f"{path} is UTF-8 HTML", headers.get("Content-Type", "").lower(), "text/html; charset=utf-8")
    check(f"{path} is checked again on every load", headers.get("Cache-Control"), "no-cache")
    body.decode("utf-8")  # raises if the page is not valid UTF-8
    check(f"{path} holds no data", b"SuperUser" in body or b"christmasOrders" in body, False)
    assets.update(re.findall(rb'(?:src|href)="(/twelvedays/_next/static/[^"?#]+)"', body))
    # A link from one page to the next loads that page's payload instead of the whole page.
    if page:
        status, headers, _ = fetch(path + "index.txt", auth=False)
        check(f"{path}index.txt payload served", (status, headers.get("Content-Type", "").split(";")[0]), (200, "text/plain"))

check("pages load scripts, styles and fonts", len(assets) > 5, True)
for asset in sorted(assets):
    status, headers, body = fetch(asset.decode(), auth=False)
    if status != 200 or not body or "immutable" not in headers.get("Cache-Control", ""):
        check(f"{asset.decode()} served and cached", (status, headers.get("Cache-Control")), (200, "public, max-age=31536000, immutable"))
check(f"{len(assets)} build files served and cached for a year", True, True)

status, headers, body = fetch("/twelvedays/no-such-page/", auth=False)
check("unknown page answers 404 with the not-found page", (status, b"not on the plan" in body), (404, True))
for path in ["/twelvedays/..%2fweb.old/index.html", "/twelvedays/_next/../../web/index.html", "/twelvedays/a%00b"]:
    check(f"{path} refused", fetch(path, auth=False)[0] in (400, 404), True)
check("plan data refused without a login", fetch("/api/twelvedays/v1/plan", auth=False)[0], 401)
check("SCO Issues refused without a login", fetch("/api/SC/scdata/v1/issues", auth=False)[0], 401)

# The calls the pages make, read from the built scripts so the list cannot drift from the code.
code = b"".join(fetch(a.decode(), auth=False)[2] for a in assets if a.endswith(b".js")).decode("utf-8", "replace")
kpis = re.search(r'\["ChristmasOrdersOnShelf"[^\]]*\]', code)
check("the KPI list is in the build", kpis is not None, True)
calls = ["/api/twelvedays/v1/plan", "/api/twelvedays/v1/plan/day/2026-12-14", "/api/twelvedays/v1/humidity", "/api/twelvedays/v1/decisions",
         "/api/twelvedays/v1/lots/next/PART008?shipDate=2026-12-11&minDays=21", "/api/SC/scdata/v1/issues",
         "/api/SC/scdata/v1/products", "/api/SC/scbi/v1/kpi/values/SupplierOnTimeDelivery?expandDimension=supplier",
         "/api/twelvedays/v1/plan/sheet?sections=scoreboard,days&from=2026-12-11&days=1", "/api/twelvedays/v1/ubl",
         "/api/twelvedays/v1/ubl/sample"]
for name in re.findall(r'"(\w+)"', kpis.group(0) if kpis else ""):
    calls += [f"/api/SC/scbi/v1/kpi/definitions/{name}", f"/api/SC/scbi/v1/kpi/values/{name}"]
bad = [c for c in calls if fetch(c)[0] != 200]
check(f"API calls the pages make ({len(calls)})", bad, [])

print()
# The public home page cannot call the APIs, so its figures are written into the build. They must
# still be what the plan works out from the data as installed.
import json, os
figures = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "site", "lib", "figures.ts")
if os.path.exists(figures):
    src = open(figures, encoding="utf-8").read()
    summary = json.loads(fetch("/api/twelvedays/v1/plan")[2])["summary"]
    def baked(key):
        m = re.search(r"\b" + key + r": (\[[^\]]*\]|\d+)", src)
        return json.loads(m.group(1)) if m else None
    for key in ["christmasOrders", "asPromised", "plan", "withDecisions", "shipEarly", "repromise", "capacity", "transitDays"]:
        check(f"home page {key} matches the plan", baked(key), summary[key])
    for key in ["suppliersAtWorst", "dampLotsLost", "both", "dampLots", "holdsUpTo", "lateBy", "lateByDamp"]:
        check(f"home page stress {key} matches the plan", baked(key), summary["stress"][key])
    check("home page worst slip matches the plan", baked("worstSlip"), max(summary["worstSlip"].values()))
    humidity = json.loads(fetch("/api/twelvedays/v1/humidity")[2])
    zones = [(n, int(p), int(h), int(l)) for n, p, h, l in
             re.findall(r'\{ name: "([^"]+)", peak: (\d+), hours: (\d+), lots: (\d+) \}', src)]
    check("home page zones match the humidity API", sorted(zones),
          sorted((z["name"], z["peakHumidity"], z["hoursAtRisk"], len(z["lotsAtRisk"])) for z in humidity["zones"]))

print("All checks passed" if not failures else f"{len(failures)} check(s) failed: {', '.join(failures)}")
sys.exit(1 if failures else 0)
