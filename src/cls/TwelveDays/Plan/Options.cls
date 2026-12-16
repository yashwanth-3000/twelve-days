/// How each plan decision can end, priced, and what the chosen ending changes in SCO.
///
/// <p>SCO's issue analysis runs <class>TwelveDays.BP.DecisionAnalysis</class> for every decision (an
/// SCO Issue raised by <class>TwelveDays.Plan.Decisions</class>). That process asks <method>Analyse</method>
/// for the root cause, the impact and the options, saves them as SCO's IssueAnalysis and
/// ActionScenarios, and waits for Sam's answer through Interoperability Workflow. The answer comes from
/// the Decisions page (SCO's completeissueworkflow API) or from IRIS's Workflow inbox
/// (User Portal). Then <method>Apply</method> carries it out, and the plan is made again.</p>
///
/// <p>Each decision is a call Sam makes, and the options are how that call can end:</p>
/// <ul>
/// <li><b>Pack early</b> (PLAN-EARLY-{order}): A <i>Customer takes it early</i> moves the order's
/// requestedShipDate in SCO to the plan's pack day, so the next plan packs it then; B <i>Customer keeps
/// the date</i> changes nothing, and the order reaches the shelf after Christmas Eve.</li>
/// <li><b>Re-promise</b> (PLAN-REPROMISE-{customer}): A <i>Re-promised</i> moves each order's
/// committedDeliveryDate to the day the plan has it on the shelf; B <i>Promise left as it is</i> changes
/// nothing.</li>
/// <li><b>Chase</b> (PLAN-CHASE-{receipt}): A <i>Confirmed on time</i> changes nothing; B <i>It will be
/// late</i> moves the shipment's estimatedTimeOfArrival (or the purchase order's requestedDeliveryDate)
/// back by as many days as the supplier has ever been late, so the next plan shows what that costs.</li>
/// </ul>
/// <b>costImpact</b> is the value of Christmas orders that end up off the shelf by Christmas Eve (or, for
/// a re-promise, still promised after Christmas) once the option is carried out: lower is better.
/// <b>timeImpact</b> is the days left before the decision has to be acted on (the pack day, or the day the
/// receipt is needed). A is recommended. Every field changed is recorded in
/// <class>TwelveDays.Data.DecisionChange</class> with its value before and after.
Class TwelveDays.Plan.Options
{

/// The analysis of one decision as JSON: severity, urgency, rootCause, impact, recommendation,
/// supporting, options [{optionNumber, optionName, description, costImpact, timeImpact, feasibility,
/// recommended, supportingData, action}] and task {subject, message, actions}. {"nothing": true} when
/// the latest plan no longer calls for it.
ClassMethod Analyse(issueUid As %String) As %String [ Language = python ]
{
    import iris, json
    from datetime import date, timedelta

    lookup = iris.cls("TwelveDays.Util.Lookup")
    prefix = iris.cls("TwelveDays.Plan.Decisions")._GetParameter("PREFIX")
    today = date.fromisoformat(iris.cls("TwelveDays.Util.Dates")._GetParameter("ASOF"))
    eve = date.fromisoformat(iris.cls("TwelveDays.Util.Dates")._GetParameter("CHRISTMASEVE"))
    q = lambda sql, *a: list(iris.sql.exec(sql, *a))

    def day(v):
        if v in (None, ""):
            return None
        text = str(v)
        return date(1840, 12, 31) + timedelta(days=int(text)) if text.isdigit() else date.fromisoformat(text[:10])

    when = lambda d: f"{d:%a} {d.day} {d:%b}"
    money = lambda v: f"${int(float(v) + 0.5):,}"
    plural = lambda n, w: f"{n} {w}{'' if n == 1 else 's'}"
    urgency = lambda d: 1 if d <= 1 else 2 if d <= 4 else 3
    nothing = json.dumps({"nothing": True})

    def finish(case, subject):
        opts = case["options"]
        case["task"] = {"subject": subject[:255], "actions": ",".join(o["optionNumber"] for o in opts),
                        "message": "\n".join([case["rootCause"], "", case["impact"], ""]
                                             + [f"{o['optionNumber']}{' (recommended)' if o['recommended'] else ''}: "
                                                f"{o['optionName']}. {o['description']} {o['supportingData']}" for o in opts]
                                             + ["", "Answer on the Twelve Days Decisions page, or with SCO's "
                                                    "completeissueworkflow API."])}
        return json.dumps(case)

    kind, _, key = issueUid[len(prefix):].partition("-")

    if kind == "EARLY":
        rows = q("SELECT %EXACT(customerId), orderValue, baskets, requestShipDate, decidedPackDay, decidedOnShelf, onShelf "
                 "FROM TwelveDays_Data.PlanOrder WHERE salesOrderId = ? AND outcome = 'ShipEarly'", key)
        if not rows:
            return nothing
        cust, value, baskets, ship_by, pack, on, late_on = rows[0]
        ship_by, pack, on, late_on = day(ship_by), day(pack), day(on), day(late_on)
        name, value, left = lookup.CustomerName(cust), float(value), (pack - today).days
        late_text = f"on the shelf {when(late_on)}" if late_on else "not on the shelf by the end of the plan"
        options = [
            {"optionNumber": "A", "optionName": "Customer takes it early", "recommended": 1, "action": "pack-early",
             "description": f"{name} agrees: pack order {key[:8]} on {when(pack)} instead of {when(ship_by)}.",
             "supportingData": f"On the shelf {when(on)}, before Christmas Eve. Its requested ship date in SCO moves to {when(pack)}.",
             "costImpact": 0, "timeImpact": left, "feasibility": 1 if left >= 0 else 0},
            {"optionNumber": "B", "optionName": "Customer keeps the date", "recommended": 0, "action": "none",
             "description": f"{name} wants it on {when(ship_by)} as ordered.",
             "supportingData": f"Packed from {when(ship_by)}, {late_text}: {money(value)} of Christmas baskets miss Christmas.",
             "costImpact": round(value, 2), "timeImpact": left, "feasibility": 1}]
        return finish({
            "kind": "shipearly", "order": key, "severity": 1, "urgency": urgency(left),
            "rootCause": (f"Order {key[:8]} for {name} ({plural(int(baskets), 'basket')}, {money(value)}) is wanted by "
                          f"Christmas, but packed from its requested ship day {when(ship_by)} it is {late_text}."),
            "impact": f"Packed {when(pack)} instead, it is on the shelf {when(on)}. The plan has the stock and the packing room that day.",
            "recommendation": f"Call {name} by {when(pack)}: pack order {key[:8]} early."[:128],
            "supporting": f"order {key}, value {value:.2f}, pack {pack}, on shelf {on}",
            "options": options}, f"Pack order {key[:8]} early for {name}?")

    if kind == "REPROMISE":
        rows = q("SELECT %EXACT(salesOrderId), orderValue, committedDelivery, decidedOnShelf, decidedPackDay "
                 "FROM TwelveDays_Data.PlanOrder WHERE customerId = ? AND repromise = 1 ORDER BY salesOrderId", key)
        if not rows:
            return nothing
        name = lookup.CustomerName(key)
        value = sum(float(r[1]) for r in rows)
        latest = max(day(r[3]) for r in rows)
        promised = min(day(r[2]) for r in rows)
        first_pack = min(day(r[4]) for r in rows)
        left = (first_pack - today).days
        n = plural(len(rows), "order")
        options = [
            {"optionNumber": "A", "optionName": "Re-promised", "recommended": 1, "action": "repromise",
             "description": f"Tell {name} the {n} reach the shelf by {when(latest)}.",
             "supportingData": f"Each order's committed delivery date in SCO moves to the day the plan has it on the shelf. "
                               f"{name} can plan {money(value)} of baskets for Christmas.",
             "costImpact": 0, "timeImpact": left, "feasibility": 1 if left >= 0 else 0},
            {"optionNumber": "B", "optionName": "Promise left as it is", "recommended": 0, "action": "none",
             "description": f"The {n} stay promised for {when(promised)} or later.",
             "supportingData": f"{name} expects {money(value)} of baskets after Christmas, though they arrive in time.",
             "costImpact": round(value, 2), "timeImpact": left, "feasibility": 1}]
        return finish({
            "kind": "repromise", "customer": key, "orders": [r[0] for r in rows], "severity": 2, "urgency": urgency(left),
            "rootCause": f"{name} was promised {n} ({money(value)}) after Christmas, from {when(promised)}, but the plan gets them on the shelf by {when(latest)}.",
            "impact": f"A new promise lets {name} sell {money(value)} of baskets for Christmas. The first is packed {when(first_pack)}.",
            "recommendation": f"Tell {name} by {when(first_pack)}: {n} on the shelf by {when(latest)}."[:128],
            "supporting": f"orders {len(rows)}, value {value:.2f}, latest on shelf {latest}",
            "options": options}, f"Re-promise {n} for {name}?")

    if kind == "CHASE":
        rows = q("SELECT kind, %EXACT(supplierId), ordersAtRisk, valueAtRisk, worstSlipDays, neededBy, expected "
                 "FROM TwelveDays_Data.PlanReceipt WHERE receiptId = ? AND ordersAtRisk > 0", key)
        if not rows:
            return nothing
        rkind, supplier, orders, value, slip, needed, expected = rows[0]
        needed, expected, orders, value, slip = day(needed), day(expected), int(orders), float(value), int(slip or 0)
        name = lookup.SupplierName(supplier)
        what = f"shipment {key[:8]}" if rkind == "SupplyShipment" else f"purchase order {key[:8]}"
        left = (needed - today).days
        late = expected + timedelta(days=slip)
        options = [
            {"optionNumber": "A", "optionName": "Confirmed on time", "recommended": 1, "action": "none",
             "description": f"{name} confirms the {what} arrives by {when(expected)}.",
             "supportingData": f"The plan stands: {plural(orders, 'Christmas order')} ({money(value)}) are packed from it from {when(needed)}.",
             "costImpact": 0, "timeImpact": left, "feasibility": 1},
            {"optionNumber": "B", "optionName": "It will be late", "recommended": 0, "action": "late",
             "description": f"{name} says it will be {plural(slip, 'day')} late, arriving {when(late)}.",
             "supportingData": f"Its date in SCO moves to {when(late)} and the plan is made again: "
                               f"{plural(orders, 'Christmas order')} ({money(value)}) miss Christmas.",
             "costImpact": round(value, 2), "timeImpact": left, "feasibility": 1}]
        return finish({
            "kind": "chase", "receipt": key, "receiptKind": rkind, "slip": slip, "severity": 1 if orders >= 5 else 2,
            "urgency": urgency(left),
            "rootCause": (f"Christmas baskets are packed from {name}'s {what}, due {when(expected)}. "
                          f"{name} has been up to {plural(slip, 'day')} late."),
            "impact": f"If it is that late, {plural(orders, 'Christmas order')} ({money(value)}) miss Christmas. It is needed from {when(needed)}.",
            "recommendation": f"Call {name} by {when(max(today, needed - timedelta(days=slip)))}: confirm the {what}."[:128],
            "supporting": f"receipt {key}, slip {slip}, orders {orders}, value {value:.2f}",
            "options": options}, f"Chase {name}: is the {what} on time?")

    return nothing
}

/// Writes the analysis into SCO's analysis record of this run (context.analysis) and its scenarios.
/// Returns 1 when there is a decision to ask for, 0 when the plan no longer calls for this Issue.
ClassMethod Fill(context As SC.Core.BP.IssueContext, Output case As %DynamicObject) As %Boolean
{
    // request.issueId (and so context.issueId) is the Issue's row ID; the options go by its uid.
    set issue = context.issue
    set a = context.analysis
    // A run queued just before the decision was answered starts after SCO closed it: it records nothing to
    // decide and leaves the Issue as it is, rather than putting it back into the workflow.
    if $isobject(issue) && (issue.status = "closed") {
        set a.rootCauseAnalysis = "Closed before this analysis ran."
        set a.recommendation = "Nothing to decide."
        return 0
    }
    // A re-plan rewrites the plan's tables row by row: wait for one running now to finish, as the pages do,
    // so the options are never priced from a half-written plan. A run that times out fails, and the next
    // re-plan asks SCO for a new one.
    if '##class(TwelveDays.Plan.Packing).BeginRead(120) {
        throw ##class(%Exception.General).%New("Busy", , , "the packing plan did not finish within two minutes")
    }
    try {
        set case = {}.%FromJSON(..Analyse($select($isobject(issue): issue.uid, 1: context.issueId)))
    } catch ex {
        do ##class(TwelveDays.Plan.Packing).EndRead()
        throw ex
    }
    do ##class(TwelveDays.Plan.Packing).EndRead()
    if case.nothing {
        set a.rootCauseAnalysis = "The latest packing plan no longer calls for this."
        set a.recommendation = "Nothing to decide."
        return 0
    }
    set a.severity = case.severity, a.urgency = case.urgency
    set a.rootCauseAnalysis = $extract(case.rootCause, 1, 512)
    set a.impactAnalysis = $extract(case.impact, 1, 512)
    set a.recommendation = $extract(case.recommendation, 1, 128)
    set a.supportingData = $extract(case.supporting, 1, 512)
    set iter = case.options.%GetIterator()
    while iter.%GetNext(, .o) {
        $$$ThrowOnError(context.createNewScenario())
        set s = context.newScenario
        set s.optionNumber = o.optionNumber, s.optionName = $extract(o.optionName, 1, 64)
        set s.description = $extract(o.description, 1, 512), s.supportingData = $extract(o.supportingData, 1, 512)
        set s.costImpact = o.costImpact, s.timeImpact = o.timeImpact
        set s.feasibility = o.feasibility, s.recommended = o.recommended
        $$$ThrowOnError(context.addScenarioToAnalysis())
    }
    return 1
}

