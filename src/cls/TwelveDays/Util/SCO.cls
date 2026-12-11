/// Calls SCO's own REST APIs from inside the instance, so objects such as KPIs and Issues
/// are created through the same validation as any other SCO client.
Class TwelveDays.Util.SCO
{

/// <var>api</var> is "scdata" (data, including Issues) or "scbi" (KPIs and issue actions).
/// Returns the HTTP status; the parsed JSON body (if any) is returned in <var>result</var>.
ClassMethod Call(method As %String, api As %String, path As %String, body As %DynamicAbstractObject = "", Output result As %DynamicAbstractObject) As %Integer
{
    set result = ""
    set req = ##class(%Net.HttpRequest).%New()
    set req.Server = "localhost", req.Port = 52773, req.Timeout = 30
    set req.Username = "SuperUser", req.Password = "SYS"
    set req.ContentType = "application/json"
    if $isobject(body) do req.EntityBody.Write(body.%ToJSON())
    $$$ThrowOnError(req.Send(method, "/api/SC/"_api_"/v1"_path))
    set text = req.HttpResponse.Data
    if $isobject(text) set text = text.Read(1000000)
    if text '= "" {
        try { set result = {}.%FromJSON(text) } catch { set result = {"raw": (text)} }
    }
    return req.HttpResponse.StatusCode
}

/// Python-friendly wrapper: returns {"status": n, "body": ...} as a JSON string.
ClassMethod CallJSON(method As %String, api As %String, path As %String, body As %String = "") As %String
{
    set payload = $select(body = "": "", 1: {}.%FromJSON(body))
    set status = ..Call(method, api, path, payload, .result)
    return {"status": (+status), "body": (result)}.%ToJSON()
}

}
