"""Checks the SQL views a BI tool such as Tableau reads (schema TwelveDays_BI) against the raw
contest CSV files and against the app's own APIs.

The views are queried through IRIS's Atelier REST API (/api/atelier/v1/SC/action/query), which
answers dates as day numbers ($HOROLOG); they are turned back into dates here. Over JDBC or ODBC,
which is how Tableau connects, the same columns are ordinary dates.

Usage: python3 tests/check_bi_views.py <dataset dir> [base url]
"""
import base64
import os
import csv
import json
import sys
import urllib.request
from collections import Counter, defaultdict
from datetime import date, timedelta

DATASET = sys.argv[1]
BASE = sys.argv[2] if len(sys.argv) > 2 else "http://localhost:52773"
# The login the checks sign in with: IRIS_USER / IRIS_PASSWORD, or the image's SuperUser / SYS.
AUTH = "Basic " + base64.b64encode((os.environ.get("IRIS_USER", "SuperUser") + ":" + os.environ.get("IRIS_PASSWORD", "SYS")).encode()).decode()
failures = []


def rows(name):
    with open(f"{DATASET}/{name}", newline="", encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))


def call(path, body=None):
    req = urllib.request.Request(BASE + path, data=None if body is None else json.dumps(body).encode(),
                                 headers={"Authorization": AUTH, "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=120) as resp:
        return json.load(resp)


def sql(query):
    answer = call("/api/atelier/v1/SC/action/query", {"query": query, "parameters": []})
    if answer["status"]["errors"]:
        raise RuntimeError(answer["status"]["errors"])
    return answer["result"]["content"]


def day(value):
    """A view date as YYYY-MM-DD: a $HOROLOG day number from the Atelier API, or a date string."""
    if value in ("", None):
        return None
    if str(value).isdigit():
        return (date(1840, 12, 31) + timedelta(days=int(value))).isoformat()
    return str(value)[:10]


def check(name, got, want):
    ok = got == want
    shown = got if len(repr(got)) <= 120 or not ok else f"{len(got)} rows as expected"
    print(f"{'PASS' if ok else 'FAIL'}  {name}: {shown}" + ("" if ok else f" (expected {want})"))
    if not ok:
        failures.append(name)


supplier_names = {r["ID"]: r["Name"] for r in rows("suppliers.csv")}
customer_names = {r["ID"]: r["Name"] for r in rows("customers.csv")}

# SupplierShipments: one row per supply shipment; on time by day, as the KPI counts it.
view = sql("SELECT * FROM TwelveDays_BI.SupplierShipments")
check("SupplierShipments: one row per shipment", len(view), len(rows("supplyShipments.csv")))
want = defaultdict(Counter)
units = Counter()
for r in rows("supplyShipmentLines.csv"):
    units[r["ShipmentId"]] += float(r["Quantity"])
for r in rows("supplyShipments.csv"):
    if not r["DeliveryDate"]:
        outcome = "In transit"
    elif r["DeliveryDate"][:10] <= r["RequestedDeliveryDate"][:10]:
        outcome = "On time"
    else:
        outcome = "Late"
    want[supplier_names[r["SupplierId"]]][outcome] += 1
got = defaultdict(Counter)
for v in view:
    got[v["Supplier"]][v["Outcome"]] += 1
for name in sorted(want):
    check(f"SupplierShipments: outcomes for {name}", dict(got[name]), dict(want[name]))
late = {r["ID"]: (date.fromisoformat(r["DeliveryDate"][:10]) - date.fromisoformat(r["RequestedDeliveryDate"][:10])).days
        for r in rows("supplyShipments.csv") if r["DeliveryDate"] and r["DeliveryDate"][:10] > r["RequestedDeliveryDate"][:10]}
check("SupplierShipments: days late of every late shipment",
      {v["ShipmentId"]: v["DaysLate"] for v in view if v["Outcome"] == "Late"}, late)
check("SupplierShipments: units per shipment",
      sum(1 for v in view if float(v["Units"] or 0) != units[v["ShipmentId"]]), 0)

# Lots: one row per lot; the last ship day is 22 days before expiry (it must expire after D + 21).
view = sql("SELECT * FROM TwelveDays_BI.Lots")
lots = rows("productInventory.csv")
check("Lots: one row per lot", len(view), len(lots))
expiry = {r["id"]: r["ExpirationDate"][:10] for r in lots}
check("Lots: expiry and last ship day",
      sum(1 for v in view if day(v["Expires"]) != expiry[v["LotUid"]]
          or day(v["LastShipDay"]) != (date.fromisoformat(expiry[v["LotUid"]]) - timedelta(days=22)).isoformat()), 0)
check("Lots: every lot has a zone", sum(1 for v in view if not v["Zone"]), 0)

# PlanOrders and PackingDays: the same plan the plan API serves.
plan = call("/api/twelvedays/v1/plan")
view = sql("SELECT * FROM TwelveDays_BI.PlanOrders")
check("PlanOrders: one row per open order in the plan", len(view), len(plan["orders"]))
check("PlanOrders: wanted by Christmas", sum(v["WantedByChristmas"] == "Yes" for v in view),
      plan["summary"]["christmasOrders"])
check("PlanOrders: outcomes", dict(Counter(v["Outcome"] for v in view if v["WantedByChristmas"] == "Yes")),
      {"On the shelf by Christmas Eve": plan["summary"]["plan"], "Pack early": plan["summary"]["shipEarly"]})
check("PlanOrders: re-promised", sum(v["Repromise"] == "Yes" for v in view), plan["summary"]["repromise"])
check("PlanOrders: customer names", sum(1 for v in view if v["Customer"] != customer_names[v["CustomerId"]]), 0)
view = sql("SELECT * FROM TwelveDays_BI.PackingDays")
check("PackingDays: baskets per day",
      {day(v["PackDay"]): v["Baskets"] for v in view}, {d["day"]: d["baskets"] for d in plan["days"]})

# OrderInbound: every link the planner recorded, from order to supplier.
links = sql("SELECT salesOrderId, dependsOn FROM TwelveDays_Data.PlanOrder WHERE dependsOn IS NOT NULL")
shipment_supplier = {r["ID"]: r["SupplierId"] for r in rows("supplyShipments.csv")}
po_supplier = {r["ID"]: r["SupplierId"] for r in rows("purchaseOrders.csv")}
want = Counter()
for link in links:
    for inbound in filter(None, link["dependsOn"].split(",")):
        want[(link["salesOrderId"], inbound, supplier_names[shipment_supplier.get(inbound) or po_supplier[inbound]])] += 1
view = sql("SELECT SalesOrderId, InboundId, Supplier FROM TwelveDays_BI.OrderInbound")
check("OrderInbound: one row per order and inbound it waits for",
      Counter((v["SalesOrderId"], v["InboundId"], v["Supplier"]) for v in view), want)

# Decisions: the plan's Issues as SCO's Issue API has them.
issues = [i for i in call("/api/SC/scdata/v1/issues") if i["uid"].startswith("PLAN-")]
view = sql("SELECT * FROM TwelveDays_BI.Decisions")
check("Decisions: every PLAN- Issue, with its status", {v["IssueId"]: v["Status"] for v in view},
      {i["uid"]: i["status"] for i in issues})
kind = lambda uid: ("Pack early" if uid.startswith("PLAN-SHIPEARLY") else "Re-promise" if uid.startswith("PLAN-REPROMISE")
                    else "Chase" if uid.startswith("PLAN-CHASE") else "Other")
check("Decisions: kinds", {v["IssueId"]: v["Decision"] for v in view}, {i["uid"]: kind(i["uid"]) for i in issues})
order_customer = {r["ID"]: r["CustomerId"] for r in rows("salesOrders.csv")}


def about(issue):
    """The store and the supplier an Issue is about, from the object it names."""
    typ, obj = issue.get("impactedObjectType"), issue.get("impactedObjectId")
    customer = obj if typ == "Customer" else order_customer.get(obj) if typ == "SalesOrder" else None
    supplier = shipment_supplier.get(obj) if typ == "SupplyShipment" else po_supplier.get(obj) if typ == "PurchaseOrder" else None
    return (customer_names.get(customer), obj if typ == "SalesOrder" else None, supplier_names.get(supplier))


check("Decisions: the store, order and supplier each Issue is about",
      {v["IssueId"]: (v["Customer"] or None, v["SalesOrderId"] or None, v["Supplier"] or None) for v in view},
      {i["uid"]: about(i) for i in issues})

# ZoneHumidity: the same hours as the humidity API.
humidity = call("/api/twelvedays/v1/humidity")
view = sql("SELECT * FROM TwelveDays_BI.ZoneHumidity")
want = {(z["zone"], h["hour"][:16]): h["humidity"] for z in humidity["zones"] for h in z["hourly"]}
got = {(v["Zone"], str(v["ForecastHour"])[:16]): v["Humidity"] for v in view}
check("ZoneHumidity: hours the humidity API shows", {k: got.get(k) for k in want}, want)

# ChaseList: the inbound the plan watches.
view = sql("SELECT * FROM TwelveDays_BI.ChaseList")
check("ChaseList: inbound Christmas baskets wait for", sorted(v["InboundId"] for v in view),
      sorted(r["receiptId"] for r in plan["receipts"]))

# Text columns keep their letter case when a BI tool groups by them (IRIS would otherwise group
# by, and answer with, the uppercase collation: GOLDEN OVEN BAKERY).
check("Grouping keeps names as stored",
      sorted(v["Supplier"] for v in sql("SELECT Supplier FROM TwelveDays_BI.SupplierShipments GROUP BY Supplier")),
      sorted({supplier_names[r["SupplierId"]] for r in rows("supplyShipments.csv")}))
check("Grouping keeps outcomes as stored",
      sorted(v["Outcome"] for v in sql("SELECT Outcome FROM TwelveDays_BI.PlanOrders GROUP BY Outcome")),
      sorted({v["Outcome"] for v in sql("SELECT Outcome FROM TwelveDays_BI.PlanOrders")}))

print("\nAll checks passed" if not failures else f"\n{len(failures)} check(s) failed")
sys.exit(1 if failures else 0)