/// Carries out the option Sam picked and records it. Returns a one-line outcome. <var>case</var> is
/// the analysis the options were offered from, as JSON, so what is carried out is what Sam saw.
ClassMethod Apply(issueUid As %String, option As %String, decidedBy As %String, comment As %String, case As %String) As %String [ Language = python ]
{
    import iris, json
    from datetime import date, datetime, timedelta, timezone

    sco = iris.cls("TwelveDays.Util.SCO")
    case = json.loads(case or "{}")
    # The Decisions page records who picked the option, and their note, before it asks SCO to complete
    # the workflow task (SCO's API completes it without a user). An answer from the Workflow inbox carries its user.
    asked = iris.gref("^TwelveDays.Decision")
    if asked[issueUid, "option"] == option:
        decidedBy = asked[issueUid, "user"] or decidedBy
        comment = asked[issueUid, "comment"] or comment
    asked.kill([issueUid])
    chosen = next((o for o in case.get("options", []) if o["optionNumber"] == option), None)
    if chosen is None:
        raise ValueError(f"{issueUid}: option {option!r} was not offered")
    now = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")
    name = chosen["optionName"]

    def record(obj_type="", obj_id="", field="", before="", after="", reason=""):
        iris.sql.exec("INSERT INTO TwelveDays_Data.DecisionChange (issueUid, optionNumber, optionName, decidedBy, decidedAt, "
                      "comment, objectType, objectId, field, \"before\", \"after\", reason) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
                      issueUid, option, name, decidedBy or "", now, (comment or "")[:512],
                      obj_type, obj_id, field, str(before or "")[:200], str(after or "")[:200], reason[:500])

    path = {"SalesOrder": "/salesorders/", "SupplyShipment": "/supplyshipments/", "PurchaseOrder": "/purchaseorders/"}

    def move(obj_type, uid, field, to_day, reason):
        got = json.loads(sco.CallJSON("GET", "scdata", path[obj_type] + uid, ""))
        if int(got["status"]) != 200:
            raise RuntimeError(f"SCO refused GET {obj_type} {uid}: {got}")
        before = got["body"].get(field)
        # A new day at the same time of day: a shipment due at 09:00 is still due at 09:00.
        clock = str(before)[10:] if before and len(str(before)) > 10 and str(before)[10] == "T" else "T00:00:00Z"
        after = to_day.isoformat() + clock
        put = json.loads(sco.CallJSON("PATCH", "scdata", path[obj_type] + uid, json.dumps({field: after})))
        if int(put["status"]) not in (200, 201):
            raise RuntimeError(f"SCO refused the change to {obj_type} {uid}: {put}")
        record(obj_type, uid, field, before, after, reason)

    def day(v):
        text = str(v)
        return date(1840, 12, 31) + timedelta(days=int(text)) if text.isdigit() else date.fromisoformat(text[:10])

    action, done = chosen.get("action"), 0
    if action == "pack-early":
        oid = case["order"]
        rows = list(iris.sql.exec("SELECT decidedPackDay FROM TwelveDays_Data.PlanOrder WHERE salesOrderId = ?", oid))
        pack = day(rows[0][0])
        move("SalesOrder", oid, "requestedShipDate", pack, f"Packed {pack.day} {pack:%b} so it is on the shelf by Christmas Eve.")
        done += 1
    elif action == "repromise":
        for oid in case["orders"]:
            rows = list(iris.sql.exec("SELECT decidedOnShelf FROM TwelveDays_Data.PlanOrder WHERE salesOrderId = ?", oid))
            if not rows or rows[0][0] in (None, ""):
                continue
            on = day(rows[0][0])
            move("SalesOrder", oid, "committedDeliveryDate", on, f"Re-promised for {on.day} {on:%b}, the day the plan has it on the shelf.")
            done += 1
    elif action == "late":
        rid, rkind, slip = case["receipt"], case["receiptKind"], int(case["slip"])
        field = "estimatedTimeOfArrival" if rkind == "SupplyShipment" else "requestedDeliveryDate"
        got = json.loads(sco.CallJSON("GET", "scdata", path[rkind] + rid, ""))
        if int(got["status"]) != 200:
            raise RuntimeError(f"SCO refused GET {rkind} {rid}: {got}")
        due = day(got["body"].get(field))
        move(rkind, rid, field, due + timedelta(days=slip), f"The supplier says it will be {slip} days late.")
        done += 1
    if not done:
        record(reason="Answer recorded; nothing in SCO to change.")
    return f"{option}. {name}: " + (f"{done} date{'s' if done != 1 else ''} changed in SCO." if done else "nothing in SCO to change.")
}

