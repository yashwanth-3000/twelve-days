/// The packing plan for the run-up to Christmas: which day each open basket can be packed, when its
/// order reaches the customer's shelf, and what would get more Christmas orders there in time.
///
/// <h3>Rules</h3>
/// <ul>
/// <li>A basket is packed only when every part in its bill of materials is there (all or nothing).
/// Parts come from on-hand lots first expiring first, and only from lots with more than 21 days
/// left on the pack day (the same rule as the lot API), then from inbound stock in arrival order.</li>
/// <li>In-transit shipments arrive on their ETA and what is left on open purchase orders on the
/// requested delivery day (today if either has passed).</li>
/// <li>Baskets are taken in the order the customers need them: requested delivery day, then the
/// day the order was placed. No basket is packed before the requested ship day.</li>
/// <li>The warehouse packs at most CAPACITY baskets a day: the median it shipped on the days in
/// the history. It is closed on Christmas Day.</li>
/// <li>An order reaches the shelf when its last basket is packed plus the longest transit seen in
/// the history (measured, not assumed).</li>
/// </ul>
///
/// <h3>Decisions</h3>
/// <ul>
/// <li><b>Ship early</b>: a Christmas order whose requested ship day is too late for the transit is
/// packed early enough to arrive by Christmas Eve.</li>
/// <li><b>Re-promise</b>: a Christmas order promised after Christmas that the plan gets there in
/// time gets a new promise date.</li>
/// <li><b>Chase</b>: for every inbound shipment or purchase order that Christmas baskets are packed
/// from, the plan is run again with it as late as its supplier has ever been. Those that would cost
/// Christmas orders are worth chasing, and the orders lost are the price of not chasing.</li>
/// </ul>
/// The summary also carries stress tests: the Christmas orders that still make it if every
/// supplier is as late as it has ever been, if the lots in zones the humidity forecast flags are
/// lost, or both.
Class TwelveDays.Plan.Packing
{

/// Christmas Eve: an order is in time when it is on the shelf by this day.
Parameter CHRISTMASEVE = "2026-12-24";

/// Last day planned.
Parameter HORIZON = "2027-01-31";

/// Days the warehouse does not pack.
Parameter CLOSED = "2026-12-25,2027-01-01";

/// Lock taken around a re-plan; readers of the plan take it shared, so they never see a plan
/// that is half written.
Parameter LOCK = "^TwelveDays.Plan";

/// Plans again from the current SCO data and brings everything built on the plan in step: the
/// cubes behind the KPIs and dashboard (all of them, so the KPIs follow new SCO data too) and the
/// decision Issues. One re-plan at a time: POST /plan/refresh and the hourly humidity job can ask
/// at once, and the second waits up to <var>wait</var> seconds, then throws an exception named Busy.
/// Returns {"summary", "issues"} as JSON.
ClassMethod Replan(wait As %Integer = 60) As %String
{
    lock +@..#LOCK:wait
    if '$test throw ##class(%Exception.General).%New("Busy", , , "another re-plan is running; try again in a minute")
    try {
        do ##class(TwelveDays.Util.Lookup).Clear()
        // One transaction for the five plan tables and the summary: if the plan fails part way, they
        // roll back to the last whole plan instead of staying half written.
        tstart
        set summary = ..Run()
        tcommit
        set cubes = ##class(TwelveDays.Setup.Analytics).#CUBES
        for i = 1:1:$length(cubes, ",") {
            $$$ThrowOnError(##class(%DeepSee.Utils).%BuildCube($piece(cubes, ",", i), 0, 0))
        }
        set issues = ##class(TwelveDays.Plan.Decisions).Raise()
        // When this re-plan, its cubes and its Issues were all done, at the warehouse (like a forecast's
        // receivedAt), so a caller can tell a plan made after some change from one made before it.
        set ^TwelveDays.Plan("plannedAt") = ##class(TwelveDays.Weather.Ingest).LocalNow()
        lock -@..#LOCK
        // The stores hear about the orders packed on the plan's first day as UBL ship notices, sent through the
        // production in a process of its own, so the caller does not wait for them.
        job ##class(TwelveDays.UBL.Outbound).SendDayOne()
    } catch ex {
        trollback:$tlevel
        lock -@..#LOCK
        throw ex
    }
    return {"summary": ({}.%FromJSON(summary)), "issues": ({}.%FromJSON(issues))}.%ToJSON()
}

/// The plan after Sam's answer to a decision, started as a background job by
/// TwelveDays.BP.DecisionAnalysis. Waits up to two minutes for a re-plan already running; a failure is
/// logged, not thrown.
ClassMethod ReplanAfterDecision()
{
    try {
        do ..Replan(120)
    } catch ex {
        do ##class(%SYS.System).WriteToConsoleLog("Twelve Days: plan after a decision failed: "_ex.DisplayString(), 0, 1)
    }
}

/// Waits up to <var>wait</var> seconds for any re-plan to finish and keeps it from starting until
/// EndRead() is called. Returns 0 if the re-plan did not finish in time.
ClassMethod BeginRead(wait As %Integer = 30) As %Boolean
{
    lock +@..#LOCK#"S":wait
    return $test
}

ClassMethod EndRead()
{
    lock -@..#LOCK#"S"
}

/// Runs the plan, stores PlanOrder, PlanReceipt, PlanDay, PlanPick, PlanPack and PlanLot, and returns a JSON summary.
ClassMethod Run() As %String [ Language = python ]
{
    import iris, json
    plan = iris.cls("TwelveDays.Plan.Packing")
    inputs = plan.Inputs()
    result = json.loads(plan.Simulate(inputs, "{}"))
    return plan.Store(inputs, result)
}

/// Reads everything the plan needs from SCO's tables into one JSON document.
ClassMethod Inputs() As %String [ Language = python ]
{
    import iris, json, statistics
    from collections import defaultdict
    from datetime import date

    q = lambda sql, *a: list(iris.sql.exec(sql, *a))
    day = lambda v: str(v)[:10] if v else None
    today = iris.cls("TwelveDays.Util.Dates")._GetParameter("ASOF")

    bom = defaultdict(dict)
    for basket, part, n in q("SELECT %EXACT(productId), %EXACT(itemId), quantity FROM SC_Data.BOM"):
        bom[basket][part] = float(n)

    shipped = defaultdict(float)
    for line, n in q("SELECT %EXACT(salesOrderLineId), quantityShipped FROM SC_Data.SalesShipmentLine"):
        shipped[line] += float(n or 0)
    baskets = []
    for (line, order, customer, product, qty, value, placed, ship_by, wanted, promised) in q(
            "SELECT %EXACT(l.uid), %EXACT(o.uid), %EXACT(o.customerId), %EXACT(l.productId), l.quantity, l.value, "
            "o.orderPlacedDate, o.requestedShipDate, o.requestedDeliveryDate, o.committedDeliveryDate "
            "FROM SC_Data.SalesOrderLine l JOIN SC_Data.SalesOrder o ON o.uid = l.salesOrderId "
            "WHERE o.orderStatus IN ('OPEN', 'PARTIALSHIP')"):
        left = int(round(float(qty) - shipped[line]))
        for i in range(left):
            baskets.append({"line": line, "unit": i, "order": order, "customer": customer, "product": product,
                            "value": float(value) / float(qty), "placed": day(placed), "shipBy": day(ship_by),
                            "wanted": day(wanted), "promised": day(promised)})

    lots = [{"part": p, "lot": u, "expires": day(e), "qty": float(n)} for u, p, e, n in q(
        "SELECT %EXACT(uid), %EXACT(productId), expirationDate, quantity FROM SC_Data.ProductInventory WHERE quantity > 0")]

    receipts = []
    for ship, supplier, part, n, eta in q(
            "SELECT %EXACT(s.uid), %EXACT(s.supplierId), %EXACT(l.productId), l.quantityShipped, s.estimatedTimeOfArrival "
            "FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.SupplyShipment s ON s.uid = l.supplyShipmentId "
            "WHERE s.actualTimeOfArrival IS NULL"):
        receipts.append({"id": ship, "kind": "SupplyShipment", "supplier": supplier, "part": part,
                         "qty": float(n), "due": day(eta)})
    on_ships = defaultdict(float)
    for line, n in q("SELECT %EXACT(purchaseOrderLineId), quantityShipped FROM SC_Data.SupplyShipmentLine"):
        on_ships[line] += float(n or 0)
    for line, po, supplier, part, n, wanted in q(
            "SELECT %EXACT(l.uid), %EXACT(o.uid), %EXACT(o.supplierId), %EXACT(l.productId), l.quantity, o.requestedDeliveryDate "
            "FROM SC_Data.PurchaseOrderLine l JOIN SC_Data.PurchaseOrder o ON o.uid = l.purchaseOrderId "
            "WHERE o.orderStatus IN ('OPEN', 'PARTIALSHIP')"):
        left = float(n) - on_ships[line]
        if left > 0:
            receipts.append({"id": po, "kind": "PurchaseOrder", "supplier": supplier, "part": part,
                             "qty": left, "due": day(wanted)})

    # Measured from the history: worst lateness per supplier (delivered vs ETA), longest transit to a
    # customer, and the median number of baskets shipped per day.
    worst = defaultdict(int)
    for supplier, eta, arrived in q("SELECT %EXACT(supplierId), estimatedTimeOfArrival, actualTimeOfArrival "
                                    "FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival IS NOT NULL"):
        late = (date.fromisoformat(day(arrived)) - date.fromisoformat(day(eta))).days
        worst[supplier] = max(worst[supplier], late)
    transit = max((date.fromisoformat(day(a)) - date.fromisoformat(day(s))).days for s, a in q(
        "SELECT actualShipDate, actualTimeOfArrival FROM SC_Data.SalesShipment WHERE actualTimeOfArrival IS NOT NULL"))
    per_day = defaultdict(float)
    for shipped_on, n in q("SELECT s.actualShipDate, l.quantityShipped FROM SC_Data.SalesShipmentLine l "
                           "JOIN SC_Data.SalesShipment s ON s.uid = l.salesShipmentId WHERE l.quantityShipped > 0"):
        per_day[day(shipped_on)] += float(n)
    capacity = int(statistics.median(per_day.values()))

    cls = iris.cls("TwelveDays.Plan.Packing")
    return json.dumps({
        "today": today, "christmasEve": cls._GetParameter("CHRISTMASEVE"), "horizon": cls._GetParameter("HORIZON"),
        "closed": cls._GetParameter("CLOSED").split(","), "minDays": int(iris.cls("TwelveDays.Util.Dates")._GetParameter("MINDAYS")),
        "transitDays": transit, "capacity": capacity, "worstSlip": worst,
        "bom": bom, "baskets": baskets, "lots": lots, "receipts": receipts,
    })
}

/// Plans every basket for <var>inputs</var> (from Inputs()) under <var>options</var>:
/// {"shipEarly": true} packs Christmas orders early enough for the transit;
/// {"slip": {"receiptId": days}} delays inbound; {"slipAll": true} delays every receipt by its
/// supplier's worst lateness; {"lose": [lot uids]} plans without those lots;
/// {"until": "YYYY-MM-DD"} stops planning after that day.
/// Returns, per basket, the pack day, the receipts it was packed from and its picks:
/// [part, lot uid or receipt id, quantity] for every lot or receipt a part was taken from.
ClassMethod Simulate(inputs As %String, options As %String = "{}") As %String [ Language = python ]
{
    import json
    from datetime import date, timedelta

    I = json.loads(inputs) if isinstance(inputs, str) else inputs
    O = json.loads(options) if isinstance(options, str) else options
    D = date.fromisoformat
    today, eve, transit = D(I["today"]), D(I["christmasEve"]), I["transitDays"]
    last = D(O.get("until") or I["horizon"])
    closed = {D(x) for x in I["closed"]}
    margin = timedelta(days=I["minDays"])
    slip = O.get("slip", {})

    lose = set(O.get("lose", []))
    stock = {}
    for l in sorted(I["lots"], key=lambda l: (l["expires"], l["lot"])):
        if l["lot"] not in lose:
            stock.setdefault(l["part"], []).append([D(l["expires"]), l["qty"], l["lot"]])
    inbound = {}
    for r in I["receipts"]:
        late = I["worstSlip"].get(r["supplier"], 0) if O.get("slipAll") else slip.get(r["id"], 0)
        arrive = max(today, D(r["due"]) + timedelta(days=late))
        inbound.setdefault(r["part"], []).append([arrive, r["qty"], r["id"]])
    for p in inbound:
        inbound[p].sort(key=lambda r: (r[0], r[2]))

    def earliest(b):
        start = max(today, D(b["shipBy"]))
        if O.get("shipEarly") and D(b["wanted"]) <= eve:
            start = max(today, min(start, eve - timedelta(days=transit)))
        return start

    queue = sorted(I["baskets"], key=lambda b: (b["wanted"], b["placed"], b["line"], b["unit"]))
    starts = [earliest(b) for b in queue]
    packed = {}
    x = today
    while x <= last and len(packed) < len(queue):
        room = 0 if x in closed else I["capacity"]
        fresh = x + margin
        for i, b in enumerate(queue):
            if room == 0:
                break
            key = f'{b["line"]}#{b["unit"]}'
            if key in packed or starts[i] > x:
                continue
            need = I["bom"][b["product"]]
            if all(sum(q for e, q, _ in stock.get(p, []) if e > fresh) +
                   sum(q for a, q, _ in inbound.get(p, []) if a <= x) >= n - 1e-9 for p, n in need.items()):
                used, picks = set(), []
                for p, n in need.items():
                    for lot in stock.get(p, []):
                        if n <= 1e-9:
                            break
                        if lot[0] > fresh and lot[1] > 0:
                            t = min(n, lot[1]); lot[1] -= t; n -= t
                            picks.append([p, lot[2], t])
                    for r in inbound.get(p, []):
                        if n <= 1e-9:
                            break
                        if r[0] <= x and r[1] > 0:
                            t = min(n, r[1]); r[1] -= t; n -= t
                            used.add(r[2])
                            picks.append([p, r[2], t])
                packed[key] = {"day": x.isoformat(), "from": sorted(used), "picks": picks}
                room -= 1
        x += timedelta(days=1)
    return json.dumps(packed)
}

/// Works out the outcomes and decisions from the two plans and the chase runs, stores them, and
/// returns the summary.
ClassMethod Store(inputs As %String, asIs As %String) As %String [ Language = python ]
{
    import iris, json
    from collections import defaultdict
    from datetime import date, timedelta

    plan = iris.cls("TwelveDays.Plan.Packing")
    I = json.loads(inputs)
    A = json.loads(asIs) if isinstance(asIs, str) else asIs
    E = json.loads(plan.Simulate(inputs, json.dumps({"shipEarly": True})))
    D = date.fromisoformat
    eve, transit = D(I["christmasEve"]), I["transitDays"]

    orders = {}
    for b in I["baskets"]:
        o = orders.setdefault(b["order"], {"customer": b["customer"], "keys": [], "value": 0.0, "shipBy": b["shipBy"],
                                           "wanted": b["wanted"], "promised": b["promised"]})
        o["keys"].append(f'{b["line"]}#{b["unit"]}')
        o["value"] += b["value"]

    def shelf(run, o):
        days = [run.get(k, {}).get("day") for k in o["keys"]]
        if None in days:
            return None, None
        packed = max(D(d) for d in days)
        return packed, packed + timedelta(days=transit)

    def in_time(run, o):
        on = shelf(run, o)[1]
        return on is not None and on <= eve

    christmas = [oid for oid, o in orders.items() if D(o["wanted"]) <= eve]
    made = {oid for oid in christmas if in_time(E, orders[oid])}

    # Chase: every receipt a Christmas basket is packed from, run again as late as its supplier has been.
    used_for = defaultdict(set)
    first_use = {}
    for oid in christmas:
        for k in orders[oid]["keys"]:
            p = E.get(k)
            for rid in (p or {}).get("from", []):
                used_for[rid].add(oid)
                first_use[rid] = min(first_use.get(rid, p["day"]), p["day"])
    receipts = {}
    for r in I["receipts"]:
        e = receipts.setdefault(r["id"], {"kind": r["kind"], "supplier": r["supplier"], "parts": defaultdict(float), "due": r["due"]})
        e["parts"][r["part"]] += r["qty"]
    until = (eve - timedelta(days=transit)).isoformat()
    lost_by = {}
    for rid in sorted(used_for):
        days = I["worstSlip"].get(receipts[rid]["supplier"], 0)
        if days <= 0:
            lost_by[rid] = set()
            continue
        late = json.loads(plan.Simulate(inputs, json.dumps({"shipEarly": True, "slip": {rid: days}, "until": until})))
        lost_by[rid] = {oid for oid in made if not in_time(late, orders[oid])}

    # ---- store
    for table in ("TwelveDays_Data.PlanOrder", "TwelveDays_Data.PlanReceipt", "TwelveDays_Data.PlanDay",
                  "TwelveDays_Data.PlanPick", "TwelveDays_Data.PlanPack", "TwelveDays_Data.PlanLot"):
        if list(iris.sql.exec(f"SELECT COUNT(*) FROM {table}"))[0][0]:
            iris.sql.exec(f"DELETE FROM {table}")
    counts = defaultdict(int)
    for oid, o in orders.items():
        pack, on = shelf(A, o)
        dpack, don = shelf(E, o)
        wanted = D(o["wanted"]) <= eve
        if not wanted:
            outcome = "AfterChristmas"
        elif on and on <= eve:
            outcome = "OnShelf"
        elif don and don <= eve:
            outcome = "ShipEarly"
        else:
            outcome = "Misses"
        repromise = wanted and D(o["promised"]) > eve and don is not None and don <= eve
        counts[outcome] += 1
        counts["Repromise"] += 1 if repromise else 0
        deps = sorted({rid for k in o["keys"] for rid in (E.get(k) or {}).get("from", [])})
        row = {"salesOrderId": oid, "customerId": o["customer"], "baskets": len(o["keys"]),
               "orderValue": round(o["value"], 2), "wantedByChristmas": 1 if wanted else 0, "outcome": outcome,
               "repromise": 1 if repromise else 0, "dependsOn": ",".join(deps)[:2000]}
        dates = {"requestShipDate": o["shipBy"], "requestedDelivery": o["wanted"], "committedDelivery": o["promised"],
                 "packDay": pack and pack.isoformat(), "onShelf": on and on.isoformat(),
                 "decidedPackDay": dpack and dpack.isoformat(), "decidedOnShelf": don and don.isoformat()}
        dates = {k: v for k, v in dates.items() if v}
        cols = list(row) + list(dates)
        marks = ["?"] * len(row) + ["TO_DATE(?, 'YYYY-MM-DD')"] * len(dates)
        iris.sql.exec(f"INSERT INTO TwelveDays_Data.PlanOrder ({', '.join(cols)}) VALUES ({', '.join(marks)})",
                      *row.values(), *dates.values())

    today = D(I["today"])
    for rid, oids in used_for.items():
        r = receipts[rid]
        lost = lost_by.get(rid, set())
        row = {"receiptId": rid, "kind": r["kind"], "supplierId": r["supplier"],
               "parts": ", ".join(f"{p} x {q:,.0f}" for p, q in sorted(r["parts"].items()))[:500],
               "overdue": 1 if D(r["due"]) < today else 0, "worstSlipDays": I["worstSlip"].get(r["supplier"], 0),
               "ordersAtRisk": len(lost), "valueAtRisk": round(sum(orders[o]["value"] for o in lost), 2)}
        iris.sql.exec(f"INSERT INTO TwelveDays_Data.PlanReceipt ({', '.join(row)}, expected, neededBy) "
                      f"VALUES ({', '.join('?' * len(row))}, TO_DATE(?, 'YYYY-MM-DD'), TO_DATE(?, 'YYYY-MM-DD'))",
                      *row.values(), max(today, D(r["due"])).isoformat(), first_use[rid])

    wanted_keys = {k for oid in christmas for k in orders[oid]["keys"]}
    per_day = defaultdict(lambda: [0, 0])
    for k, p in E.items():
        per_day[p["day"]][0] += 1
        per_day[p["day"]][1] += 1 if k in wanted_keys else 0
    closed = set(I["closed"])
    for d, (n, c) in sorted(per_day.items()):
        iris.sql.exec("INSERT INTO TwelveDays_Data.PlanDay (packDay, baskets, christmasBaskets, capacity) "
                      "VALUES (TO_DATE(?, 'YYYY-MM-DD'), ?, ?, ?)", d, n, c, 0 if d in closed else I["capacity"])

    # The floor's lists for each day of the plan with today's decisions: what to pick from which lot
    # or delivery, and which baskets to pack for which order.
    kind = {r["id"]: r["kind"] for r in I["receipts"]}
    basket = {f'{b["line"]}#{b["unit"]}': b for b in I["baskets"]}
    picks, packs, lots = defaultdict(float), defaultdict(int), defaultdict(float)
    for k, p in E.items():
        b = basket[k]
        packs[(p["day"], b["order"], b["product"])] += 1
        for part, source, n in p.get("picks", []):
            picks[(p["day"], part, source)] += n
            lots[(b["order"], b["line"], part, source)] += n
    for (d, part, source), n in sorted(picks.items()):
        iris.sql.exec("INSERT INTO TwelveDays_Data.PlanPick (packDay, partId, source, sourceKind, quantity) "
                      "VALUES (TO_DATE(?, 'YYYY-MM-DD'), ?, ?, ?, ?)", d, part, source, kind.get(source, "Lot"), round(n, 4))
    # And per order line, the lots (or deliveries) its baskets are packed from: the store's ship notice lists them.
    for (oid, line, part, source), n in sorted(lots.items()):
        iris.sql.exec("INSERT INTO TwelveDays_Data.PlanLot (salesOrderId, salesOrderLineId, partId, source, sourceKind, quantity) "
                      "VALUES (?, ?, ?, ?, ?, ?)", oid, line, part, source, kind.get(source, "Lot"), round(n, 4))
    for (d, oid, product), n in sorted(packs.items()):
        o = orders[oid]
        iris.sql.exec("INSERT INTO TwelveDays_Data.PlanPack (packDay, salesOrderId, customerId, productId, baskets, "
                      "wantedByChristmas, shipEarly) VALUES (TO_DATE(?, 'YYYY-MM-DD'), ?, ?, ?, ?, ?, ?)",
                      d, oid, o["customer"], product, n, 1 if D(o["wanted"]) <= eve else 0,
                      1 if D(o["wanted"]) <= eve and D(d) < D(o["shipBy"]) else 0)

    # Stress tests: how many Christmas orders still make it if every supplier is as late as it has
    # ever been, if the lots in zones forecast to get too damp are lost, or both.
    damp = []
    report = json.loads(iris.cls("TwelveDays.Humidity.Report").Build("LOC-WARE-001"))
    for z in report.get("zones", []):
        for lot in z.get("lotsAtRisk") or []:
            damp += [str(u) for (u,) in iris.sql.exec(
                "SELECT %EXACT(uid) FROM SC_Data.ProductInventory WHERE lotNumber = ?", lot["lotNumber"])]
    def survives(options):
        run = json.loads(plan.Simulate(inputs, json.dumps({"shipEarly": True, "until": until, **options})))
        return sum(1 for oid in christmas if in_time(run, orders[oid]))
    stress = {"suppliersAtWorst": survives({"slipAll": True}), "dampLotsLost": survives({"lose": damp}),
              "both": survives({"slipAll": True, "lose": damp}), "dampLots": len(damp)}
    # And how far the plan bends before it breaks: every open delivery the same number of days later
    # than due (0 to 14), with and without the damp lots. One plan per day of delay, so the first day
    # where fewer Christmas orders make it is the plan's real margin.
    late_by = lambda extra: [survives({"slip": {r["id"]: d for r in I["receipts"]}, **extra}) for d in range(15)]
    stress["lateBy"] = late_by({})
    stress["lateByDamp"] = late_by({"lose": damp})
    stress["holdsUpTo"] = next((d - 1 for d, n in enumerate(stress["lateBy"]) if n < len(christmas)), 14)

    as_promised = sum(1 for oid in christmas if D(orders[oid]["promised"]) <= eve)
    summary = {
        "christmasOrders": len(christmas), "asPromised": as_promised,
        "plan": counts["OnShelf"], "withDecisions": len(made),
        "shipEarly": counts["ShipEarly"], "repromise": counts["Repromise"], "misses": counts["Misses"],
        "toChase": sum(1 for l in lost_by.values() if l), "receiptsChecked": len(used_for),
        "transitDays": transit, "capacity": I["capacity"], "worstSlip": I["worstSlip"],
        "basketsUnplanned": len(I["baskets"]) - len(E), "stress": stress,
    }
    iris.gref("^TwelveDays.Plan")["summary"] = json.dumps(summary)
    return json.dumps(summary)
}

}
