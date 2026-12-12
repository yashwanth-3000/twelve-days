"""Checks the packing plan against a plan worked out independently from the raw contest CSV files.

Rules (as the README states them):
  - Open baskets = units left on lines of Open/PartialShip sales orders. Christmas orders are those
    with a requested delivery day on or before 24 Dec.
  - Baskets are taken by requested delivery day, then order placed day; none is packed before the
    requested ship day (with the ship-early decision, a Christmas basket may be packed from
    24 Dec minus the transit days). A basket packs only when all its parts are there: lots with more
    than 21 days left on the pack day, first expiring first, then inbound in arrival order
    (in-transit shipments on max(today, ETA), open purchase order remainders on max(today, requested
    delivery day)).
  - Daily capacity = median baskets shipped per ship day in the history; closed 25 Dec and 1 Jan.
  - On the shelf = last basket's pack day + the longest transit seen in the history.
  - Stress test: every receipt as late as its supplier has ever been (delivered vs ETA).

It also checks the decision Issues in SCO, that planning again changes no Issue, that an Issue a
person closed stays closed, and the Christmas KPI.

Usage: python3 tests/check_plan.py <dataset dir> [base url]
"""
import base64
import csv
import json
import math
import statistics
import sys
import urllib.request
from collections import defaultdict
from datetime import date, timedelta

DATASET = sys.argv[1]
BASE = sys.argv[2] if len(sys.argv) > 2 else "http://localhost:52773"
AUTH = "Basic " + base64.b64encode(b"SuperUser:SYS").decode()
TODAY, EVE, END, MARGIN = date(2026, 12, 11), date(2026, 12, 24), date(2027, 1, 31), 21
CLOSED = {date(2026, 12, 25), date(2027, 1, 1)}
failures = []


def rows(name):
    with open(f"{DATASET}/{name}.csv", newline="", encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))


def call(method, path, body=None):
    req = urllib.request.Request(BASE + path, method=method, headers={"Authorization": AUTH, "Content-Type": "application/json"},
                                 data=json.dumps(body).encode() if body is not None else None)
    try:
        with urllib.request.urlopen(req) as resp:
            text = resp.read()
            return resp.status, json.loads(text) if text else None
    except urllib.error.HTTPError as e:
        return e.code, None


def check(name, got, want):
    ok = got == want
    print(f"{'PASS' if ok else 'FAIL'}  {name}: {got}" + ("" if ok else f" (expected {want})"))
    if not ok:
        failures.append(name)


d = lambda s: date.fromisoformat(s[:10]) if s else None

# ---- inputs, from the CSV files
bom = defaultdict(dict)
for r in rows("BOM"):
    bom[r["ProductId"]][r["ItemId"]] = float(r["Quantity"])
orders = {r["ID"]: r for r in rows("salesOrders")}
sold = defaultdict(float)
for r in rows("salesShipmentLines"):
    sold[r["OrderLineId"]] += float(r["Quantity"])
baskets = []
for r in rows("salesOrderLines"):
    o = orders[r["OrderId"]]
    if o["Status"] in ("Open", "PartialShip"):
        for unit in range(int(round(float(r["Quantity"]) - sold[r["ID"]]))):
            baskets.append({"key": (r["ID"], unit), "order": o["ID"], "customer": o["CustomerId"], "product": r["ProductId"],
                            "value": float(r["Value"]) / float(r["Quantity"]), "placed": d(o["PlacedDate"]),
                            "shipBy": d(o["RequestShipDate"]), "wanted": d(o["RequestedDeliveryDate"]),
                            "promised": d(o["CommittedDeliveryDate"])})
lots = [(d(r["ExpirationDate"]), r["id"], r["ProductId"], float(r["Quantity"])) for r in rows("productInventory") if float(r["Quantity"]) > 0]
shipments = {r["ID"]: r for r in rows("supplyShipments")}
receipts, po_shipped = [], defaultdict(float)
for r in rows("supplyShipmentLines"):
    po_shipped[r["OrderLineId"]] += float(r["Quantity"])
    s = shipments[r["ShipmentId"]]
    if not s["DeliveryDate"]:
        receipts.append({"id": s["ID"], "supplier": s["SupplierId"], "part": r["ProductId"], "qty": float(r["Quantity"]), "due": d(s["ETA"])})
pos = {r["ID"]: r for r in rows("purchaseOrders")}
for r in rows("purchaseOrderLines"):
    o = pos[r["OrderId"]]
    left = float(r["Quantity"]) - po_shipped[r["ID"]]
    if o["Status"] in ("Open", "PartialShip") and left > 0:
        receipts.append({"id": o["ID"], "supplier": o["SupplierId"], "part": r["ProductId"], "qty": left, "due": d(o["RequestedDeliveryDate"])})
