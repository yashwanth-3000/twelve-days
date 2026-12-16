/// Twelve Days REST API, served at /api/twelvedays/v1.
Class TwelveDays.API.REST Extends %CSP.REST
{

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

Parameter HandleCorsRequest = 1;

/// The KPIs Twelve Days defines in SCO (kpi/*.json). GET /kpi reads only these.
Parameter KPIS = "ChristmasOrdersOnShelf,ExpiringInventoryShare,OrdersLateForChristmas,OrdersPastDue,RevenueByBasket,SupplierOnTimeDelivery,ZoneHoursAtRisk,ZoneHumidityPeak";

/// Seconds between two re-plans, or two forecast refreshes, asked for by desk-only users (the TwelveDaysDesk
/// role, such as the online demo's public login). Each rebuilds the cubes and holds the plan lock, so a
/// visitor pressing the button again and again would otherwise keep everyone else waiting.
Parameter COOLDOWN = 20;

/// Longest note kept with a closed decision.
Parameter NOTELENGTH = 500;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/lots/next/:item" Method="GET" Call="NextLot"/>
  <Route Url="/humidity" Method="GET" Call="Humidity"/>
  <Route Url="/humidity/refresh" Method="POST" Call="RefreshHumidity"/>
  <Route Url="/plan" Method="GET" Call="Plan"/>
  <Route Url="/plan/refresh" Method="POST" Call="RefreshPlan"/>
  <Route Url="/plan/day/:day" Method="GET" Call="PlanDay"/>
  <Route Url="/plan/sheet" Method="GET" Call="PlanSheet"/>
  <Route Url="/plan/sheet/widgets" Method="GET" Call="SheetWidgets"/>
  <Route Url="/kpi/:name" Method="GET" Call="Kpi"/>
  <Route Url="/decisions" Method="GET" Call="Decisions"/>
  <Route Url="/decisions/:uid/decide" Method="POST" Call="Decide"/>
  <Route Url="/decisions/:uid/undo" Method="POST" Call="Undo"/>
  <Route Url="/decisions/:uid/close" Method="POST" Call="CloseDecision"/>
  <Route Url="/ubl" Method="GET" Call="UBLList"/>
  <Route Url="/ubl" Method="POST" Call="UBLReceive"/>
  <Route Url="/ubl/sample" Method="GET" Call="UBLSample"/>
  <Route Url="/ubl/despatch-advice/:order" Method="GET" Call="UBLDespatchAdvice"/>
  <Route Url="/ubl/:id" Method="GET" Call="UBLDocument"/>
  <Route Url="/ubl/:id/undo" Method="POST" Call="UBLUndo"/>
</Routes>
}

