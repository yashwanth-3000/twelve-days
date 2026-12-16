"""Checks the OASIS UBL 2.1 ship notices (DespatchAdvice) in and out, against the official UBL 2.1 schemas.

  1. Out, warehouse to store: GET /ubl/despatch-advice/{order} is valid against OASIS's
     UBL-DespatchAdvice-2.1.xsd. It names the warehouse and the store, the SCO sales order, one line per
     open order line with its baskets, and the dates the plan gives (despatched on the pack day, on the
     shelf on the shelf day). Every lot it lists is a real lot of that part (raw CSV), with its expiry
     date, and expires more than 21 days after the pack day.
  2. The plan sends them: after a re-plan, every order the plan despatches on its first day has a sent
     notice, stored as sent, schema-valid; planning again sends none twice.
  3. In, supplier to warehouse: the bundled sample notice (data/ubl) is schema-valid. Posted, it moves
     its shipment's arrival in SCO, adds the order line it lists, and the plan stops packing from that
     delivery before it arrives. A notice for a new shipment on another open purchase order creates the
     shipment and its lines in SCO.
  4. Bad documents are refused with a reason (400) and stored as rejected, and SCO is not changed.
  5. Undo (the same code the online demo's reset runs) puts SCO back as it was: the date and the
     quantities, and deletes the shipment and lines a notice created; the plan is back as it was.

The schemas come from docs.oasis-open.org (UBL 2.1, 58 MB), checked against a pinned checksum and kept in a
cache folder outside the repository: UBL_CACHE, or ~/.cache/twelve-days. Needs the xmlschema package
(pip install -r tests/requirements.txt).

Usage: python3 tests/check_ubl.py <dataset dir> [base url]
"""
import base64
import csv
import hashlib
import json
import os
import sys
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from collections import defaultdict
from datetime import date, timedelta

try:
    import xmlschema
except ImportError:
    raise SystemExit("check_ubl.py needs the xmlschema package: pip install -r tests/requirements.txt")

DATASET = sys.argv[1]
BASE = sys.argv[2] if len(sys.argv) > 2 else "http://localhost:52773"
AUTH = "Basic " + base64.b64encode((os.environ.get("IRIS_USER", "SuperUser") + ":" + os.environ.get("IRIS_PASSWORD", "SYS")).encode()).decode()
TD, SCO = "/api/twelvedays/v1", "/api/SC/scdata/v1"
HERE = os.path.dirname(os.path.abspath(__file__))
UBL_ZIP = "https://docs.oasis-open.org/ubl/os-UBL-2.1/UBL-2.1.zip"
UBL_SHA256 = "60b80d76394a8a2add90723ecb8e0e2e9d826775de9749df37a72d60703f86ed"
NS = {"da": "urn:oasis:names:specification:ubl:schema:xsd:DespatchAdvice-2",
      "cac": "urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2",
      "cbc": "urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2"}
failures = []


def check(ok, what):
    print(("PASS  " if ok else "FAIL  ") + what)
    if not ok:
        failures.append(what)


def rows(name):
    with open(f"{DATASET}/{name}.csv", newline="", encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))


def call(method, path, body=None, xml=None):
    headers = {"Authorization": AUTH}
    data = None
    if xml is not None:
        headers["Content-Type"], data = "application/xml", xml if isinstance(xml, bytes) else xml.encode("utf-8")
    elif body is not None:
        headers["Content-Type"], data = "application/json", json.dumps(body).encode()
    req = urllib.request.Request(BASE + path, method=method, headers=headers, data=data)
    try:
        with urllib.request.urlopen(req, timeout=300) as resp:
            return resp.status, resp.headers.get("Content-Type", ""), resp.read()
    except urllib.error.HTTPError as e:
        return e.code, e.headers.get("Content-Type", ""), e.read()


def get(path):
    status, _, raw = call("GET", path)
    if status != 200:
        raise SystemExit(f"GET {path} answered {status}: {raw[:300]!r}")
    return json.loads(raw)


def wait_for(what, test, seconds=180):
    end = time.time() + seconds
    while time.time() < end:
        got = test()
        if got:
            return got
        time.sleep(3)
    check(False, f"{what} within {seconds} s")
    return None


