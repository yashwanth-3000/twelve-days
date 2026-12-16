/// Calls SCO's own API from inside the instance, so objects such as KPIs and Issues are created
/// through the same validation as any other SCO client.
///
/// The calls go straight to the classes behind SCO's REST endpoints (datamodelAPI.impl for data and
/// Issues, scbiAPI.impl for KPIs and issue actions) in this process, not over HTTP. That needs no
/// password and no port, so changing SuperUser's password or the web port changes nothing here, and
/// each write is made as the user who asked for it. The resource check SCO's endpoints make is made
/// here first: SC_Data_API for data and Issues, SC_BI_API for KPIs and issue actions.
Class TwelveDays.Util.SCO
{

/// <var>api</var> is "scdata" (data, including Issues) or "scbi" (KPIs and issue actions);
/// <var>path</var> is the endpoint path as in SCO's REST API, e.g. "/issues/HUMIDITY-DOCK".
/// Returns the HTTP status SCO would answer; the JSON body (if any) is returned in <var>result</var>.
ClassMethod Call(method As %String, api As %String, path As %String, body As %DynamicAbstractObject = "", Output result As %DynamicAbstractObject) As %Integer
{
    set result = ""
    set resource = $case(api, "scdata": "SC_Data_API", "scbi": "SC_BI_API", : "")
    if resource = "" return ..Answer(400, "Unknown SCO API "_api, .result)
    if '$system.Security.Check(resource, $select(method = "GET": "READ", 1: "WRITE")) {
        return ..Answer(403, "User "_$username_" lacks "_resource_":"_$select(method = "GET": "READ", 1: "WRITE"), .result)
    }
    // Path segments: /issues/{id}, /closeissue/{id}, /salesorders/{id}, /kpi/definitions/{name}
    set seg1 = $piece(path, "/", 2), seg2 = $piece(path, "/", 3), seg3 = $piece(path, "/", 4)
    set route = method_" "_api_" "_seg1_$select(seg1 = "kpi": "/"_seg2, 1: "")_$select((seg1 = "kpi" && (seg3 '= "")) || ((seg1 '= "kpi") && (seg2 '= "")): "/{id}", 1: "")
    set id = $select(seg1 = "kpi": seg3, 1: seg2)
    new %response
    set %response = ##class(%CSP.Response).%New()
    // Anything SCO's methods write goes to the null device, not into this request's response: SCO
    // 1.7.3's GetKpiValue writes a dump of %request, the caller's Authorization header included.
    // In a web request IRIS redirects the principal device into the response, so that redirection is
    // paused too; a background job (the production's weather process) has none, and ReDirectIO fails there.
    set io = $io, redirected = ""
    try { set redirected = ##class(%Library.Device).ReDirectIO(0) } catch { }
    set null = $select($zversion(1) = 2: "NUL", 1: "/dev/null")
    open null:("W"):2
    use null
    try {
        if route = "POST scdata issues" { set out = ##class(datamodelAPI.impl).CreateIssue(body) }
        elseif route = "PUT scdata issues/{id}" { set out = ##class(datamodelAPI.impl).SyncIssue(id, body) }
        elseif route = "PATCH scdata issues/{id}" { set out = ##class(datamodelAPI.impl).UpdateIssue(id, body) }
        elseif route = "GET scdata issues/{id}" { set out = ##class(datamodelAPI.impl).GetIssueById(id) }
        elseif route = "POST scbi closeissue/{id}" { set out = ##class(scbiAPI.impl).CloseIssue(id, body) }
        elseif route = "POST scbi runissueanalysis/{id}" { set out = ##class(scbiAPI.impl).RunIssueAnalysis(id, body) }
        elseif route = "POST scbi completeissueworkflow/{id}" { set out = ##class(scbiAPI.impl).CompleteWorkflow(id, body) }
        elseif route = "GET scdata salesorders/{id}" { set out = ##class(datamodelAPI.impl).GetSalesOrderById(id) }
        elseif route = "PATCH scdata salesorders/{id}" { set out = ##class(datamodelAPI.impl).UpdateSalesOrder(id, body) }
        elseif route = "GET scdata supplyshipments/{id}" { set out = ##class(datamodelAPI.impl).GetSupplyShipmentById(id) }
        elseif route = "PATCH scdata supplyshipments/{id}" { set out = ##class(datamodelAPI.impl).UpdateSupplyShipment(id, body) }
        elseif route = "POST scdata supplyshipments" { set out = ##class(datamodelAPI.impl).CreateSupplyShipment(body) }
        elseif route = "DELETE scdata supplyshipments/{id}" { set out = ##class(datamodelAPI.impl).DeleteSupplyShipment(id) }
        elseif route = "GET scdata supplyshipmentlines/{id}" { set out = ##class(datamodelAPI.impl).GetSupplyShipmentLineById(id) }
        elseif route = "POST scdata supplyshipmentlines" { set out = ##class(datamodelAPI.impl).CreateSupplyShipmentLine(body) }
        elseif route = "PATCH scdata supplyshipmentlines/{id}" { set out = ##class(datamodelAPI.impl).UpdateSupplyShipmentLine(id, body) }
        elseif route = "DELETE scdata supplyshipmentlines/{id}" { set out = ##class(datamodelAPI.impl).DeleteSupplyShipmentLine(id) }
        elseif route = "GET scdata purchaseorders/{id}" { set out = ##class(datamodelAPI.impl).GetPurchaseOrderById(id) }
        elseif route = "PATCH scdata purchaseorders/{id}" { set out = ##class(datamodelAPI.impl).UpdatePurchaseOrder(id, body) }
        elseif route = "GET scbi kpi/definitions/{id}" { set out = ##class(scbiAPI.impl).GetKpiDefinition(id) }
        elseif route = "GET scbi kpi/values/{id}" { set out = ##class(scbiAPI.impl).GetKpiValue(id) }
        elseif route = "PUT scbi kpi/definitions/{id}" { set out = ##class(scbiAPI.impl).UpdateKpiDefinition(id, body) }
        elseif route = "POST scbi kpi/definitions" { set out = ##class(scbiAPI.impl).CreateKpiDefinition(body) }
        elseif route = "DELETE scbi kpi/definitions/{id}" { set out = ##class(scbiAPI.impl).DeleteKpiDefinition(id) }
        else {
            do ..Restore(io, redirected, null)
            return ..Answer(400, "Not an SCO call this application makes: "_method_" "_api_" "_path, .result)
        }
    } catch ex {
        do ..Restore(io, redirected, null)
        return ..Answer(500, ex.DisplayString(), .result)
    }
    do ..Restore(io, redirected, null)
    // SCO's methods answer with a dynamic object, a stream or a JSON string.
    set text = ""
    if $isobject($get(out)) && out.%IsA("%DynamicAbstractObject") {
        set result = out
    } elseif $isobject($get(out)) && out.%IsA("%Stream.Object") {
        set text = out.Read(1000000)
    } elseif '$isobject($get(out)) {
        set text = $get(out)
    }
    if text '= "" try { set result = {}.%FromJSON(text) } catch { set result = {"raw": (text)} }
    return +%response.Status
}

ClassMethod Restore(io As %String, redirected As %Boolean, null As %String) [ Private ]
{
    use io
    do:redirected'="" ##class(%Library.Device).ReDirectIO(redirected)
    close null
}

ClassMethod Answer(status As %Integer, message As %String, Output result As %DynamicAbstractObject) As %Integer [ Private ]
{
    set result = {"Status": "Error", "Message": (message)}
    return status
}

/// Python-friendly wrapper: returns {"status": n, "body": ...} as a JSON string.
ClassMethod CallJSON(method As %String, api As %String, path As %String, body As %String = "") As %String
{
    set payload = $select(body = "": "", 1: {}.%FromJSON(body))
    set status = ..Call(method, api, path, payload, .result)
    return {"status": (+status), "body": (result)}.%ToJSON()
}

}
