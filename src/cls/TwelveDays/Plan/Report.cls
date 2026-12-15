/// The packing plan as one JSON document: the Christmas scoreboard, the stress tests, the daily
/// packing schedule, every open order with its outcome, the inbound Christmas baskets are packed
/// from, and the decisions with the status Sam gave them in SCO.
Class TwelveDays.Plan.Report
{

ClassMethod Build(outcome As %String = "", customer As %String = "") As %String [ Language = python ]
{
    import iris, json
    from datetime import date, timedelta

    lookup = iris.cls("TwelveDays.Util.Lookup")
    q = lambda sql, *a: list(iris.sql.exec(sql, *a))

    def iso(v):
        if v in (None, ""):
            return None
        text = str(v)
        return (date(1840, 12, 31) + timedelta(days=int(text))).isoformat() if text.isdigit() else text[:10]

    summary = json.loads(iris.gref("^TwelveDays.Plan")["summary"] or "{}")

    days = [{"day": iso(d), "baskets": int(n), "christmasBaskets": int(c), "capacity": int(cap)}
            for d, n, c, cap in q("SELECT packDay, baskets, christmasBaskets, capacity FROM TwelveDays_Data.PlanDay ORDER BY packDay")]

    sql = ("SELECT %EXACT(salesOrderId), %EXACT(customerId), baskets, orderValue, requestShipDate, requestedDelivery, "
           "committedDelivery, wantedByChristmas, packDay, onShelf, decidedPackDay, decidedOnShelf, outcome, repromise, dependsOn "
           "FROM TwelveDays_Data.PlanOrder WHERE 1 = 1")
    args = []
    if outcome:
        sql += " AND outcome = ?"
        args.append(outcome)
    if customer:
        sql += " AND customerId = ?"
        args.append(customer)
    sql += " ORDER BY requestedDelivery, salesOrderId"
    orders = []
    for (oid, cust, n, value, ship_by, wanted, promised, xmas, pack, on, dpack, don, out, rep, deps) in q(sql, *args):
        orders.append({
            "salesOrderId": oid, "customerId": cust, "customer": lookup.CustomerName(cust), "baskets": int(n),
            "orderValue": float(value), "requestShipDate": iso(ship_by), "requestedDelivery": iso(wanted),
            "committedDelivery": iso(promised), "wantedByChristmas": bool(xmas),
            "packDay": iso(pack), "onShelf": iso(on), "decidedPackDay": iso(dpack), "decidedOnShelf": iso(don),
            "outcome": out, "repromise": bool(rep), "dependsOn": [d for d in (deps or "").split(",") if d],
        })

    receipts = [{"receiptId": rid, "kind": kind, "supplierId": sup, "supplier": lookup.SupplierName(sup), "parts": parts,
                 "expected": iso(exp), "overdue": bool(late), "worstSlipDays": int(slip), "neededBy": iso(need),
                 "ordersAtRisk": int(n), "valueAtRisk": float(v)}
                for rid, kind, sup, parts, exp, late, slip, need, n, v in q(
                    "SELECT %EXACT(receiptId), kind, %EXACT(supplierId), parts, expected, overdue, worstSlipDays, neededBy, "
                    "ordersAtRisk, valueAtRisk FROM TwelveDays_Data.PlanReceipt ORDER BY neededBy")]

    decisions = [{"uid": uid, "status": status, "severity": int(sev or 0), "urgency": int(urg or 0),
                  "impactedObjectType": typ, "impactedObjectId": obj, "description": desc, "resolutionNote": note}
                 for uid, status, sev, urg, typ, obj, desc, note in q(
                     "SELECT %EXACT(uid), status, severity, urgency, impactedObjectType, %EXACT(impactedObjectId), description, "
                     "resolutionNote FROM SC_Data.Issue WHERE uid %STARTSWITH 'PLAN-' ORDER BY severity, urgency, uid")]

    return json.dumps({
        "asOf": iris.cls("TwelveDays.Util.Dates")._GetParameter("ASOF"),
        "christmasEve": iris.cls("TwelveDays.Plan.Packing")._GetParameter("CHRISTMASEVE"),
        "plannedAt": iris.gref("^TwelveDays.Plan")["plannedAt"],
        "summary": summary, "days": days, "orders": orders, "receipts": receipts, "decisions": decisions,
    })
}

/// One pack day for the warehouse floor, in the plan with today's decisions: the pick list (each
/// part from each lot, by zone, or from an inbound delivery) and the pack list (baskets per order).
/// Returns "" when the day is not in the plan.
ClassMethod Day(packDay As %String) As %String [ Language = python ]
{
    import iris, json
    from datetime import date, timedelta

    lookup = iris.cls("TwelveDays.Util.Lookup")
    q = lambda sql, *a: list(iris.sql.exec(sql, *a))

    def iso(v):
        if v in (None, ""):
            return None
        text = str(v)
        return (date(1840, 12, 31) + timedelta(days=int(text))).isoformat() if text.isdigit() else text[:10]

    num = lambda n: int(n) if float(n) == int(float(n)) else round(float(n), 2)
    found = q("SELECT baskets, christmasBaskets, capacity FROM TwelveDays_Data.PlanDay WHERE packDay = TO_DATE(?, 'YYYY-MM-DD')", packDay)
    if not found:
        return ""
    baskets, christmas, capacity = (int(v) for v in found[0])

    lots, receive = [], []
    for part, source, kind, n in q(
            "SELECT %EXACT(partId), %EXACT(source), sourceKind, quantity FROM TwelveDays_Data.PlanPick "
            "WHERE packDay = TO_DATE(?, 'YYYY-MM-DD')", packDay):
        if kind == "Lot":
            lot = q("SELECT i.lotNumber, i.expirationDate, z.zone FROM SC_Data.ProductInventory i "
                    "LEFT JOIN TwelveDays_Data.LotZone z ON z.lotUid = i.uid WHERE i.uid = ?", source)
            number, expires, zone = lot[0] if lot else (source, None, None)
            lots.append({"zone": zone or "", "partId": part, "part": lookup.ProductName(part), "lotUid": source,
                         "lotNumber": number, "expires": iso(expires), "quantity": num(n)})
        else:
            if kind == "SupplyShipment":
                head = q("SELECT %EXACT(supplierId), estimatedTimeOfArrival FROM SC_Data.SupplyShipment WHERE uid = ?", source)
            else:
                head = q("SELECT %EXACT(supplierId), requestedDeliveryDate FROM SC_Data.PurchaseOrder WHERE uid = ?", source)
            supplier, due = head[0] if head else ("", None)
            receive.append({"kind": kind, "receiptId": source, "supplierId": supplier, "supplier": lookup.SupplierName(supplier),
                            "due": iso(due), "partId": part, "part": lookup.ProductName(part), "quantity": num(n)})
    lots.sort(key=lambda r: (r["zone"], r["part"], r["expires"] or "", r["lotNumber"]))
    receive.sort(key=lambda r: (r["due"] or "", r["supplier"], r["receiptId"], r["part"]))

    packs = []
    for oid, cust, product, n, xmas, early, on in q(
            "SELECT %EXACT(p.salesOrderId), %EXACT(p.customerId), %EXACT(p.productId), p.baskets, p.wantedByChristmas, "
            "p.shipEarly, o.decidedOnShelf FROM TwelveDays_Data.PlanPack p "
            "LEFT JOIN TwelveDays_Data.PlanOrder o ON o.salesOrderId = p.salesOrderId "
            "WHERE p.packDay = TO_DATE(?, 'YYYY-MM-DD')", packDay):
        packs.append({"salesOrderId": oid, "customerId": cust, "customer": lookup.CustomerName(cust), "productId": product,
                      "product": lookup.ProductName(product), "baskets": int(n), "wantedByChristmas": bool(xmas),
                      "shipEarly": bool(early), "onShelf": iso(on)})
    packs.sort(key=lambda r: (not r["shipEarly"], not r["wantedByChristmas"], r["customer"], r["salesOrderId"], r["product"]))

    return json.dumps({"day": packDay, "baskets": baskets, "christmasBaskets": christmas, "capacity": capacity,
                       "pick": lots, "receive": receive, "pack": packs})
}

}