def schema():
    """The official UBL 2.1 DespatchAdvice schema, from the cache (downloaded once, checksum-verified)."""
    cache = os.environ.get("UBL_CACHE") or os.path.join(os.path.expanduser("~"), ".cache", "twelve-days")
    xsd = os.path.join(cache, "ubl-2.1", "xsd", "maindoc", "UBL-DespatchAdvice-2.1.xsd")
    if not os.path.exists(xsd):
        os.makedirs(cache, exist_ok=True)
        archive = os.path.join(cache, "UBL-2.1.zip")
        if not os.path.exists(archive) or hashlib.sha256(open(archive, "rb").read()).hexdigest() != UBL_SHA256:
            print(f"Downloading the UBL 2.1 schemas from {UBL_ZIP} ...")
            with urllib.request.urlopen(UBL_ZIP, timeout=300) as resp, open(archive + ".part", "wb") as out:
                out.write(resp.read())
            os.replace(archive + ".part", archive)
        if hashlib.sha256(open(archive, "rb").read()).hexdigest() != UBL_SHA256:
            raise SystemExit(f"{archive} does not match its pinned checksum")
        with zipfile.ZipFile(archive) as z:
            for name in z.namelist():
                # Only the schema folder, and nothing that would land outside it.
                if name.startswith("xsd/") and ".." not in name and not name.startswith("/"):
                    z.extract(name, os.path.join(cache, "ubl-2.1"))
    return xmlschema.XMLSchema(xsd)


def valid(xsd, raw, what):
    errors = list(xsd.iter_errors(raw.decode("utf-8") if isinstance(raw, bytes) else raw))
    check(not errors, f"{what} is valid UBL 2.1" + (f": {errors[0].reason} at {errors[0].path}" if errors else ""))
    return not errors


text = lambda e, path: (e.findtext(path, namespaces=NS) or "").strip()
d = lambda s: date.fromisoformat(s[:10]) if s else None

XSD = schema()
print("UBL 2.1 DespatchAdvice schema loaded")

# ---- raw data
lots = {r["id"]: r for r in rows("productInventory")}
order_lines = defaultdict(list)
for r in rows("salesOrderLines"):
    order_lines[r["OrderId"]].append(r)
shipped = defaultdict(float)
for r in rows("salesShipmentLines"):
    shipped[r["OrderLineId"]] += float(r["Quantity"])