/// Every plan decision (PLAN- Issue) with SCO's latest analysis of it (root cause, impact,
/// recommendation and the priced options, read back from SCO's IssueAnalysis and ActionScenarios)
/// and the answer given, with every change it made in SCO. A JSON list for GET /decisions.
ClassMethod Decisions() As %String [ Language = python ]
{
    import iris, json

    prefix = iris.cls("TwelveDays.Plan.Decisions")._GetParameter("PREFIX")
    process = iris.cls("TwelveDays.Plan.Decisions")._GetParameter("PROCESS")
    out = []
    issues = list(iris.sql.exec(
        "SELECT ID, %EXACT(uid), description, status, severity, urgency, impactedObjectType, %EXACT(impactedObjectId), "
        "resolutionNote, resolutionType FROM SC_Data.Issue WHERE uid %STARTSWITH ? ORDER BY uid", prefix))
    for iid, uid, desc, status, sev, urg, otype, oid, note, rtype in issues:
        d = {"uid": uid, "description": desc, "status": status, "severity": int(sev or 0), "urgency": int(urg or 0),
             "impactedObjectType": otype, "impactedObjectId": oid, "resolutionNote": note or "",
             "resolutionType": rtype or "", "analysis": None, "decision": None}
        runs = list(iris.sql.exec("SELECT TOP 1 ID FROM SC_Core_Data_Internal.IssueAnalysis WHERE issueId = ? "
                                  "AND processName = ? ORDER BY runSequence DESC", iid, process))
        if runs:
            a = iris.cls("SC.Core.Data.Internal.IssueAnalysis")._OpenId(runs[0][0])
            options = []
            for k in range(1, a.scenarios.Count() + 1):
                o = a.scenarios.GetAt(k)
                options.append({"optionNumber": o.optionNumber, "optionName": o.optionName, "description": o.description,
                                "supportingData": o.supportingData, "costImpact": float(o.costImpact or 0),
                                "timeImpact": float(o.timeImpact or 0), "feasibility": int(o.feasibility or 0),
                                "recommended": int(o.recommended or 0) == 1})
            options.sort(key=lambda o: o["optionNumber"])
            d["analysis"] = {"run": int(a.runSequence or 0), "status": a.status, "rootCause": a.rootCauseAnalysis,
                             "impact": a.impactAnalysis, "recommendation": a.recommendation,
                             "workflowTask": a.workflowId or "", "options": options}
        changes = list(iris.sql.exec(
            "SELECT optionNumber, optionName, decidedBy, decidedAt, comment, objectType, %EXACT(objectId), field, "
            "\"before\", \"after\", reason, revertedAt FROM TwelveDays_Data.DecisionChange WHERE issueUid = ? ORDER BY ID", uid))
        if changes:
            last = changes[-1]
            same = [c for c in changes if c[3] == last[3]]          # the latest answer's rows
            d["decision"] = {
                "option": last[0], "optionName": last[1], "by": last[2] or "", "at": str(last[3]), "comment": last[4] or "",
                "reverted": bool(last[11]),
                "changes": [{"objectType": c[5], "objectId": c[6], "field": c[7], "before": c[8], "after": c[9],
                             "reason": c[10]} for c in same if c[5]]}
        out.append(d)
    return json.dumps(out)
}

