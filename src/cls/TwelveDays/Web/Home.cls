/// Sends a visitor at the server's root (/) or at /twelvedays without its slash to the home page, /twelvedays/.
/// Registered only in the demo container (docker/iris.script calls TwelveDays.Setup.WebApps.Root): on an instance
/// the package is installed into, the root belongs to its owner.
Class TwelveDays.Web.Home Extends %CSP.REST
{

Parameter UseSession = 0;

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/(.*)" Method="GET" Call="Go"/>
  <Route Url="/(.*)" Method="HEAD" Call="Go"/>
</Routes>
}

ClassMethod Go(path As %String) As %Status
{
    // Only the root and the app's own name move; anything else under / is not ours.
    if (path '= "") && (path '= "twelvedays") {
        set %response.Status = "404 Not Found"
        set %response.ContentType = "text/plain"
        write "Not found"
        return $$$OK
    }
    set %response.Status = "302 Found"
    do %response.SetHeader("Location", "/twelvedays/")
    do %response.SetHeader("Cache-Control", "no-cache")
    return $$$OK
}

}