worst = defaultdict(int)
for s in shipments.values():
    if s["DeliveryDate"]:
        worst[s["SupplierId"]] = max(worst[s["SupplierId"]], (d(s["DeliveryDate"]) - d(s["ETA"])).days)
sales_ships = rows("salesShipments")
transit = max((d(s["DeliveryDate"]) - d(s["ShipDate"])).days for s in sales_ships if s["DeliveryDate"])
ship_day = {s["ID"]: d(s["ShipDate"]) for s in sales_ships}
per_day = defaultdict(float)
for r in rows("salesShipmentLines"):
    if float(r["Quantity"]) > 0:
        per_day[ship_day[r["ShipmentId"]]] += float(r["Quantity"])
capacity = int(statistics.median(per_day.values()))


def plan(ship_early, slip_all=False, until=END, lose=()):
    stock = defaultdict(list)
    for e, uid, p, n in sorted(lots):
        if uid not in lose:
            stock[p].append([e, n])
    inbound = defaultdict(list)
    for r in receipts:
        late = worst[r["supplier"]] if slip_all else 0
        inbound[r["part"]].append([max(TODAY, r["due"] + timedelta(days=late)), r["id"], r["qty"]])
    for p in inbound:
        inbound[p].sort()
    queue = sorted(baskets, key=lambda b: (b["wanted"], b["placed"], b["key"]))
    start = {}
    for b in queue:
        s = max(TODAY, b["shipBy"])
        if ship_early and b["wanted"] <= EVE:
            s = max(TODAY, min(s, EVE - timedelta(days=transit)))
        start[b["key"]] = s
    packed, x = {}, TODAY
    while x <= until:
        room = 0 if x in CLOSED else capacity
        for b in queue:
            if room == 0:
                break
            if b["key"] in packed or start[b["key"]] > x:
                continue
            fresh = x + timedelta(days=MARGIN)
            have = lambda p: sum(n for e, n in stock[p] if e > fresh) + sum(r[2] for r in inbound[p] if r[0] <= x)
            if all(have(p) >= n - 1e-9 for p, n in bom[b["product"]].items()):
                for p, n in bom[b["product"]].items():
                    for lot in stock[p]:
                        if lot[0] > fresh:
                            t = min(n, lot[1]); lot[1] -= t; n -= t
                    for r in inbound[p]:
                        if r[0] <= x:
                            t = min(n, r[2]); r[2] -= t; n -= t
                packed[b["key"]] = x
                room -= 1
        x += timedelta(days=1)
    return packed


by_order = defaultdict(list)
for b in baskets:
    by_order[b["order"]].append(b)


def on_shelf(packed, oid):
    days = [packed.get(b["key"]) for b in by_order[oid]]
    return None if None in days else max(days) + timedelta(days=transit)


as_is, decided = plan(False), plan(True)
christmas = [o for o, bs in by_order.items() if bs[0]["wanted"] <= EVE]
want = {}
for oid, bs in by_order.items():
    on, don = on_shelf(as_is, oid), on_shelf(decided, oid)
    if bs[0]["wanted"] > EVE:
        outcome = "AfterChristmas"
    elif on and on <= EVE:
        outcome = "OnShelf"
    elif don and don <= EVE:
        outcome = "ShipEarly"
    else:
        outcome = "Misses"
    want[oid] = {"outcome": outcome, "onShelf": on and on.isoformat(), "decidedOnShelf": don and don.isoformat(),
                 "repromise": bs[0]["wanted"] <= EVE and bs[0]["promised"] > EVE and don is not None and don <= EVE}
stressed = plan(True, slip_all=True, until=EVE - timedelta(days=transit))

# Damp lots: a lot is lost when its zone's forecast peak goes above its part's humidity limit.
status, humidity = call("GET", "/api/twelvedays/v1/humidity")
peak = {z["zone"]: z["peakHumidity"] for z in humidity["zones"]}
with open("data/humidity-limits.csv", newline="") as f:
    limit = {r["productId"]: int(r["maxHumidity"]) for r in csv.DictReader(f)}
with open("data/lot-zones.csv", newline="") as f:
    damp = {r["lotUid"] for r in csv.DictReader(f) if peak[r["zone"]] > limit[r["productId"]]}
damp_plan = plan(True, until=EVE - timedelta(days=transit), lose=damp)
both_plan = plan(True, slip_all=True, until=EVE - timedelta(days=transit), lose=damp)
in_time = lambda run: sum(1 for o in christmas if (lambda on: on is not None and on <= EVE)(on_shelf(run, o)))

