/// Serves the Twelve Days web pages at /twelvedays/ from the built files in web/.
/// <p>The pages are a static build: each address has a file (/twelvedays/plan/ is plan/index.html), and
/// the browser reads every number from the password-protected APIs. A dispatch class is used instead of plain
/// file serving for three reasons: addresses without .html (so a reload or a shared link works), files sent as
/// UTF-8 exactly as built, and caching that fits the build (the files under _next/static/ have the build's hash
/// in their names, so they are cached for a year; everything else is checked again on every load).</p>
Class TwelveDays.Web.Files Extends %CSP.REST
{

Parameter UseSession = 0;

/// Characters allowed in a file path. The build's own names use only these.
Parameter SAFE = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-!~/";

/// Every address under /twelvedays/ goes to Serve: the route is a regular expression, so (.*) is the whole path.
XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
  <Route Url="/(.*)" Method="GET" Call="Serve"/>
  <Route Url="/(.*)" Method="HEAD" Call="Serve"/>
</Routes>
}

ClassMethod Serve(path As %String) As %Status
{
    try {
        set root = $get(^TwelveDays.Setup("web"))
        set file = ..Resolve(root, path)
        if file = "" {
            set %response.Status = "404 Not Found"
            set file = root_"404.html"
            if '##class(%File).Exists(file) {
                set %response.ContentType = "text/plain"
                write "Not found"
                return $$$OK
            }
        }
        return ..Send(file, "/"_path)
    } catch ex {
        set %response.Status = "500 Internal Server Error"
        return $$$OK
    }
}

/// The file for <var>url</var> under <var>root</var>, or "" when there is none or the path is not allowed.
ClassMethod Resolve(root As %String, url As %String) As %String
{
    return:root="" ""
    set path = $zstrip(url, "<", "/")
    // Only the build's own characters, and never a step up out of web/.
    return:$translate(path, ..#SAFE)'="" ""
    return:(path [ "..")||(path [ "//") ""
    set:$extract(path, *)="/" path = $extract(path, 1, *-1)
    return:path="" root_"index.html"
    set file = root_path
    if ##class(%File).DirectoryExists(file) {
        // A page's address is its folder: /twelvedays/plan/ is plan/index.html.
        return:##class(%File).Exists(file_"/index.html") file_"/index.html"
        return ""
    }
    return:##class(%File).Exists(file) file
    return:##class(%File).Exists(file_".html") file_".html"
    return ""
}

ClassMethod Send(file As %String, url As %String) As %Status
{
    set ext = $zconvert($piece(file, ".", *), "L")
    set type = $case(ext, "html":"text/html", "js":"text/javascript", "css":"text/css", "txt":"text/plain",
        "json":"application/json", "svg":"image/svg+xml", "woff2":"font/woff2", "png":"image/png", "ico":"image/x-icon",
        :"application/octet-stream")
    set %response.ContentType = type
    // Send the bytes as built (UTF-8) and say so, instead of letting IRIS translate them.
    if $case(ext, "html":1, "js":1, "css":1, "txt":1, "json":1, "svg":1, :0) {
        set %response.CharSet = "utf-8"
    }
    set %response.NoCharSetConvert = 1
    if url [ "/_next/static/" {
        do %response.SetHeader("Cache-Control", "public, max-age=31536000, immutable")
    } else {
        do %response.SetHeader("Cache-Control", "no-cache")
    }
    do %response.SetHeader("X-Content-Type-Options", "nosniff")
    set stream = ##class(%Stream.FileBinary).%New()
    $$$ThrowOnError(stream.LinkToFile(file))
    set %response.ContentLength = stream.Size
    return:%request.Method="HEAD" $$$OK
    return stream.OutputToDevice()
}

}