# ---- 1. a ship notice to a store, for any planned order
plan = get(TD + "/plan")
first = min(x["day"] for x in plan["days"])
orders = {o["salesOrderId"]: o for o in plan["orders"]}
day_one = sorted(o for o, x in orders.items() if x.get("decidedPackDay") == first)
check(len(day_one) > 0, f"{len(day_one)} orders despatched on the plan's first day, {first}")
picked_late = [o for o, x in orders.items() if x.get("decidedPackDay") and x["decidedPackDay"] > "2026-12-20"]
sample_orders = day_one[:6] + sorted(picked_late)[:4]
lot_lines = 0
for oid in sample_orders:
    o = orders[oid]
    status, ctype, raw = call("GET", f"{TD}/ubl/despatch-advice/{oid}")
    check(status == 200 and "xml" in ctype, f"despatch advice for {oid[:8]} answered {status} {ctype}")
    if status != 200 or not valid(XSD, raw, f"despatch advice for {oid[:8]}"):
        continue
    root = ET.fromstring(raw)
    check(root.tag == "{%s}DespatchAdvice" % NS["da"] and text(root, "cbc:UBLVersionID") == "2.1", f"{oid[:8]}: a UBL 2.1 DespatchAdvice")
    check(text(root, "cac:DespatchSupplierParty/cac:Party/cac:PartyIdentification/cbc:ID") == "LOC-WARE-001"
          and text(root, "cac:DeliveryCustomerParty/cac:Party/cac:PartyIdentification/cbc:ID") == o["customerId"]
          and text(root, "cac:OrderReference/cbc:ID") == oid, f"{oid[:8]}: warehouse to {o['customerId']}, order reference {oid[:8]}")
    check(text(root, "cac:Shipment/cac:Delivery/cac:Despatch/cbc:EstimatedDespatchDate") == o["decidedPackDay"]
          and text(root, "cac:Shipment/cac:Delivery/cac:EstimatedDeliveryPeriod/cbc:EndDate") == o["decidedOnShelf"],
          f"{oid[:8]}: despatched {o['decidedPackDay']}, on the shelf {o['decidedOnShelf']}")
    open_lines = {r["ID"]: float(r["Quantity"]) - shipped[r["ID"]] for r in order_lines[oid] if float(r["Quantity"]) - shipped[r["ID"]] > 0}
    lines = root.findall("cac:DespatchLine", NS)
    got = {text(l, "cac:OrderLineReference/cbc:SalesOrderLineID"): float(text(l, "cbc:DeliveredQuantity")) for l in lines}
    check(got == open_lines and int(text(root, "cbc:LineCountNumeric")) == len(lines),
          f"{oid[:8]}: {len(lines)} line(s), {sum(got.values()):g} basket(s), as open in the CSV ({sum(open_lines.values()):g})")
    bad = []
    for l in lines:
        for inst in l.findall("cac:Item/cac:ItemInstance", NS):
            number = text(inst, "cac:LotIdentification/cbc:LotNumberID")
            if not number:
                continue
            lot_lines += 1
            expires = text(inst, "cac:LotIdentification/cbc:ExpiryDate")
            part = text(inst, "cac:AdditionalItemProperty/cbc:Value").split(" ")[0]
            match = [r for r in lots.values() if r["ProductId"] == part and r["ExpirationDate"][:10] == expires]
            if not expires or not match or d(expires) <= d(o["decidedPackDay"]) + timedelta(days=21) or not number.startswith(part):
                bad.append(number)
    check(not bad, f"{oid[:8]}: every lot is a real lot of its part, with its expiry, more than 21 days left" + (f" (not: {bad[:3]})" if bad else ""))
check(lot_lines > 0, f"{lot_lines} lot lines with lot number and expiry date in the notices checked")
check(call("GET", f"{TD}/ubl/despatch-advice/not-an-order")[0] == 404, "an unknown order answers 404")

# ---- 2. the plan sends the first day's notices through the production
status, _, _ = call("POST", TD + "/plan/refresh")
check(status in (200, 409), f"plan again ({status})")


def sent_all():
    out = get(TD + "/ubl?direction=out")
    latest = {}
    for m in out:
        latest.setdefault(m["orderId"], m)
    return out if all(o in latest and latest[o]["status"] == "sent" for o in day_one) else None


out = wait_for("a sent notice for every order despatched on the first day", sent_all, 240)
if out:
    latest = {}
    for m in out:
        latest.setdefault(m["orderId"], m)
    check(all(latest[o]["channel"].endswith(".xml") for o in day_one), f"{len(day_one)} notices written to the out folder")
    for oid in day_one[:3]:
        status, _, raw = call("GET", f"{TD}/ubl/{latest[oid]['id']}")
        if status == 200 and valid(XSD, raw, f"sent notice {latest[oid]['docId']}"):
            check(text(ET.fromstring(raw), "cac:OrderReference/cbc:ID") == oid, f"sent notice {latest[oid]['docId']} is for order {oid[:8]}")
    count = len(out)
    call("POST", TD + "/plan/refresh")
    time.sleep(15)
    check(len(get(TD + "/ubl?direction=out")) == count, "planning again sends no unchanged notice twice")

# ---- 3. a supplier's notice: the sample
status, ctype, sample = call("GET", TD + "/ubl/sample")
check(status == 200 and "xml" in ctype, f"GET /ubl/sample answered {status}")
valid(XSD, sample, "the sample supplier notice")
with open(os.path.join(HERE, "..", "data", "ubl", "supplier-despatch-advice.xml"), "rb") as f:
    check(f.read() == sample, "it is data/ubl/supplier-despatch-advice.xml")