/// Puts back every field an answer changed (newest first) and marks it reverted. Used by the demo
/// reset (only answers given at least <var>minutes</var> ago) and by Undo (only <var>issueUid</var>'s).
/// Returns how many fields it restored.
ClassMethod Revert(minutes As %Integer = 0, issueUid As %String = "") As %Integer [ Language = python ]
{
    import iris, json
    from datetime import datetime, timezone

    sco = iris.cls("TwelveDays.Util.SCO")
    now = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")
    rows = list(iris.sql.exec("SELECT ID, objectType, %EXACT(objectId), field, \"before\" FROM TwelveDays_Data.DecisionChange "
                              "WHERE revertedAt IS NULL AND objectType IS NOT NULL AND objectType <> '' "
                              "AND decidedAt <= DATEADD('mi', ?, GETUTCDATE()) AND (? = '' OR issueUid = ?) ORDER BY ID DESC",
                              -int(minutes), issueUid, issueUid))
    path = {"SalesOrder": "/salesorders/", "SupplyShipment": "/supplyshipments/", "PurchaseOrder": "/purchaseorders/"}
    restored = 0
    for rid, obj_type, obj_id, field, before in rows:
        value = before if before not in (None, "", "None") else None
        put = json.loads(sco.CallJSON("PATCH", "scdata", path[obj_type] + obj_id, json.dumps({field: value})))
        if int(put["status"]) not in (200, 201):
            raise RuntimeError(f"SCO refused the change to {obj_type} {obj_id}: {put}")
        iris.sql.exec("UPDATE TwelveDays_Data.DecisionChange SET revertedAt = ? WHERE ID = ?", now, rid)
        restored += 1
    return restored
}

