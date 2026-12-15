"""Checks every Twelve Days Business KPI against values worked out independently from the raw
contest CSV files, per dimension member, through SCO's own KPI API.

Usage: python3 tests/check_kpis.py <dataset dir> [base url]
"""
import base64
import os
import csv
import json
import time
import math
import sys
import urllib.request
import urllib.error
from collections import defaultdict
from datetime import date, timedelta

DATASET = sys.argv[1]
BASE = sys.argv[2] if len(sys.argv) > 2 else "http://localhost:52773"
# The login the checks sign in with: IRIS_USER / IRIS_PASSWORD, or the image's SuperUser / SYS.
AUTH = "Basic " + base64.b64encode((os.environ.get("IRIS_USER", "SuperUser") + ":" + os.environ.get("IRIS_PASSWORD", "SYS")).encode()).decode()
ASOF = date(2026, 12, 11)
failures = []


def rows(name):
    with open(f"{DATASET}/{name}", newline="", encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))


def kpi(name, dimension=None):
    path = f"/api/SC/scbi/v1/kpi/values/{name}" + (f"?expandDimension={dimension}" if dimension else "")
    req = urllib.request.Request(BASE + path, headers={"Authorization": AUTH})
    # In the first minutes after a fresh start SCO's KPI API has answered 500 once while the instance
    # was still settling; a server error is asked again, a wrong value still fails.
    for attempt in range(5):
        try:
            with urllib.request.urlopen(req) as resp:
                return {v["label"]: v for v in json.load(resp)["values"]}
        except urllib.error.HTTPError as e:
            if e.code < 500 or attempt == 4:
                raise
            time.sleep(6)


def check(name, got, want):
    ok = got == want
    print(f"{'PASS' if ok else 'FAIL'}  {name}: {got}" + ("" if ok else f" (expected {want})"))
    if not ok:
        failures.append(name)


def check_raw(name, values, want, ndigits=2):
    """want: label -> number. Missing labels in the KPI count as 0."""
    for label, number in sorted(want.items()):
        got = values.get(label, {}).get("value", 0)
        check(f"{name} [{label}]", round(float(got), ndigits), round(number, ndigits))


def check_pct(name, values, want):
    """want: label -> (part, whole). SCO rounds percentages up to a whole number."""
    for label, (part, whole) in sorted(want.items()):
        v = values.get(label, {})
        details = v.get("details", {})
        check(f"{name} [{label}] raw/base",
              (round(float(details.get("rawValue", 0)), 2), round(float(details.get("baseValue", 0)), 2)),
              (round(part, 2), round(whole, 2)))
        check(f"{name} [{label}] value", v.get("value"), math.ceil(round(100 * part / whole, 6)))


day = lambda s: s[:10]
names = {r["ID"]: r["Name"] for r in rows("suppliers.csv")}
names.update({r["ID"]: r["Name"] for r in rows("customers.csv")})
names.update({r["ID"]: r["Name"] for r in rows("products.csv")})

# Supplier on-time delivery: delivered shipments arriving on or before the requested day.
delivered = defaultdict(lambda: [0, 0])
for r in rows("supplyShipments.csv"):
    if r["DeliveryDate"]:
        d = delivered[names[r["SupplierId"]]]
        d[1] += 1
        d[0] += day(r["DeliveryDate"]) <= day(r["RequestedDeliveryDate"])
check_pct("SupplierOnTimeDelivery", kpi("SupplierOnTimeDelivery", "supplier"), dict(delivered.items()))
total = [sum(v[0] for v in delivered.values()), sum(v[1] for v in delivered.values())]
check_pct("SupplierOnTimeDelivery", {"all": kpi("SupplierOnTimeDelivery")["kpi"]}, {"all": total})

# Inventory expired or expiring within 21 days, by value (quantity x purchase price).
price = {r["ProductId"]: float(r["Value"]) / float(r["Quantity"]) for r in rows("purchaseOrderLines.csv")}
cutoff = (ASOF + timedelta(days=21)).isoformat()
expiring = defaultdict(lambda: [0.0, 0.0])
for r in rows("productInventory.csv"):
    value = float(r["Quantity"]) * price[r["ProductId"]]
    e = expiring[names[r["ProductId"]]]
    e[1] += value
    e[0] += value if day(r["ExpirationDate"]) <= cutoff else 0
check_pct("ExpiringInventoryShare", kpi("ExpiringInventoryShare", "product"),
          {k: v for k, v in expiring.items() if v[0]})
check_pct("ExpiringInventoryShare", {"all": kpi("ExpiringInventoryShare")["kpi"]},
          {"all": [sum(v[0] for v in expiring.values()), sum(v[1] for v in expiring.values())]})

# Open sales orders: Open/PartialShip with a line not fully shipped.
orders = {r["ID"]: r for r in rows("salesOrders.csv")}
shipped = defaultdict(float)
for r in rows("salesShipmentLines.csv"):
    shipped[r["OrderLineId"]] += float(r["Quantity"])
open_ids = {r["OrderId"] for r in rows("salesOrderLines.csv")
            if orders[r["OrderId"]]["Status"] in ("Open", "PartialShip") and shipped[r["ID"]] < float(r["Quantity"])}
past_due, late_xmas = defaultdict(int), defaultdict(int)
for oid in open_ids:
    o = orders[oid]
    customer = names[o["CustomerId"]]
    if day(o["CommittedShipDate"]) < ASOF.isoformat():
        past_due[customer] += 1
    if day(o["RequestedDeliveryDate"]) <= "2026-12-24" and day(o["CommittedDeliveryDate"]) >= "2026-12-25":
        late_xmas[customer] += 1
check("open orders in the CSV files (sanity check of this script)", len(open_ids), 504)
check_raw("OrdersPastDue", kpi("OrdersPastDue", "customer"), past_due, 0)
check("OrdersPastDue [all]", kpi("OrdersPastDue")["kpi"]["value"], sum(past_due.values()))
check_raw("OrdersLateForChristmas", kpi("OrdersLateForChristmas", "customer"), late_xmas, 0)
check("OrdersLateForChristmas [all]", kpi("OrdersLateForChristmas")["kpi"]["value"], sum(late_xmas.values()))

# Revenue by basket: value of every sales order line.
revenue = defaultdict(float)
for r in rows("salesOrderLines.csv"):
    revenue[names[r["ProductId"]]] += float(r["Value"])
check_raw("RevenueByBasket", kpi("RevenueByBasket", "product"), revenue)
check("RevenueByBasket [all]", round(float(kpi("RevenueByBasket")["kpi"]["value"]), 2), round(sum(revenue.values()), 2))

print()
print("All checks passed" if not failures else f"{len(failures)} check(s) failed: {', '.join(failures)}")
sys.exit(1 if failures else 0)
