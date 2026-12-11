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
</Routes>
}

/// GET /lots/next/{item}?shipDate=2026-12-11&amp;minDays=21&amp;location=&amp;quantity=
/// The in-stock lot of an item that should ship next, and why earlier-expiring lots were skipped.
ClassMethod NextLot(item As %String) As %Status
{
    set shipDate = $get(%request.Data("shipDate", 1), ##class(TwelveDays.Util.Dates).#ASOF)
    set minDays = $get(%request.Data("minDays", 1), 21)
    set location = $get(%request.Data("location", 1))
    set quantity = $get(%request.Data("quantity", 1), 0)
    if (shipDate '? 4N1"-"2N1"-"2N) || (minDays '? 1.3N) || (quantity '? 1.9N) {
        return ..Reply(400, {"error": "shipDate must be YYYY-MM-DD; minDays and quantity must be whole numbers"})
    }
    set result = {}.%FromJSON(##class(TwelveDays.Lots.Picker).Next(item, shipDate, minDays, location, quantity))
    set status = $case(result.error, "": 200, "no shippable lot": 404, "no stock": 404, "unknown item": 404, : 500)
    return ..Reply(status, result)
}

ClassMethod Reply(status As %Integer, body As %DynamicObject) As %Status
{
    set %response.Status = status_" "_$case(status, 200: "OK", 400: "Bad Request", 404: "Not Found", : "Error")
    write body.%ToJSON()
    return $$$OK
}

}