/// Undoes the answer given on a decision: puts back every field it changed in SCO, opens the Issue
/// again through SCO's Issue API and plans again, so SCO prices the decision's options afresh.
/// Returns how many fields it restored.
ClassMethod Undo(issueUid As %String) As %Integer [ Language = python ]
{
    import iris, json, time
    from datetime import datetime, timezone

    sco = iris.cls("TwelveDays.Util.SCO")
    me = iris.cls("TwelveDays.Plan.Options")
    decided = list(iris.sql.exec("SELECT COUNT(*) FROM TwelveDays_Data.DecisionChange WHERE issueUid = ? AND revertedAt IS NULL", issueUid))
    if not decided[0][0]:
        raise ValueError(f"{issueUid}: no decision to undo")
    restored = me.Revert(0, issueUid)
    # The answer's rows that changed nothing in SCO are marked undone too.
    for (rid,) in list(iris.sql.exec("SELECT ID FROM TwelveDays_Data.DecisionChange WHERE issueUid = ? AND revertedAt IS NULL", issueUid)):
        iris.sql.exec("UPDATE TwelveDays_Data.DecisionChange SET revertedAt = ? WHERE ID = ?",
                      datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S"), rid)
    got = json.loads(sco.CallJSON("GET", "scdata", f"/issues/{issueUid}", ""))
    if int(got["status"]) != 200:
        raise RuntimeError(f"SCO refused GET /issues/{issueUid}: {got}")
    issue = got["body"]
    if issue.get("status") == "closed":
        issue.update({"status": "open", "resolutionNote": "", "resolutionType": ""})
        for k in ("ID", "closeTime", "resolutionUser", "lastUpdatedTime", "recordCreatedTime", "latestAnalysis"):
            issue.pop(k, None)
        put = json.loads(sco.CallJSON("PUT", "scdata", f"/issues/{issueUid}", json.dumps(issue)))
        if int(put["status"]) not in (200, 201):
            raise RuntimeError(f"SCO refused PUT /issues/{issueUid}: {put}")
    iris.cls("TwelveDays.Plan.Packing").Replan(120)
    # The run that carried out the answer may still be finishing; SCO then refuses a new one for a
    # moment, so ask again for up to half a minute.
    process = iris.cls("TwelveDays.Plan.Decisions")._GetParameter("PROCESS")
    for _ in range(15):
        state = list(iris.sql.exec("SELECT status FROM SC_Data.Issue WHERE uid = ?", issueUid))
        if not state or state[0][0] != "open":
            break
        pending = list(iris.sql.exec(
            "SELECT TOP 1 a.status FROM SC_Core_Data_Internal.IssueAnalysis a JOIN SC_Data.Issue i ON i.ID = a.issueId "
            "WHERE i.uid = ? ORDER BY a.runSequence DESC", issueUid))
        if pending and pending[0][0] in ("created", "in progress", "running custom bp", "workflow"):
            break
        resp = json.loads(sco.CallJSON("POST", "scbi", f"/runissueanalysis/{issueUid}", json.dumps({"processName": process})))
        if int(resp["status"]) in (200, 201):
            break
        time.sleep(2)
    return restored
}

/// SCO closes the Issue once the process reports the answer carried out. Now and then its close
/// writes its own text ("Issue closed through workflow ui with option B") over the note the person
/// gave with the answer. The note is kept with the answer's changes, so it is written back here.
ClassMethod KeepNote(issueId As %String)
{
    set issue = ##class(SC.Data.Issue).%OpenId(issueId, 0)
    quit:'$isobject(issue)
    set uid = issue.uid, note = ""
    &sql(SELECT TOP 1 comment INTO :note FROM TwelveDays_Data.DecisionChange WHERE issueUid = :uid ORDER BY ID DESC)
    quit:(SQLCODE'=0)||(note="")||(issue.resolutionNote=note)
    do ##class(TwelveDays.Util.SCO).Call("PATCH", "scdata", "/issues/"_uid, {"resolutionNote": (note)})
}

}