root = ET.fromstring(sample)
ship = text(root, "cac:Shipment/cbc:ID")
po = text(root, "cac:OrderReference/cbc:ID")
before_ship = get(f"{SCO}/supplyshipments/{ship}")
csv_lines = [r for r in rows("supplyShipmentLines") if r["ShipmentId"] == ship]
first_day = get(TD + "/plan/day/" + first)
check(any(r["receiptId"] == ship for r in first_day["receive"]), f"before: the plan packs from shipment {ship[:8]} on {first}")
score = plan["summary"]["withDecisions"]

status, _, raw = call("POST", TD + "/ubl", xml=sample)
answer = json.loads(raw)
check(status == 200 and answer.get("status") == "applied", f"POST /ubl with the sample: {status} {answer.get('status')}: {answer.get('note', '')[:160]}")
sample_id = answer.get("id")
after_ship = get(f"{SCO}/supplyshipments/{ship}")
eta = text(root, "cac:Shipment/cac:Delivery/cac:EstimatedDeliveryPeriod/cbc:EndDate")
check(str(after_ship["estimatedTimeOfArrival"])[:10] == eta and str(after_ship["estimatedTimeOfArrival"])[10:] == str(before_ship["estimatedTimeOfArrival"])[10:],
      f"SCO's shipment {ship[:8]} now arrives {str(after_ship['estimatedTimeOfArrival'])} (was {before_ship['estimatedTimeOfArrival']})")
created = [c for c in (answer.get("moved") or {}).get("changes", []) if c["field"] == "*"]
check(len(created) == 1 and created[0]["objectType"] == "SupplyShipmentLine", "the answer lists the one line it created")
new_line = created[0]["objectId"] if created else f"{ship}-30"
status, _, raw = call("GET", f"{SCO}/supplyshipmentlines/{new_line}")
line = json.loads(raw) if status == 200 else {}
check(status == 200 and line.get("productId") == "PART002" and float(line.get("quantityShipped", 0)) == 370
      and line.get("purchaseOrderLineId") == f"{po}-20", f"SCO has the new shipment line {new_line[-11:]}: PART002 x 370 on order line 20")
day = get(TD + "/plan/day/" + first)
check(not any(r["receiptId"] == ship for r in day["receive"]), f"after: the plan no longer packs from {ship[:8]} on {first}")
moved = answer.get("moved") or {}
after_days = sorted((moved.get("packedFrom") or {}).get("after") or {})
check(all(x >= eta for x in after_days), f"the plan packs from it {'from ' + after_days[0] if after_days else 'no more'}, never before it arrives ({eta})")
check(isinstance(moved.get("orders"), list) and "summary" in moved, f"the answer says what moved: {moved.get('summary', '')[:150]}")
mine = next((m for m in get(TD + "/ubl?direction=in") if m["id"] == sample_id), {})
check(mine.get("status") == "applied" and mine.get("canUndo") and mine.get("partyId") == "SUP-0006" and mine.get("orderId") == po,
      "listed as applied, from SUP-0006, for its purchase order")
status, _, raw = call("GET", f"{TD}/ubl/{sample_id}")
check(status == 200 and raw == sample, "GET /ubl/{id} returns the notice as received")

# A notice for a new shipment, on another open purchase order with something left to ship.
on_ships = defaultdict(float)
for r in rows("supplyShipmentLines"):
    on_ships[r["OrderLineId"]] += float(r["Quantity"])
open_po = {r["ID"]: r for r in rows("purchaseOrders") if r["Status"].upper() in ("OPEN", "PARTIALSHIP") and r["ID"] != po}
left = [(open_po[r["OrderId"]]["RequestedDeliveryDate"], r) for r in rows("purchaseOrderLines")
        if r["OrderId"] in open_po and float(r["Quantity"]) - on_ships[r["ID"]] > 0]
left.sort(key=lambda x: (x[0], x[1]["ID"]))
pl = left[0][1]
po2, supplier2 = pl["OrderId"], open_po[pl["OrderId"]]["SupplierId"]
qty2 = int(float(pl["Quantity"]) - on_ships[pl["ID"]])
new_ship = "CHECK-ASN-" + po2[:8].upper()


