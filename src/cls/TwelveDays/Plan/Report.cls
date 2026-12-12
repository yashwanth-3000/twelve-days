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
        "summary": summary, "days": days, "orders": orders, "receipts": receipts, "decisions": decisions,
    })
}

}
