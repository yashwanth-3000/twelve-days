/// Registers the Twelve Days web applications: the REST API and the web page that uses it.
Class TwelveDays.Setup.WebApps
{

/// <var>root</var> is the folder holding web/.
ClassMethod Run(root As %String = "/opt/twelvedays") As %Status
{
    new $namespace
    set $namespace = "%SYS"
    kill p
    set p("DispatchClass") = "TwelveDays.API.REST"
    set p("NameSpace") = "SC"
    set p("AutheEnabled") = 32          // password, same login as SCO's own APIs
    set p("MatchRoles") = ":%DB_SC"
    set p("Enabled") = 1
    set p("Description") = "Twelve Days REST API"
    $$$ThrowOnError(..Save("/api/twelvedays/v1", .p))

    // The page is static files only: it holds no data. Every number it shows comes from the
    // password-protected APIs (ours and SCO's), called with the login the user types into it.
    kill p
    set p("Path") = ##class(%File).NormalizeDirectory(root_"/web")
    set p("NameSpace") = "SC"
    set p("AutheEnabled") = 64          // unauthenticated: anyone may load the page, not the data
    set p("ServeFiles") = 1
    set p("ServeFilesTimeout") = 0      // no browser caching, so a new build shows at once
    set p("Enabled") = 1
    set p("Description") = "Twelve Days web page"
    return ..Save("/twelvedays", .p)
}

ClassMethod Save(name As %String, ByRef props) As %Status
{
    if ##class(Security.Applications).Exists(name) {
        return ##class(Security.Applications).Modify(name, .props)
    }
    return ##class(Security.Applications).Create(name, .props)
}

}
