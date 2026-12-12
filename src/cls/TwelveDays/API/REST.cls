/// Twelve Days REST API, served at /api/twelvedays/v1.
Class TwelveDays.API.REST Extends %CSP.REST
{

Parameter CONTENTTYPE = "application/json";

Parameter CHARSET = "utf-8";

Parameter HandleCorsRequest = 1;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/lots/next/:item" Method="GET" Call="NextLot"/>
  <Route Url="/humidity" Method="GET" Call="Humidity"/>
  <Route Url="/humidity/refresh" Method="POST" Call="RefreshHumidity"/>
  <Route Url="/plan" Method="GET" Call="Plan"/>
  <Route Url="/plan/refresh" Method="POST" Call="RefreshPlan"/>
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
    return ..Reply(200, {}.%FromJSON(##class(TwelveDays.Plan.Report).Build(outcome, customer)))
}

/// POST /plan/refresh
/// Plans again from the current SCO data and brings the decision Issues in step. Takes about a second.
ClassMethod RefreshPlan() As %Status
{
    set summary = {}.%FromJSON(##class(TwelveDays.Plan.Packing).Run())
    set issues = {}.%FromJSON(##class(TwelveDays.Plan.Decisions).Raise())
    return ..Reply(200, {"summary": (summary), "issues": (issues)})
}

ClassMethod Reply(status As %Integer, body As %DynamicObject) As %Status
{
    set %response.Status = status_" "_$case(status, 200: "OK", 202: "Accepted", 400: "Bad Request", 404: "Not Found", : "Error")
    write body.%ToJSON()
    return $$$OK
}

}