def notice(doc_id, supplier, po_id, ship_id, eta, lines, warehouse="LOC-WARE-001", root_name="DespatchAdvice", version="2.1"):
    body = "".join(f"""
  <cac:DespatchLine>
    <cbc:ID>{i}</cbc:ID>
    <cbc:DeliveredQuantity unitCode="EA">{q}</cbc:DeliveredQuantity>
    <cac:OrderLineReference><cbc:LineID>{n}</cbc:LineID></cac:OrderLineReference>
    <cac:Item>
      <cac:BuyersItemIdentification><cbc:ID>{part}</cbc:ID></cac:BuyersItemIdentification>
      <cac:ItemInstance><cac:LotIdentification><cbc:LotNumberID>{part}-20271001-09</cbc:LotNumberID><cbc:ExpiryDate>2027-10-01</cbc:ExpiryDate></cac:LotIdentification></cac:ItemInstance>
    </cac:Item>
  </cac:DespatchLine>""" for i, (n, part, q) in enumerate(lines, 1))
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<{root_name} xmlns="urn:oasis:names:specification:ubl:schema:xsd:{root_name}-2"
  xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2"
  xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2">
  <cbc:UBLVersionID>{version}</cbc:UBLVersionID>
  <cbc:ID>{doc_id}</cbc:ID>
  <cbc:IssueDate>2026-12-11</cbc:IssueDate>
  <cac:OrderReference><cbc:ID>{po_id}</cbc:ID></cac:OrderReference>
  <cac:DespatchSupplierParty><cac:Party><cac:PartyIdentification><cbc:ID>{supplier}</cbc:ID></cac:PartyIdentification></cac:Party></cac:DespatchSupplierParty>
  <cac:DeliveryCustomerParty><cac:Party><cac:PartyIdentification><cbc:ID>{warehouse}</cbc:ID></cac:PartyIdentification></cac:Party></cac:DeliveryCustomerParty>
  <cac:Shipment>
    <cbc:ID>{ship_id}</cbc:ID>
    <cac:Delivery>
      <cac:EstimatedDeliveryPeriod><cbc:EndDate>{eta}</cbc:EndDate></cac:EstimatedDeliveryPeriod>
      <cac:Despatch><cbc:ActualDespatchDate>2026-12-11</cbc:ActualDespatchDate></cac:Despatch>
    </cac:Delivery>
  </cac:Shipment>{body}
