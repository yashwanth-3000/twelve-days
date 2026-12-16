/// Ship notices from suppliers to the warehouse: OASIS UBL 2.1 DespatchAdvice documents, from the in folder
/// (TwelveDays.UBL.FileService) or POST /api/twelvedays/v1/ubl, both applied by TwelveDays.UBL.SupplierNoticeOperation.
///
/// <p>A notice names the supplier (DespatchSupplierParty), the warehouse (DeliveryCustomerParty), the purchase
/// order (OrderReference), the shipment (Shipment/ID, or the notice's own ID), when it arrives
/// (Shipment/Delivery/EstimatedDeliveryPeriod) and per line the quantity, the purchase order line
/// (OrderLineReference/LineID) and the part (SellersItemIdentification or BuyersItemIdentification).
/// It is checked against SCO first: the supplier, the open purchase order and its lines, the part on each
/// line, and that no line ships more than is left on the order. A notice that fails is stored as rejected with
/// the reason, and nothing changes.</p>
///
/// <p>Otherwise it creates the supply shipment and its lines in SCO, or updates the shipment it names (its
/// estimatedTimeOfArrival and the quantities), through SCO's own data API. Every field changed and every
/// object created is recorded in TwelveDays.Data.UBLChange, so Undo and the demo reset put SCO back as it was
/// (deleting what the notice created). Then the plan is made again, and the answer says what moved in it:
/// the orders whose pack or shelf day changed, and the days the plan packs from this delivery.</p>
Class TwelveDays.UBL.Inbound
{

/// Takes one notice (the XML as received), stores it, applies it and plans again. Returns
/// {"id", "status": applied|accepted|rejected, "note", "docId", "supplierId", "orderId", "shipmentId", "moved"}.
ClassMethod Receive(xml As %String, channel As %String = "") As %String [ Language = python ]
{
    import iris, json
    from datetime import datetime, timezone

    me = iris.cls("TwelveDays.UBL.Inbound")
    msg = iris.cls("TwelveDays.Data.UBLMessage")._New()
    msg.direction, msg.docType, msg.status, msg.channel = "in", "", "received", (channel or "")[:255]
    msg.xml.Write(xml)
    msg._Save()
    mid = int(msg._Id())

    def finish(status, note, extra=None):
        m = iris.cls("TwelveDays.Data.UBLMessage")._OpenId(mid)
        m.status, m.note = status, note[:1000]
        answer = {"id": mid, "status": status, "note": note, **(extra or {})}
        for k, prop in (("docType", "docType"), ("docId", "docId"), ("supplierId", "partyId"), ("orderId", "orderId"),
                        ("shipmentId", "shipmentId")):
            if answer.get(k):
                setattr(m, prop, str(answer[k])[:80])
        if "moved" in answer:
            m.moved = json.dumps(answer["moved"])
        m._Save()
        return json.dumps(answer)

    notice = json.loads(me.Parse(xml))
    if notice.get("error"):
        return finish("rejected", notice["error"], {k: notice.get(k) for k in ("docType", "docId")})
    keep = {k: notice.get(k) for k in ("docType", "docId", "supplierId", "orderId")}
    plan = json.loads(me.Check(json.dumps(notice)))
    if plan.get("error"):
        return finish("rejected", plan["error"], keep)
    keep["shipmentId"] = plan["shipment"]

    before = json.loads(me.Snapshot(plan["shipment"]))
    try:
        changed = json.loads(me.Apply(mid, json.dumps(notice), json.dumps(plan)))
    except Exception as e:
        # Put back whatever part of it was written before SCO refused the rest.
        me.Revert(0, mid)
        return finish("rejected", f"SCO refused the change: {e}", keep)
    if not changed:
        return finish("accepted", f"Shipment {plan['shipment']} already says this; nothing changed in SCO.", keep)
    iris.cls("TwelveDays.Plan.Packing").Replan(300)
    after = json.loads(me.Snapshot(plan["shipment"]))
    moved = json.loads(me.Moved(json.dumps(before), json.dumps(after)))
    moved["changes"] = changed
    return finish("applied", f"{plan['summary']} {moved['summary']}", {**keep, "moved": moved})
}

/// Reads a DespatchAdvice into JSON: docType, docId, issueDate, supplierId, warehouseId, orderId, shipmentId,
/// eta, despatched, carrierId and lines [{lineId, orderLine, part, quantity, lots [{lot, expires}]}].
/// {"error": reason} when it is not a UBL 2.1 DespatchAdvice or a field it needs is missing.
ClassMethod Parse(xml As %String) As %String [ Language = python ]
{
    import json, re
    from datetime import date
    import defusedxml.ElementTree as DET

    UBL = "urn:oasis:names:specification:ubl:schema:xsd:"
    NS = {"da": UBL + "DespatchAdvice-2", "cac": UBL + "CommonAggregateComponents-2", "cbc": UBL + "CommonBasicComponents-2"}
    fail = lambda why, **k: json.dumps({"error": why, **k})

    # The text as it came, byte for byte when it came as bytes, so the XML declaration decides the encoding.
    try:
        data = xml.encode("latin-1")
    except UnicodeEncodeError:
        data = xml.encode("utf-8")
    if not data.strip():
        return fail("The document is empty.")
    try:
        # defusedxml refuses entity tricks and external references, so a document cannot read files or blow up.
        root = DET.fromstring(data)
    except DET.ParseError as e:
        return fail(f"Not well-formed XML: {e}")
    except Exception:
        return fail("The document declares a DTD or entities; UBL documents need neither, and they are refused.")
    m = re.match(r"\{(.*)\}(.*)", root.tag)
    uri, local = (m.group(1), m.group(2)) if m else ("", root.tag)
    if not uri.startswith(UBL):
        return fail(f"Not a UBL document: the root element {local} is not in a UBL namespace.", docType=local)
    if local != "DespatchAdvice" or uri != NS["da"]:
        return fail(f"This is a UBL {local}; only a DespatchAdvice (ship notice) is taken here.", docType=local)

    text = lambda e, path: ((e.findtext(path, namespaces=NS) or "").strip())
    version = text(root, "cbc:UBLVersionID")
    doc_id = text(root, "cbc:ID")
    if version != "2.1":
        return fail(f"UBLVersionID is {version or 'missing'}; this takes UBL 2.1.", docType=local, docId=doc_id)
    if not doc_id:
        return fail("The DespatchAdvice has no ID.", docType=local)
    if len(doc_id) > 50:
        return fail("The DespatchAdvice ID is longer than 50 characters.", docType=local)

    def iso(v, what):
        try:
            return date.fromisoformat(v[:10]).isoformat()
        except ValueError:
            raise ValueError(f"{what} is not a date (YYYY-MM-DD): {v or 'missing'}")

    out = {"docType": local, "docId": doc_id}
    try:
        out["issueDate"] = iso(text(root, "cbc:IssueDate"), "IssueDate")
        out["supplierId"] = text(root, "cac:DespatchSupplierParty/cac:Party/cac:PartyIdentification/cbc:ID")
        out["warehouseId"] = text(root, "cac:DeliveryCustomerParty/cac:Party/cac:PartyIdentification/cbc:ID")
        out["orderId"] = text(root, "cac:OrderReference/cbc:ID")
        out["shipmentId"] = text(root, "cac:Shipment/cbc:ID")
        delivery = root.find("cac:Shipment/cac:Delivery", NS)
        eta = ""
        if delivery is not None:
            eta = (text(delivery, "cac:EstimatedDeliveryPeriod/cbc:EndDate") or text(delivery, "cac:EstimatedDeliveryPeriod/cbc:StartDate")
                   or text(delivery, "cac:PromisedDeliveryPeriod/cbc:EndDate"))
            despatched = text(delivery, "cac:Despatch/cbc:ActualDespatchDate") or text(delivery, "cac:Despatch/cbc:EstimatedDespatchDate")
            out["despatched"] = iso(despatched, "The despatch date") if despatched else ""
            out["carrierId"] = (text(delivery, "cac:CarrierParty/cac:PartyIdentification/cbc:ID")
                                or text(delivery, "cac:Despatch/cac:CarrierParty/cac:PartyIdentification/cbc:ID"))
        if not eta:
            return fail("No arrival date: give Shipment/Delivery/EstimatedDeliveryPeriod/EndDate.", **out)
        out["eta"] = iso(eta, "The estimated delivery date")
        if not out["supplierId"]:
            return fail("No supplier: DespatchSupplierParty/Party/PartyIdentification/ID is missing.", **out)
        if not out["orderId"]:
            return fail("No purchase order: OrderReference/ID is missing.", **out)
        lines = []
        for line in root.findall("cac:DespatchLine", NS):
            n = text(line, "cbc:ID")
            q = text(line, "cbc:DeliveredQuantity")
            try:
                qty = float(q)
            except ValueError:
                return fail(f"Line {n}: DeliveredQuantity is {q or 'missing'}.", **out)
            if qty <= 0:
                return fail(f"Line {n}: DeliveredQuantity must be more than 0.", **out)
            part = text(line, "cac:Item/cac:SellersItemIdentification/cbc:ID") or text(line, "cac:Item/cac:BuyersItemIdentification/cbc:ID")
            lots = [{"lot": text(i, "cac:LotIdentification/cbc:LotNumberID"), "expires": text(i, "cac:LotIdentification/cbc:ExpiryDate")}
                    for i in line.findall("cac:Item/cac:ItemInstance", NS) if text(i, "cac:LotIdentification/cbc:LotNumberID")]
            lines.append({"lineId": n, "orderLine": text(line, "cac:OrderLineReference/cbc:LineID"),
                          "orderId": text(line, "cac:OrderLineReference/cac:OrderReference/cbc:ID"),
                          "part": part, "quantity": qty, "lots": lots})
        if not lines:
            return fail("The DespatchAdvice has no DespatchLine.", **out)
        out["lines"] = lines
    except ValueError as e:
        return fail(str(e), **out)
    return json.dumps(out)
}

/// Checks a parsed notice against SCO and works out what it changes. Returns {"error"} or {"shipment",
/// "exists", "etaField", "lines": [{orderLine, poLineId, part, quantity, lineUid, current}], "summary"}.
ClassMethod Check(notice As %String) As %String [ Language = python ]
{
    import iris, json
    from collections import defaultdict
    from datetime import date

    n = json.loads(notice)
    q = lambda sql, *a: list(iris.sql.exec(sql, *a))
    fail = lambda why: json.dumps({"error": why})
    lookup = iris.cls("TwelveDays.Util.Lookup")

    if not q("SELECT 1 FROM SC_Data.Supplier WHERE uid = ?", n["supplierId"]):
        return fail(f"Unknown supplier {n['supplierId']}.")
    if not q("SELECT 1 FROM SC_Data.Location WHERE uid = ? AND type = 'Warehouse'", n.get("warehouseId") or ""):
        return fail(f"Not for this warehouse: DeliveryCustomerParty is {n.get('warehouseId') or 'missing'}, not a warehouse in SCO.")
    po = q("SELECT %EXACT(supplierId), orderStatus FROM SC_Data.PurchaseOrder WHERE uid = ?", n["orderId"])
    if not po:
        return fail(f"Unknown purchase order {n['orderId']}.")
    if po[0][0] != n["supplierId"]:
        return fail(f"Purchase order {n['orderId'][:8]} is not from {n['supplierId']}.")
    if str(po[0][1]).upper() not in ("OPEN", "PARTIALSHIP"):
        return fail(f"Purchase order {n['orderId'][:8]} is {po[0][1]}, not open.")

    ship = n.get("shipmentId") or n["docId"]
    if len(ship) > 50:
        return fail("The shipment ID is longer than 50 characters.")
    head = q("SELECT %EXACT(supplierId), actualTimeOfArrival FROM SC_Data.SupplyShipment WHERE uid = ?", ship)
    if head and head[0][0] != n["supplierId"]:
        return fail(f"Shipment {ship} belongs to another supplier.")
    if head and head[0][1] not in (None, ""):
        return fail(f"Shipment {ship} has already arrived.")

    po_lines = {str(num): (uid, part, float(qty)) for uid, num, part, qty in q(
        "SELECT %EXACT(uid), lineNumber, %EXACT(productId), quantity FROM SC_Data.PurchaseOrderLine WHERE purchaseOrderId = ?", n["orderId"])}
    # What is already on shipments for each order line, this shipment's own lines left out (they are replaced).
    on_ships, here = defaultdict(float), {}
    for uid, line_uid, sid, qty in q("SELECT %EXACT(uid), %EXACT(purchaseOrderLineId), %EXACT(supplyShipmentId), quantityShipped "
                                     "FROM SC_Data.SupplyShipmentLine WHERE purchaseOrderId = ?", n["orderId"]):
        if sid == ship:
            here[line_uid] = (uid, float(qty or 0))
        else:
            on_ships[line_uid] += float(qty or 0)
    lines, seen = [], set()
    for l in n["lines"]:
        if l.get("orderId") and l["orderId"] != n["orderId"]:
            return fail(f"Line {l['lineId']} refers to purchase order {l['orderId'][:8]}; one notice covers one order.")
        if l["orderLine"] not in po_lines:
            return fail(f"Line {l['lineId']}: purchase order {n['orderId'][:8]} has no line {l['orderLine'] or '(missing LineID)'}.")
        if l["orderLine"] in seen:
            return fail(f"Line {l['lineId']}: order line {l['orderLine']} is listed twice.")
        seen.add(l["orderLine"])
        uid, part, qty = po_lines[l["orderLine"]]
        if l["part"] and l["part"] != part:
            return fail(f"Line {l['lineId']}: order line {l['orderLine']} is for {part}, not {l['part']}.")
        left = qty - on_ships[uid]
        if l["quantity"] > left + 1e-9:
            return fail(f"Line {l['lineId']}: {l['quantity']:g} of {part} is more than the {left:g} left to ship on order line {l['orderLine']}.")
        line_uid, current = here.get(uid, (None, None))
        lines.append({"orderLine": l["orderLine"], "poLineId": uid, "part": part, "quantity": l["quantity"],
                      "lineUid": line_uid, "current": current})
    what = ", ".join(f"{lookup.ProductName(l['part'])} x {l['quantity']:g}" for l in lines)
    eta = date.fromisoformat(n["eta"])
    summary = (f"{lookup.SupplierName(n['supplierId'])}: {'shipment ' + ship[:8] + ' now arrives' if head else 'new shipment ' + ship + ', arriving'} "
               f"{eta:%a} {eta.day} {eta:%b} ({what}).")
    return json.dumps({"shipment": ship, "exists": bool(head), "lines": lines, "summary": summary})
}

/// Writes the notice to SCO and records each change for message <var>messageId</var>. Returns the changes as
/// a JSON list ([] when SCO already said the same). Throws when SCO refuses a write.
ClassMethod Apply(messageId As %Integer, notice As %String, plan As %String) As %String [ Language = python ]
{
    import iris, json

    sco = iris.cls("TwelveDays.Util.SCO")
    n, p = json.loads(notice), json.loads(plan)
    ship = p["shipment"]
    changes = []

    def call(method, path, body=None):
        r = json.loads(sco.CallJSON(method, "scdata", path, json.dumps(body) if body is not None else ""))
        if int(r["status"]) not in (200, 201, 204):
            raise RuntimeError(f"{method} {path}: {r['body']}")
        return r["body"]

    def record(obj_type, obj_id, field, before, after):
        row = iris.cls("TwelveDays.Data.UBLChange")._New()
        row.messageId, row.objectType, row.objectId, row.field = int(messageId), obj_type, obj_id, field
        row.before = "" if before is None else str(before)[:200]
        row.after = "" if after is None else str(after)[:200]
        row._Save()
        changes.append({"objectType": obj_type, "objectId": obj_id, "field": field,
                        "before": row.before, "after": row.after})

    if p["exists"]:
        head = call("GET", f"/supplyshipments/{ship}")
        before = head.get("estimatedTimeOfArrival")
        # A new day at the same time of day: a shipment due at 09:00 stays due at 09:00.
        clock = str(before)[10:] if before and len(str(before)) > 10 and str(before)[10] == "T" else "T09:00:00Z"
        eta = n["eta"] + clock
        if str(before or "")[:10] != n["eta"]:
            call("PATCH", f"/supplyshipments/{ship}", {"estimatedTimeOfArrival": eta})
            record("SupplyShipment", ship, "estimatedTimeOfArrival", before, eta)
    else:
        po = list(iris.sql.exec("SELECT requestedDeliveryDate FROM SC_Data.PurchaseOrder WHERE uid = ?", n["orderId"]))
        body = {"uid": ship, "supplierId": n["supplierId"], "originLocationId": n["supplierId"],
                "destinationLocationId": n["warehouseId"], "status": "Shipped",
                "estimatedTimeOfArrival": n["eta"] + "T09:00:00Z", "notes": f"From UBL DespatchAdvice {n['docId']}"[:250]}
        if po and po[0][0]:
            body["requestedTimeOfArrival"] = str(po[0][0])[:10] + "T09:00:00Z"
        if n.get("despatched"):
            body["actualShipDate"] = n["despatched"] + "T09:00:00Z"
        if n.get("carrierId"):
            body["carrierId"] = n["carrierId"]
        call("POST", "/supplyshipments", body)
        record("SupplyShipment", ship, "*", None, "created")

    # New lines are numbered on from the shipment's own lines, in tens as SCO's data has them.
    numbers = [int(x) for (x,) in iris.sql.exec("SELECT lineNumber FROM SC_Data.SupplyShipmentLine WHERE supplyShipmentId = ?", ship)
               if str(x).isdigit()]
    next_number = max(numbers, default=0) // 10 * 10 + 10
    for l in p["lines"]:
        if l["lineUid"]:
            if abs((l["current"] or 0) - l["quantity"]) > 1e-9:
                call("PATCH", f"/supplyshipmentlines/{l['lineUid']}", {"quantityShipped": l["quantity"]})
                record("SupplyShipmentLine", l["lineUid"], "quantityShipped", f"{l['current']:g}", f"{l['quantity']:g}")
        else:
            uid = f"{ship}-{next_number}"
            call("POST", "/supplyshipmentlines", {
                "uid": uid, "supplyShipmentId": ship, "lineNumber": str(next_number),
                "productId": l["part"], "purchaseOrderId": n["orderId"], "purchaseOrderLineId": l["poLineId"],
                "purchaseOrderLineNumber": l["orderLine"],
                "quantityShipped": l["quantity"], "unitOfMeasure": "Each"})
            record("SupplyShipmentLine", uid, "*", None, "created")
            next_number += 10
    return json.dumps(changes)
}

/// The plan as it stands, for comparing before and after a notice: each order's pack and shelf day, the
/// days the plan packs from <var>shipment</var>, and the scoreboard.
ClassMethod Snapshot(shipment As %String) As %String [ Language = python ]
{
    import iris, json
    from datetime import date, timedelta

    def iso(v):
        if v in (None, ""):
            return None
        text = str(v)
        return (date(1840, 12, 31) + timedelta(days=int(text))).isoformat() if text.isdigit() else text[:10]

    orders = {str(o): [iso(p), iso(s), out, str(c)] for o, p, s, out, c in iris.sql.exec(
        "SELECT %EXACT(salesOrderId), decidedPackDay, decidedOnShelf, outcome, %EXACT(customerId) FROM TwelveDays_Data.PlanOrder")}
    used = {}
    for d, part, n in iris.sql.exec("SELECT packDay, %EXACT(partId), SUM(quantity) FROM TwelveDays_Data.PlanPick WHERE source = ? "
                                    "GROUP BY packDay, partId ORDER BY packDay", shipment):
        used.setdefault(iso(d), {})[str(part)] = float(n)
    summary = json.loads(iris.gref("^TwelveDays.Plan")["summary"] or "{}")
    return json.dumps({"orders": orders, "used": used,
                       "score": {k: summary.get(k) for k in ("christmasOrders", "plan", "withDecisions", "shipEarly", "misses")},
                       "holdsUpTo": (summary.get("stress") or {}).get("holdsUpTo")})
}

/// What changed between two snapshots: {"orders": [{salesOrderId, customer, packBefore, packAfter, shelfBefore,
/// shelfAfter, outcomeBefore, outcomeAfter}], "packedFrom": {"before", "after"}, "score": {"before", "after"},
/// "summary"}.
ClassMethod Moved(before As %String, after As %String) As %String [ Language = python ]
{
    import iris, json
    from datetime import date

    lookup = iris.cls("TwelveDays.Util.Lookup")
    b, a = json.loads(before), json.loads(after)
    when = lambda d: f"{date.fromisoformat(d):%a} {date.fromisoformat(d).day} {date.fromisoformat(d):%b}" if d else "none"
    orders = []
    for oid, now in a["orders"].items():
        was = b["orders"].get(oid)
        if was and (was[0] != now[0] or was[1] != now[1] or was[2] != now[2]):
            orders.append({"salesOrderId": oid, "customer": lookup.CustomerName(now[3]), "packBefore": was[0], "packAfter": now[0],
                           "shelfBefore": was[1], "shelfAfter": now[1], "outcomeBefore": was[2], "outcomeAfter": now[2]})
    orders.sort(key=lambda o: (o["shelfAfter"] or "9999", o["salesOrderId"]))
    first = lambda used: min(used) if used else None
    fb, fa = first(b["used"]), first(a["used"])
    sa = a["score"]
    if fb != fa:
        packed = f"The plan packs from this delivery from {when(fa)} (was {when(fb)})." if fa and fb else (
            f"The plan now packs from this delivery from {when(fa)}." if fa else f"The plan no longer packs from this delivery (it did from {when(fb)}).")
    else:
        packed = f"The plan packs from this delivery from {when(fa)}, as before." if fa else "The plan does not pack from this delivery."
    if orders:
        late = sum(1 for o in orders if (o["shelfAfter"] or "9999") > (o["shelfBefore"] or "9999"))
        moved = f"{len(orders)} order{'s' if len(orders) != 1 else ''} moved ({late} later, {len(orders) - late} earlier)."
    else:
        moved = "No order moved: the plan has enough of every part around that day."
    summary = (f"{packed} {moved} {sa.get('withDecisions')} of {sa.get('christmasOrders')} Christmas orders on the shelf in time "
               f"(was {b['score'].get('withDecisions')}).")
    return json.dumps({"orders": orders, "packedFrom": {"before": b["used"], "after": a["used"]},
                       "score": {"before": b["score"], "after": sa},
                       "holdsUpTo": {"before": b.get("holdsUpTo"), "after": a.get("holdsUpTo")}, "summary": summary})
}

/// Puts back what supplier notices changed in SCO, newest first: the old values, and deletes what a notice
/// created. Used by the demo reset (changes made at least <var>minutes</var> ago) and by Undo (only
/// <var>messageId</var>'s). Returns how many changes it put back.
ClassMethod Revert(minutes As %Integer = 0, messageId As %Integer = 0) As %Integer [ Language = python ]
{
    import iris, json
    from datetime import datetime, timezone

    sco = iris.cls("TwelveDays.Util.SCO")
    now = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")
    rows = list(iris.sql.exec("SELECT ID, messageId, objectType, %EXACT(objectId), field, \"before\" FROM TwelveDays_Data.UBLChange "
                              "WHERE revertedAt IS NULL AND changedAt <= DATEADD('mi', ?, GETUTCDATE()) "
                              "AND (? = 0 OR messageId = ?) ORDER BY ID DESC", -int(minutes), int(messageId), int(messageId)))
    path = {"SupplyShipment": "/supplyshipments/", "SupplyShipmentLine": "/supplyshipmentlines/"}
    done, messages = 0, set()
    for rid, mid, obj_type, obj_id, field, before in rows:
        if field == "*":
            r = json.loads(sco.CallJSON("DELETE", "scdata", path[obj_type] + obj_id, ""))
            ok = int(r["status"]) in (200, 201, 204, 404)
        else:
            value = before if before not in (None, "") else None
            if field == "quantityShipped" and value is not None:
                value = float(value)
            r = json.loads(sco.CallJSON("PATCH", "scdata", path[obj_type] + obj_id, json.dumps({field: value})))
            ok = int(r["status"]) in (200, 201)
        if not ok:
            raise RuntimeError(f"SCO refused to put back {obj_type} {obj_id}: {r}")
        iris.sql.exec("UPDATE TwelveDays_Data.UBLChange SET revertedAt = ? WHERE ID = ?", now, rid)
        messages.add(mid)
        done += 1
    for mid in messages:
        iris.sql.exec("UPDATE TwelveDays_Data.UBLMessage SET undoneAt = ? WHERE ID = ?", now, mid)
    return done
}

/// Undoes one supplier notice: puts SCO back as it was before it and plans again. Returns how many changes
/// it put back; throws "nothing to undo" when it changed nothing or was undone already.
ClassMethod Undo(messageId As %Integer) As %Integer
{
    set n = 0
    &sql(SELECT COUNT(*) INTO :n FROM TwelveDays_Data.UBLChange WHERE messageId = :messageId AND revertedAt IS NULL)
    if n = 0 throw ##class(%Exception.General).%New("Nothing", , , "this notice has no change in SCO to undo")
    set done = ..Revert(0, messageId)
    do ##class(TwelveDays.Plan.Packing).Replan(300)
    return done
}

/// The ship notices received (in) or sent (out), or both, newest first (at most <var>max</var> of each), without
/// the XML: a JSON list for GET /ubl.
ClassMethod List(direction As %String = "", max As %Integer = 300) As %String [ Language = python ]
{
    import iris, json
    lookup = iris.cls("TwelveDays.Util.Lookup")
    out = []
    if not direction:
        # The newest of each, so a long run of store notices never hides the supplier ones.
        me = iris.cls("TwelveDays.UBL.Inbound")
        return json.dumps(json.loads(me.List("in", max)) + json.loads(me.List("out", max)))
    for row in iris.sql.exec(
            f"SELECT TOP {int(max)} ID, direction, docType, docId, %EXACT(partyId), %EXACT(orderId), %EXACT(shipmentId), status, note, "
            "channel, moved, createdAt, undoneAt FROM TwelveDays_Data.UBLMessage WHERE direction = ? ORDER BY ID DESC", direction):
        mid, d, typ, doc, party, order, ship, status, note, channel, moved, created, undone = row
        name = (lookup.CustomerName(party) if d == "out" else lookup.SupplierName(party)) if party else ""
        changes = list(iris.sql.exec("SELECT COUNT(*) FROM TwelveDays_Data.UBLChange WHERE messageId = ? AND revertedAt IS NULL", mid))[0][0]
        out.append({"id": int(mid), "direction": d, "docType": typ or "", "docId": doc or "", "partyId": party or "", "party": name or party or "",
                    "orderId": order or "", "shipmentId": ship or "", "status": status, "note": note or "", "channel": channel or "",
                    "moved": json.loads(moved) if moved else None, "createdAt": str(created).replace(" ", "T") + "Z" if created else None,
                    "undoneAt": str(undone).replace(" ", "T") + "Z" if undone else None, "canUndo": int(changes) > 0})
    return json.dumps(out)
}

}