# ---- compare
status, _ = call("POST", "/api/twelvedays/v1/plan/refresh")
check("POST /plan/refresh status", status, 200)
status, report = call("GET", "/api/twelvedays/v1/plan")
check("GET /plan status", status, 200)
s = report["summary"]
check("measured transit days", s["transitDays"], transit)
check("measured daily capacity", s["capacity"], capacity)
check("worst supplier lateness", s["worstSlip"], dict(worst))
check("Christmas orders", s["christmasOrders"], len(christmas))
check("Christmas orders promised by Christmas Eve", s["asPromised"], sum(1 for o in christmas if by_order[o][0]["promised"] <= EVE))
check("on the shelf in time, as the orders stand", s["plan"], sum(1 for w in want.values() if w["outcome"] == "OnShelf"))
check("on the shelf in time, with the decisions", s["withDecisions"],
      sum(1 for w in want.values() if w["outcome"] in ("OnShelf", "ShipEarly")))
check("orders to ship early", s["shipEarly"], sum(1 for w in want.values() if w["outcome"] == "ShipEarly"))
check("orders to re-promise", s["repromise"], sum(1 for w in want.values() if w["repromise"]))
check("stress test: every supplier at its worst", s["stress"]["suppliersAtWorst"], in_time(stressed))
check("stress test: lots in damp zones", (s["stress"]["dampLots"], s["stress"]["dampLotsLost"]), (len(damp), in_time(damp_plan)))
check("stress test: both", s["stress"]["both"], in_time(both_plan))
got = {o["salesOrderId"]: o for o in report["orders"]}
check("open orders planned", len(got), len(by_order))
wrong = [oid for oid, w in want.items()
         if (got[oid]["outcome"], got[oid]["onShelf"], got[oid]["decidedOnShelf"], got[oid]["repromise"])
         != (w["outcome"], w["onShelf"], w["decidedOnShelf"], w["repromise"])]
check("orders whose outcome, shelf days or re-promise differ", wrong[:5], [])
packed_today = sum(1 for k, x in decided.items() if x == TODAY)
check("baskets to pack today", next(x["baskets"] for x in report["days"] if x["day"] == TODAY.isoformat()), packed_today)

# ---- decisions in SCO
status, issues = call("GET", "/api/SC/scdata/v1/issues")
plan_issues = {i["uid"]: i for i in issues if i["uid"].startswith("PLAN-")}
customers = {by_order[o][0]["customer"] for o, w in want.items() if w["repromise"]}
check("re-promise Issues, one per customer", sorted(u for u in plan_issues if u.startswith("PLAN-REPROMISE-")),
      sorted(f"PLAN-REPROMISE-{c}" for c in customers))
check("ship-early Issues, one per order", sorted(u for u in plan_issues if u.startswith("PLAN-SHIPEARLY-")),
      sorted(f"PLAN-SHIPEARLY-{o}" for o, w in want.items() if w["outcome"] == "ShipEarly"))
status, again = call("POST", "/api/twelvedays/v1/plan/refresh")
check("planning again changes no Issue", {k: v for k, v in again["issues"].items() if v}, {})
early = sorted(u for u in plan_issues if u.startswith("PLAN-SHIPEARLY-"))[0]
call("POST", f"/api/SC/scbi/v1/closeissue/{early}", {"comment": "Packed this one by hand"})
status, again = call("POST", "/api/twelvedays/v1/plan/refresh")
check("an Issue a person closed stays closed", again["issues"]["kept closed"], [early])
status, _ = call("PUT", f"/api/SC/scdata/v1/issues/{early}", {**plan_issues[early], "status": "open"})
check("reopened for the next run", status in (200, 201), True)

# ---- KPI
status, kpi = call("GET", "/api/SC/scbi/v1/kpi/values/ChristmasOrdersOnShelf?expandDimension=customer")
names = {r["ID"]: r["Name"] for r in rows("customers")}
per_customer = defaultdict(lambda: [0, 0])
for o in christmas:
    c = per_customer[names[by_order[o][0]["customer"]]]
    c[1] += 1
    c[0] += 1 if want[o]["outcome"] == "OnShelf" else 0
check("KPI ChristmasOrdersOnShelf by customer", {v["label"]: v["value"] for v in kpi["values"]},
      {c: math.ceil(100 * a / b) for c, (a, b) in per_customer.items()})

print()
print("All checks passed" if not failures else f"{len(failures)} check(s) failed: {', '.join(failures)}")
sys.exit(1 if failures else 0)