/// GET /lots/next/{item}?shipDate=2026-12-11&amp;minDays=21&amp;location=&amp;quantity=
/// The in-stock lot of an item that should ship next, and why earlier-expiring lots were skipped.
ClassMethod NextLot(item As %String) As %Status
{
    // An empty parameter (?quantity=) means the default, the same as leaving it out.
    set shipDate = $get(%request.Data("shipDate", 1)), minDays = $get(%request.Data("minDays", 1))
    set location = $get(%request.Data("location", 1)), quantity = $get(%request.Data("quantity", 1))
    set:shipDate="" shipDate = ##class(TwelveDays.Util.Dates).#ASOF
    set:minDays="" minDays = 21
    set:quantity="" quantity = 0
    if (shipDate '? 4N1"-"2N1"-"2N) || (minDays '? 1.3N) || (quantity '? 1.9N) {
        return ..Reply(400, {"error": "shipDate must be YYYY-MM-DD; minDays and quantity must be whole numbers"})
    }
    // The pattern lets through dates that do not exist, such as 2026-02-30.
    if ($zdateh(shipDate, 3, , , , , , , -1) = -1) || ($extract(shipDate, 1, 4) < 2000) || ($extract(shipDate, 1, 4) > 2100) {
        return ..Reply(400, {"error": "shipDate is not a real date between 2000 and 2100"})
    }
    set result = {}.%FromJSON(##class(TwelveDays.Lots.Picker).Next(item, shipDate, minDays, location, quantity))
    set status = $case(result.error, "": 200, "no shippable lot": 404, "no stock": 404, "unknown item": 404, : 500)
    return ..Reply(status, result)
}

/// GET /humidity?location=LOC-WARE-001
/// Expected humidity per warehouse zone, the lots it puts at risk and the SCO Issues raised.
ClassMethod Humidity() As %Status
{
    set location = $get(%request.Data("location", 1), "LOC-WARE-001")
    set report = {}.%FromJSON(##class(TwelveDays.Humidity.Report).Build(location))
    if report.zones.%Size() = 0 return ..Reply(404, {"error": "no warehouse zones known for this location", "location": (location)})
    return ..Reply(200, report)
}

/// POST /humidity/refresh
/// Asks the weather poller in SCO's production to fetch the forecast now instead of waiting
/// for its next scheduled run. The refresh runs in the production; GET /humidity shows the result.
ClassMethod RefreshHumidity() As %Status
{
    if '$system.Security.Check("SC_Data_API", "WRITE") return ..Reply(403, {"error": "a forecast refresh needs SC_Data_API:WRITE, the right to change SCO data"})
    if ..TooSoon("humidity", .wait) return ..Wait("the forecast was refreshed moments ago; try again in "_wait_" seconds", wait)
    $$$ThrowOnError(##class(Ens.Director).CreateBusinessService("TwelveDays.Weather.PollService", .service))
    $$$ThrowOnError(service.ProcessInput(##class(Ens.StringContainer).%New()))
    return ..Reply(202, {"status": "refresh started", "check": "/api/twelvedays/v1/humidity"})
}

/// GET /plan?outcome=ShipEarly&amp;customer=CUST009
/// The packing plan: Christmas scoreboard, stress tests, daily schedule, orders, inbound and decisions.
ClassMethod Plan() As %Status
{
    set outcome = $get(%request.Data("outcome", 1)), customer = $get(%request.Data("customer", 1))
    if (outcome '= "") && ($listfind($listbuild("OnShelf", "ShipEarly", "Misses", "AfterChristmas"), outcome) = 0) {
        return ..Reply(400, {"error": "outcome must be OnShelf, ShipEarly, Misses or AfterChristmas"})
    }
    if '##class(TwelveDays.Plan.Packing).BeginRead() return ..Busy()
    try {
        set report = ##class(TwelveDays.Plan.Report).Build(outcome, customer)
    } catch ex {
        do ##class(TwelveDays.Plan.Packing).EndRead()
        throw ex
    }
    do ##class(TwelveDays.Plan.Packing).EndRead()
    return ..Reply(200, {}.%FromJSON(report))
}

/// POST /plan/refresh
/// Plans again from the current SCO data, rebuilds the cubes behind the KPIs and brings the
/// decision Issues in step. Takes a few seconds. Answers 409 if a re-plan is already running.
ClassMethod RefreshPlan() As %Status
{
    if '$system.Security.Check("SC_Data_API", "WRITE") return ..Reply(403, {"error": "re-planning needs SC_Data_API:WRITE, the right to change SCO data"})
    if ..TooSoon("plan", .wait) return ..Wait("the plan was rebuilt moments ago; try again in "_wait_" seconds", wait)
    try {
        set result = ##class(TwelveDays.Plan.Packing).Replan(5)
    } catch ex {
        if ex.Name = "Busy" return ..Reply(409, {"error": "another re-plan is running; try again in a minute"})
        throw ex
    }
    return ..Reply(200, {}.%FromJSON(result))
}

/// GET /plan/day/{day}
/// One pack day for the warehouse floor: deliveries to receive, lots to pick by zone, baskets to pack.
ClassMethod PlanDay(day As %String) As %Status
{
    if '..IsDay(day) return ..Reply(400, {"error": "day must be a real date, YYYY-MM-DD"})
    if '##class(TwelveDays.Plan.Packing).BeginRead() return ..Busy()
    try {
        set json = ##class(TwelveDays.Plan.Report).Day(day)
    } catch ex {
        do ##class(TwelveDays.Plan.Packing).EndRead()
        throw ex
    }
    do ##class(TwelveDays.Plan.Packing).EndRead()
    if json = "" return ..Reply(404, {"error": "no packing on this day in the plan", "day": (day)})
    return ..Reply(200, {}.%FromJSON(json))
}

/// GET /plan/sheet/widgets: the IRIS BI dashboard widgets the PDF can print, as [{"name", "title", "pivot", "chart"}].
ClassMethod SheetWidgets() As %Status
{
    return ..Reply(200, [].%FromJSON(##class(TwelveDays.Plan.Sheet).Widgets()))
}

/// GET /plan/sheet?sections=scoreboard,widget:supplierOnTime,decisions,days&amp;from=2026-12-11&amp;days=3
/// The plan as a PDF for the warehouse floor. <var>sections</var> picks the parts and the order they
/// print in: the plan's own parts and widget:<i>name</i> for a widget of the IRIS BI dashboard
/// (GET /plan/sheet/widgets lists them). <var>from</var> and <var>days</var> pick the pack days (1 to 14)
/// printed as day sheets.
ClassMethod PlanSheet() As %Status
{
    set sections = $zconvert($get(%request.Data("sections", 1)), "L"), from = $get(%request.Data("from", 1))
    set days = $get(%request.Data("days", 1))
    set:sections="" sections = ##class(TwelveDays.Plan.Sheet).#SECTIONS
    set:from="" from = ##class(TwelveDays.Util.Dates).#ASOF
    set:days="" days = 3
    set known = $listfromstring(##class(TwelveDays.Plan.Sheet).#SECTIONS), seen = ""
    set widgets = [].%FromJSON(##class(TwelveDays.Plan.Sheet).Widgets()), iter = widgets.%GetIterator()
    while iter.%GetNext(, .w) { set known = known_$listbuild("widget:"_$zconvert(w.name, "L")) }
    for i = 1:1:$length(sections, ",") {
        set section = $piece(sections, ",", i)
        if '$listfind(known, section) {
            return ..Reply(400, {"error": ("sections is a comma-separated list of: "_##class(TwelveDays.Plan.Sheet).#SECTIONS_
                                           " and widget:name for a dashboard widget (GET /plan/sheet/widgets)")})
        }
        if $listfind(seen, section) return ..Reply(400, {"error": ("section "_section_" is listed twice")})
        set seen = seen_$listbuild(section)
    }
    if '..IsDay(from) return ..Reply(400, {"error": "from must be a real date, YYYY-MM-DD"})
    if (days '? 1.2N) || (days < 1) || (days > 14) return ..Reply(400, {"error": "days must be a whole number from 1 to 14"})
    if '##class(TwelveDays.Plan.Packing).BeginRead() return ..Busy()
    try {
        set pdf = ##class(TwelveDays.Plan.Sheet).Build(sections, from, days)
    } catch ex {
        do ##class(TwelveDays.Plan.Packing).EndRead()
        throw ex
    }
    do ##class(TwelveDays.Plan.Packing).EndRead()
    set %response.ContentType = "application/pdf"
    set %response.CharSet = ""
    set %response.NoCharSetConvert = 1
    do %response.SetHeader("Content-Disposition", "inline; filename=""packing-plan-"_from_".pdf""")
    for i = 1:32000:$length(pdf) {
        write $extract(pdf, i, i + 31999)
    }
    return $$$OK
}

/// True for a real calendar date written YYYY-MM-DD between 2000 and 2100.
ClassMethod IsDay(day As %String) As %Boolean
{
    if day '? 4N1"-"2N1"-"2N return 0
    if $zdateh(day, 3, , , , , , , -1) = -1 return 0
    return ($extract(day, 1, 4) >= 2000) && ($extract(day, 1, 4) <= 2100)
}

/// GET /kpi/{name}?expandDimension=supplier
/// One of Twelve Days' KPIs as SCO computes it: its definition (thresholds, dimensions) and its values,
/// through SCO's KPI API (scbiAPI) called in this process. The desk reads its KPIs here rather than from
/// /api/SC/scbi, whose web application admits only users who may also edit and delete KPI definitions.
ClassMethod Kpi(name As %String) As %Status
{
    if '$listfind($listfromstring(..#KPIS), name) return ..Reply(404, {"error": ("not a Twelve Days KPI; one of: "_..#KPIS)})
    set status = ##class(TwelveDays.Util.SCO).Call("GET", "scbi", "/kpi/definitions/"_name, , .definition)
    if status '= 200 return ..Reply(status, definition)
    set status = ##class(TwelveDays.Util.SCO).Call("GET", "scbi", "/kpi/values/"_name, , .values)
    if status '= 200 return ..Reply(status, values)
    return ..Reply(200, {"definition": (definition), "values": (values.values)})
}

/// GET /decisions
/// The plan's decisions with SCO's analysis of each (root cause, impact, the priced options) and the
/// answer given, with every change it made in SCO.
ClassMethod Decisions() As %Status
{
    return ..Reply(200, [].%FromJSON(##class(TwelveDays.Plan.Options).Decisions()))
}

/// POST /decisions/{uid}/decide {"option": "A", "comment": "..."}
/// Answers the decision's workflow task through SCO's completeissueworkflow API with the option Sam
/// picked. SCO hands the answer to TwelveDays.BP.DecisionAnalysis, which carries it out and closes the
/// Issue within a few seconds: 202 Accepted, then GET /decisions shows the result.
ClassMethod Decide(uid As %String) As %Status
{
    if $extract(uid, 1, 5) '= "PLAN-" return ..Reply(404, {"error": "not a plan decision; their ids start with PLAN-"})
    if '$system.Security.Check("SC_BI_API", "WRITE") return ..Reply(403, {"error": "answering a decision needs SC_BI_API:WRITE, the right to use SCO's Issue actions"})
    try {
        set body = {}.%FromJSON(%request.Content)
    } catch {
        return ..Reply(400, {"error": "send a JSON body with the option (A or B) and an optional comment"})
    }
    set option = $zstrip(body.option, "<>W"), comment = $zstrip(body.comment, "<>W")
    if $length(comment) > ..#NOTELENGTH {
        return ..Reply(400, {"error": ("the note is "_$length(comment)_" characters; SCO keeps at most "_..#NOTELENGTH)})
    }
    set all = [].%FromJSON(##class(TwelveDays.Plan.Options).Decisions()), found = ""
    set iter = all.%GetIterator()
    while iter.%GetNext(, .d) { set:d.uid=uid found = d }
    if found = "" return ..Reply(404, {"error": ("no decision "_uid)})
    if found.status = "closed" return ..Reply(409, {"error": "this decision is already closed"})
    set analysis = found.analysis
    if ('$isobject(analysis)) || (analysis.status '= "workflow") || (found.status '= "workflow") {
        return ..Reply(409, {"error": "SCO is still pricing the options for this decision; try again in a few seconds", "retryAfter": 5})
    }
    set offered = 0, iter = analysis.options.%GetIterator()
    while iter.%GetNext(, .o) { set:o.optionNumber=option offered = 1 }
    if 'offered return ..Reply(400, {"error": ("option "_option_" is not one of this decision's options")})
    // Who decided, and the note: SCO's API completes the task without a user, so the process reads them here.
    kill ^TwelveDays.Decision(uid)
    set ^TwelveDays.Decision(uid, "option") = option, ^TwelveDays.Decision(uid, "user") = $username
    set ^TwelveDays.Decision(uid, "comment") = comment
    set status = ##class(TwelveDays.Util.SCO).Call("POST", "scbi", "/completeissueworkflow/"_uid, {"selectedOption": (option), "comment": ($select(comment = "": "Option "_option, 1: comment))}, .result)
    if (status '= 200) && (status '= 201) {
        kill ^TwelveDays.Decision(uid)
        return ..Reply($select(status = "": 502, 1: status), result)
    }
    return ..Reply(202, {"uid": (uid), "option": (option), "message": "SCO is carrying out the answer; the decision closes in a few seconds."})
}

/// POST /decisions/{uid}/undo
/// Undoes the answer given on a decision: puts back the dates it changed in SCO, opens the decision
/// again and plans again.
ClassMethod Undo(uid As %String) As %Status
{
    if $extract(uid, 1, 5) '= "PLAN-" return ..Reply(404, {"error": "not a plan decision; their ids start with PLAN-"})
    if '$system.Security.Check("SC_Data_API", "WRITE") || '$system.Security.Check("SC_BI_API", "WRITE") {
        return ..Reply(403, {"error": "undoing an answer needs SC_Data_API:WRITE and SC_BI_API:WRITE"})
    }
    try {
        set restored = ##class(TwelveDays.Plan.Options).Undo(uid)
    } catch ex {
        if ex.DisplayString() [ "no decision to undo" return ..Reply(409, {"error": "this decision has no answer to undo"})
        if ex.Name = "Busy" return ..Reply(409, {"error": "another re-plan is running; try again in a minute"})
        throw ex
    }
    return ..Reply(200, {"uid": (uid), "restored": (restored), "message": "Put back as it was; SCO is pricing the decision's options again."})
}

/// POST /decisions/{uid}/close  {"comment": "Moved the pallets"}
/// Closes one of Twelve Days' humidity alerts (HUMIDITY-*) with SCO's own close action (scbiAPI
/// CloseIssue), so SCO records the note and the next check keeps it closed. A plan decision (PLAN-*)
/// is answered with POST /decisions/{uid}/decide instead: 409 here.
ClassMethod CloseDecision(uid As %String) As %Status
{
    if $extract(uid, 1, 5) = "PLAN-" {
        return ..Reply(409, {"error": "a plan decision is closed by picking how it ended: POST /decisions/{uid}/decide with one of its options"})
    }
    if $extract(uid, 1, 9) '= "HUMIDITY-" {
        return ..Reply(404, {"error": "not a Twelve Days alert; their ids start with HUMIDITY-"})
    }
    set comment = "Done"
    try {
        set body = {}.%FromJSON(%request.Content)
        set:$zstrip(body.comment, "<>W")'="" comment = $zstrip(body.comment, "<>W")
    } catch {
        // No body or not JSON: close with the default note.
    }
    // SCO 1.7.3 answers success to a close whose comment is longer than 512 characters, but leaves the Issue
    // open; so the note is held to 500 here, and the Issue is read back before the desk is told it closed.
    if $length(comment) > ..#NOTELENGTH {
        return ..Reply(400, {"error": ("the note is "_$length(comment)_" characters; SCO keeps at most "_..#NOTELENGTH)})
    }
    set status = ##class(TwelveDays.Util.SCO).Call("POST", "scbi", "/closeissue/"_uid, {"comment": (comment)}, .result)
    if (status '= "") && (status '= 200) return ..Reply(status, result)
    set status = ##class(TwelveDays.Util.SCO).Call("GET", "scdata", "/issues/"_uid, , .issue)
    if status '= 200 return ..Reply(status, issue)
    if issue.status '= "closed" return ..Reply(502, {"error": ("SCO answered that it closed "_uid_", but the Issue is still "_issue.status)})
    return ..Reply(200, {"closed": (uid), "status": (issue.status), "note": (issue.resolutionNote)})
}

/// GET /ubl?direction=in|out
/// The OASIS UBL ship notices (DespatchAdvice) sent to stores and received from suppliers, newest first,
/// each with what it did; GET /ubl/{id} has its XML.
ClassMethod UBLList() As %Status
{
    set direction = $get(%request.Data("direction", 1))
    if (direction '= "") && (direction '= "in") && (direction '= "out") return ..Reply(400, {"error": "direction must be in or out"})
    return ..Reply(200, [].%FromJSON(##class(TwelveDays.UBL.Inbound).List(direction)))
}

/// POST /ubl with a UBL 2.1 DespatchAdvice as the body (application/xml)
/// A supplier's ship notice, handled by the same production operation as a file dropped in the in folder:
/// it creates or updates the SCO supply shipment and its lines and plans again. 200 with what moved in the
/// plan; 400 with the reason when the document is rejected (it is still stored, as rejected).
ClassMethod UBLReceive() As %Status
{
    if '$system.Security.Check("SC_Data_API", "WRITE") return ..Reply(403, {"error": "a ship notice changes SCO's shipments and needs SC_Data_API:WRITE"})
    if ..TooSoon("ubl", .wait) return ..Wait("a ship notice was applied moments ago; try again in "_wait_" seconds", wait)
    set xml = ""
    if $isobject(%request.Content) {
        if %request.Content.Size > 2000000 return ..Reply(400, {"error": "the document is larger than 2 MB"})
        set xml = %request.Content.Read(2000000)
    }
    set doc = ##class(TwelveDays.UBL.Document).%New()
    set doc.direction = "in", doc.channel = "REST"
    do doc.xml.Write(xml)
    try {
        if ##class(Ens.Director).IsProductionRunning() {
            $$$ThrowOnError(##class(Ens.Director).CreateBusinessService(##class(TwelveDays.UBL.Outbound).#SERVICE, .service))
            $$$ThrowOnError(service.ProcessInput(doc, .result))
            set answer = {}.%FromJSON(result.json)
        } else {
            // The production is stopped: the same code, run here.
            set answer = {}.%FromJSON(##class(TwelveDays.UBL.Inbound).Receive(xml, "REST"))
        }
    } catch ex {
        if (ex.DisplayString() [ "Busy") || (ex.DisplayString() [ "re-plan is running") {
            return ..Reply(409, {"error": "another re-plan is running; try again in a minute"})
        }
        throw ex
    }
    return ..Reply($select(answer.status = "rejected": 400, 1: 200), answer)
}

/// GET /ubl/sample: the supplier ship notice bundled with the application (data/ubl), to try POST /ubl with.
ClassMethod UBLSample() As %Status
{
    set file = $get(^TwelveDays.Setup("ubl", "sample"))
    if (file = "") || '##class(%File).Exists(file) return ..Reply(404, {"error": "the sample ship notice is not installed"})
    set stream = ##class(%Stream.FileBinary).%New()
    $$$ThrowOnError(stream.LinkToFile(file))
    return ..ReplyXML(stream)
}

/// GET /ubl/despatch-advice/{order}
/// The ship notice (UBL DespatchAdvice) for one planned sales order, built from the plan as it stands:
/// what is despatched to the store, from which lots, and when it is on the shelf. Built, not sent.
ClassMethod UBLDespatchAdvice(order As %String) As %Status
{
    if '##class(TwelveDays.Plan.Packing).BeginRead() return ..Busy()
    try {
        set json = ##class(TwelveDays.UBL.Outbound).DespatchAdvice(order)
    } catch ex {
        do ##class(TwelveDays.Plan.Packing).EndRead()
        throw ex
    }
    do ##class(TwelveDays.Plan.Packing).EndRead()
    if json = "" return ..Reply(404, {"error": "no open order with this id in the plan", "order": (order)})
    set stream = ##class(%Stream.TmpCharacter).%New()
    do stream.Write({}.%FromJSON(json).xml)
    return ..ReplyXML(stream, 1)
}

/// GET /ubl/{id}: one stored ship notice's XML, as it was sent or received.
ClassMethod UBLDocument(id As %String) As %Status
{
    if (id '? 1.9N) || '##class(TwelveDays.Data.UBLMessage).%ExistsId(id) return ..Reply(404, {"error": "no ship notice with this id"})
    set msg = ##class(TwelveDays.Data.UBLMessage).%OpenId(id)
    return ..ReplyXML(msg.xml, msg.direction = "out")
}

/// POST /ubl/{id}/undo
/// Puts back what a supplier's ship notice changed in SCO (deleting a shipment or line it created) and plans again.
ClassMethod UBLUndo(id As %String) As %Status
{
    if (id '? 1.9N) || '##class(TwelveDays.Data.UBLMessage).%ExistsId(id) return ..Reply(404, {"error": "no ship notice with this id"})
    if '$system.Security.Check("SC_Data_API", "WRITE") return ..Reply(403, {"error": "undoing a ship notice needs SC_Data_API:WRITE"})
    try {
        set restored = ##class(TwelveDays.UBL.Inbound).Undo(id)
    } catch ex {
        if ex.Name = "Nothing" return ..Reply(409, {"error": "this notice has no change in SCO to undo"})
        if ex.Name = "Busy" return ..Reply(409, {"error": "another re-plan is running; try again in a minute"})
        throw ex
    }
    return ..Reply(200, {"id": (+id), "restored": (restored), "message": "SCO's shipment is back as it was, and the plan was made again."})
}

/// Writes an XML document as the answer. <var>text</var> 1 for a character stream that still needs UTF-8 encoding.
ClassMethod ReplyXML(stream As %Stream.Object, text As %Boolean = 0) As %Status
{
    set %response.ContentType = "application/xml"
    if 'text {
        // Stored as received: the bytes already carry their encoding.
        set %response.CharSet = ""
        set %response.NoCharSetConvert = 1
    }
    do stream.Rewind()
    while 'stream.AtEnd { write stream.Read(32000) }
    return $$$OK
}

/// 429 Too Many Requests, with the seconds to wait in the body and in the Retry-After header.
ClassMethod Wait(message As %String, seconds As %Integer) As %Status
{
    do %response.SetHeader("Retry-After", seconds)
    return ..Reply(429, {"error": (message), "retryAfter": (seconds)})
}

/// True, with the seconds left in <var>wait</var>, when a desk-only user asks for the same refresh less than
/// COOLDOWN seconds after the last one. Other users are never held back.
ClassMethod TooSoon(what As %String, Output wait As %Integer) As %Boolean
{
    set wait = 0, now = $zdatetime($ztimestamp, -2)
    return:'$listfind($listfromstring($roles), "TwelveDaysDesk") 0
    lock +^TwelveDays.Setup("cooldown", what):1
    set last = $get(^TwelveDays.Setup("cooldown", what))
    if (last '= "") && ((now - last) < ..#COOLDOWN) {
        set wait = ..#COOLDOWN - (now - last)
        lock -^TwelveDays.Setup("cooldown", what)
        return 1
    }
    set ^TwelveDays.Setup("cooldown", what) = now
    lock -^TwelveDays.Setup("cooldown", what)
    return 0
}

ClassMethod Busy() As %Status
{
    return ..Reply(503, {"error": "the plan is being rebuilt; try again in a few seconds"})
}

/// The web application lets any signed-in user read SCO's tables (it grants %DB_SC), so the
/// right to use this API is checked here, the same one SCO's data API asks for: SC_Data_API:READ.
/// Endpoints that change SCO data check SC_Data_API:WRITE themselves.
ClassMethod OnPreDispatch(pUrl As %String, pMethod As %String, ByRef pContinue As %Boolean) As %Status
{
    // Web server processes are reused from request to request: names cached by an earlier one could be stale.
    do ##class(TwelveDays.Util.Lookup).Clear()
    if (pMethod '= "OPTIONS") && '$system.Security.Check("SC_Data_API", "READ") {
        set pContinue = 0
        do ..Reply(403, {"error": "this API needs SC_Data_API:READ, the right to read SCO data"})
    }
    return $$$OK
}

ClassMethod Reply(status As %Integer, body As %DynamicObject) As %Status
{
    set %response.Status = status_" "_$case(status, 200: "OK", 202: "Accepted", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 409: "Conflict", 429: "Too Many Requests", 503: "Service Unavailable", : "Error")
    write body.%ToJSON()
    return $$$OK
}

}
