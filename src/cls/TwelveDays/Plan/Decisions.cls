/// Turns the packing plan into SCO Issues Sam can work through: one per customer with orders to
/// re-promise, one per order to pack early, and one per inbound shipment or purchase order worth
/// chasing. Run after every plan; see TwelveDays.Util.Issues for how Issues are kept in step.
/// Each names <class>TwelveDays.BP.DecisionAnalysis</class> as its process: SCO's issue analysis
/// prices how it can end and waits for Sam's answer (see <class>TwelveDays.Plan.Options</class>).
Class TwelveDays.Plan.Decisions
{

Parameter PREFIX = "PLAN-";

/// The business process SCO's issue analysis runs for these Issues.
Parameter PROCESS = "TwelveDays.BP.DecisionAnalysis";

ClassMethod Raise() As %String [ Language = python ]
{
    import iris, json
    from collections import defaultdict
    from datetime import date, timedelta

    lookup = iris.cls("TwelveDays.Util.Lookup")
    prefix = iris.cls("TwelveDays.Plan.Decisions")._GetParameter("PREFIX")
    today = date.fromisoformat(iris.cls("TwelveDays.Util.Dates")._GetParameter("ASOF"))
    q = lambda sql, *a: list(iris.sql.exec(sql, *a))

    def day(v):
        if v in (None, ""):
            return None
        text = str(v)
        return date(1840, 12, 31) + timedelta(days=int(text)) if text.isdigit() else date.fromisoformat(text[:10])

    def urgency(pack):
        days = (pack - today).days
        return 1 if days <= 1 else 2 if days <= 4 else 3

    wanted = {}

    by_customer = defaultdict(list)
    for oid, cust, value, promised, on, pack in q(
            "SELECT %EXACT(salesOrderId), %EXACT(customerId), orderValue, committedDelivery, decidedOnShelf, decidedPackDay "
            "FROM TwelveDays_Data.PlanOrder WHERE repromise = 1"):
        by_customer[cust].append((oid, float(value), day(promised), day(on), day(pack)))
    for cust, orders in by_customer.items():
        latest = max(o[3] for o in orders)
        wanted[f"{prefix}REPROMISE-{cust}"] = {
            "description": (f"Re-promise {len(orders)} order{'s' if len(orders) > 1 else ''} for "
                            f"{lookup.CustomerName(cust)}: on the shelf by {latest:%d %b}, now promised after Christmas"),
            "triggerType": "externalEvent", "impactedObjectType": "Customer", "impactedObjectId": cust,
            "severity": 2, "urgency": urgency(min(o[4] for o in orders)),
        }

    for oid, cust, ship_by, pack in q(
            "SELECT %EXACT(salesOrderId), %EXACT(customerId), requestShipDate, decidedPackDay "
            "FROM TwelveDays_Data.PlanOrder WHERE outcome = 'ShipEarly'"):
        pack, ship_by = day(pack), day(ship_by)
        # PLAN-EARLY- and an order uuid make 47 characters: SCO's issue analysis takes uids of at most 50
        # (SC.Core.BP.Message.RunIssueAnalysisRequest.issueId), although an Issue's uid may hold 256.
        wanted[f"{prefix}EARLY-{oid}"] = {
            "description": (f"Pack order {oid[:8]} for {lookup.CustomerName(cust)} on {pack:%d %b} instead of "
                            f"{ship_by:%d %b} so it is on the shelf by Christmas Eve"),
            "triggerType": "externalEvent", "impactedObjectType": "SalesOrder", "impactedObjectId": oid,
            "severity": 1, "urgency": urgency(pack),
        }

    for rid, kind, supplier, orders, value, slip, needed in q(
            "SELECT %EXACT(receiptId), kind, %EXACT(supplierId), ordersAtRisk, valueAtRisk, worstSlipDays, neededBy "
            "FROM TwelveDays_Data.PlanReceipt WHERE ordersAtRisk > 0"):
        needed = day(needed)
        what = "shipment" if kind == "SupplyShipment" else "PO"
        wanted[f"{prefix}CHASE-{rid}"] = {
            "description": (f"Chase {what} {rid[:8]} from {lookup.SupplierName(supplier)}: needed {needed:%d %b}; "
                            f"{orders} Christmas orders (${float(value):,.0f}) miss if it is {slip} days late"),
            "triggerType": "externalEvent", "impactedObjectType": kind, "impactedObjectId": rid,
            "severity": 1 if int(orders) >= 5 else 2, "urgency": urgency(needed),
        }

    # What SCO's analysis will price for each one, as a fingerprint: the Issue's own text is cut to 128
    # characters, so it can stay the same while the figures behind it change.
    import hashlib
    for uid, issue in wanted.items():
        issue["_inputs"] = hashlib.sha1(iris.cls("TwelveDays.Plan.Options").Analyse(uid).encode()).hexdigest()

    return iris.cls("TwelveDays.Util.Issues").Sync(prefix, json.dumps(wanted),
                                                    "the latest packing plan no longer calls for it.",
                                                    iris.cls("TwelveDays.Plan.Decisions")._GetParameter("PROCESS"))
}

}
