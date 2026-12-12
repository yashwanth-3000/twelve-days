/// Builds the Twelve Days cubes and registers their Business KPIs with SCO.
/// KPI definitions live as JSON files in kpi/ and are sent through SCO's own KPI REST API,
/// so they are created exactly as if someone had defined them in SCO.
Class TwelveDays.Setup.Analytics
{

/// Cubes in build order.
Parameter CUBES = "TwelveDaysSupplierDelivery,TwelveDaysZoneHumidity,TwelveDaysInventory,TwelveDaysSalesOrders,TwelveDaysRevenue,TwelveDaysPlan";

ClassMethod Run(root As %String) As %Status
{
    try {
        do ##class(TwelveDays.Util.Lookup).Clear()
        for i = 1:1:$length(..#CUBES, ",") {
            set cube = $piece(..#CUBES, ",", i)
            $$$ThrowOnError(##class(%DeepSee.Utils).%BuildCube(cube, 0, 0))
            write !, "Cube built: ", cube
        }
        $$$ThrowOnError(..DefineKPIs(##class(%File).NormalizeDirectory(root_"/kpi")))
        set sc = $$$OK
    } catch ex {
        set sc = ex.AsStatus()
    }
    return sc
}

/// Creates each KPI, or replaces it if it already exists, so re-running is harmless.
ClassMethod DefineKPIs(dir As %String) As %Status
{
    set rs = ##class(%File).FileSetFunc(dir, "*.json")
    while rs.%Next() {
        set def = ##class(%DynamicObject).%FromJSONFile(rs.Name)
        set exists = (..Call("GET", "/kpi/definitions/"_def.name).StatusCode = 200)
        set resp = $select(exists: ..Call("PUT", "/kpi/definitions/"_def.name, def),
                           1: ..Call("POST", "/kpi/definitions", def))
        if resp.StatusCode '= 200 {
            return $$$ERROR($$$GeneralError, "KPI "_def.name_" rejected ("_resp.StatusCode_"): "_resp.Data.Read(500))
        }
        write !, "KPI ", $select(exists: "updated", 1: "created"), ": ", def.name
    }
    return $$$OK
}

ClassMethod Call(method As %String, path As %String, body As %DynamicObject = "") As %Net.HttpResponse
{
    set req = ##class(%Net.HttpRequest).%New()
    set req.Server = "localhost", req.Port = 52773
    set req.Username = "SuperUser", req.Password = "SYS"
    set req.ContentType = "application/json"
    if $isobject(body) do req.EntityBody.Write(body.%ToJSON())
    $$$ThrowOnError(req.Send(method, "/api/SC/scbi/v1"_path))
    return req.HttpResponse
}

}