</{root_name}>
"""


doc2 = notice("CHECK-ASN-NEW", supplier2, po2, new_ship, "2026-12-15", [(pl["lineNumber"], pl["ProductId"], qty2)])
valid(XSD, doc2, "the check's new-shipment notice")
check(call("GET", f"{SCO}/supplyshipments/{new_ship}")[0] == 404, f"before: SCO has no shipment {new_ship}")
status, _, raw = call("POST", TD + "/ubl", xml=doc2)
answer2 = json.loads(raw)
check(status == 200 and answer2.get("status") == "applied", f"a notice for a new shipment on order {po2[:8]}: {status} {answer2.get('status')}: {answer2.get('note', '')[:120]}")
status, _, raw = call("GET", f"{SCO}/supplyshipments/{new_ship}")
s2 = json.loads(raw) if status == 200 else {}
check(status == 200 and s2.get("supplierId") == supplier2 and str(s2.get("estimatedTimeOfArrival"))[:10] == "2026-12-15",
      f"SCO has shipment {new_ship} from {supplier2}, arriving 15 Dec")
status, _, raw = call("GET", f"{SCO}/supplyshipmentlines/{new_ship}-10")
check(status == 200 and float(json.loads(raw).get("quantityShipped", 0)) == qty2, f"with its line: {pl['ProductId']} x {qty2} on order line {pl['lineNumber']}")

# ---- 4. bad documents
too_many = notice("CHECK-ASN-BAD", supplier2, po2, "CHECK-ASN-BAD", "2026-12-15", [(pl["lineNumber"], pl["ProductId"], qty2 + 10_000)])
other = next(s for s in sorted(r["ID"] for r in rows("suppliers")) if s != supplier2)
bad = [
    ("not XML", b"this is not a ship notice"),
    ("an Invoice", notice("CHECK-INV", supplier2, po2, "X", "2026-12-15", [], root_name="Invoice")),
    ("UBL 2.0", notice("CHECK-OLD", supplier2, po2, "CHECK-OLD", "2026-12-15", [(pl["lineNumber"], pl["ProductId"], 1)], version="2.0")),
    ("an unknown purchase order", notice("CHECK-PO", supplier2, "no-such-order", "CHECK-PO", "2026-12-15", [(pl["lineNumber"], pl["ProductId"], 1)])),
    ("another supplier's order", notice("CHECK-SUP", other, po2, "CHECK-SUP", "2026-12-15", [(pl["lineNumber"], pl["ProductId"], 1)])),
    ("the wrong part", notice("CHECK-PART", supplier2, po2, "CHECK-PART", "2026-12-15", [(pl["lineNumber"], "PART999", 1)])),
    ("more than is left on the order", too_many),
    ("another warehouse", notice("CHECK-WH", supplier2, po2, "CHECK-WH", "2026-12-15", [(pl["lineNumber"], pl["ProductId"], 1)], warehouse="LOC-CUST-1")),
    ("an external entity", b'<?xml version="1.0"?><!DOCTYPE d [<!ENTITY x SYSTEM "file:///etc/passwd">]><DespatchAdvice>&x;</DespatchAdvice>'),
]
listed = {m["id"]: m for m in get(TD + "/ubl?direction=in")}
for what, doc in bad:
    status, _, raw = call("POST", TD + "/ubl", xml=doc)
    try:
        body = json.loads(raw)
    except ValueError:
        body = {}
    check(status == 400 and body.get("status") == "rejected" and body.get("note"), f"{what} is rejected (400): {body.get('note', raw[:80])}")
    got = next((m for m in get(TD + "/ubl?direction=in") if m["id"] == body.get("id")), {})
    check(got.get("status") == "rejected" and got.get("note") == body.get("note"), f"  stored as rejected with the reason")
check(call("GET", f"{SCO}/supplyshipments/CHECK-ASN-BAD")[0] == 404, "a rejected notice changes nothing in SCO")

# ---- 5. undo puts SCO and the plan back
status, _, raw = call("POST", f"{TD}/ubl/{answer2.get('id')}/undo")
check(status == 200, f"undo the new-shipment notice ({status})")
check(call("GET", f"{SCO}/supplyshipments/{new_ship}")[0] == 404, f"shipment {new_ship} is deleted from SCO again")
check(call("GET", f"{SCO}/supplyshipmentlines/{new_ship}-10")[0] == 404, "and its line")
status, _, raw = call("POST", f"{TD}/ubl/{sample_id}/undo")
body = json.loads(raw)
check(status == 200 and body.get("restored", 0) >= 2, f"undo the sample notice: {status}, {body.get('restored')} change(s) put back")
back = get(f"{SCO}/supplyshipments/{ship}")
check(back["estimatedTimeOfArrival"] == before_ship["estimatedTimeOfArrival"], f"shipment {ship[:8]} arrives {back['estimatedTimeOfArrival']} again")
check(call("GET", f"{SCO}/supplyshipmentlines/{new_line}")[0] == 404, "the line the sample created is deleted")
for r in csv_lines:
    got = get(f"{SCO}/supplyshipmentlines/{r['ID']}")
    check(float(got["quantityShipped"]) == float(r["Quantity"]), f"line {r['ID'][-11:]} ships {got['quantityShipped']} as in the CSV")
check(any(r["receiptId"] == ship for r in get(TD + "/plan/day/" + first)["receive"]), f"the plan packs from {ship[:8]} on {first} again")
check(get(TD + "/plan")["summary"]["withDecisions"] == score, f"{score} Christmas orders on the shelf in time, as before")
check(call("POST", f"{TD}/ubl/{sample_id}/undo")[0] == 409, "a second undo answers 409")

print()
print("All checks passed" if not failures else f"{len(failures)} check(s) failed")
sys.exit(1 if failures else 0)
