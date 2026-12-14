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

    // The pages are a static build and hold no data: every number they show comes from the password-protected
    // APIs (ours and SCO's), called with the login the user types in. TwelveDays.Web.Files serves the build's
    // files. Anyone may load them, so the application runs with one narrow role of its own: read access to SC's
    // database, which is what running that class and finding the build's folder takes, and nothing else.
    set web = ##class(%File).NormalizeDirectory(root_"/web")
    set ^|"SC"|TwelveDays.Setup("web") = web
    if '##class(Security.Roles).Exists("TwelveDaysWeb") {
        $$$ThrowOnError(##class(Security.Roles).Create("TwelveDaysWeb", "Loads the Twelve Days web pages", "%DB_SC:R"))
    }
    kill p
    set p("DispatchClass") = "TwelveDays.Web.Files"
    set p("Path") = ""
    set p("ServeFiles") = 0
    set p("NameSpace") = "SC"
    set p("AutheEnabled") = 64          // unauthenticated: anyone may load the pages, not the data
    set p("MatchRoles") = ":TwelveDaysWeb"
    set p("Enabled") = 1
    set p("Description") = "Twelve Days web pages"
    return ..Save("/twelvedays", .p)
}

/// Demo container only: the server's root (/) and /twelvedays without its slash lead to the home page.
/// Called from docker/iris.script after Run, never by the package install.
ClassMethod Root() As %Status
{
    new $namespace
    set $namespace = "%SYS"
    if ##class(Security.Applications).Exists("/") {
        set app = ##class(Security.Applications).%OpenId("/")
        // Leave a root application that someone else set up alone.
        return:$isobject(app)&&(app.DispatchClass'="TwelveDays.Web.Home") $$$OK
    }
    kill p
    set p("DispatchClass") = "TwelveDays.Web.Home"
    set p("NameSpace") = "SC"
    set p("AutheEnabled") = 64
    set p("MatchRoles") = ":TwelveDaysWeb"
    set p("Enabled") = 1
    set p("Description") = "Leads to the Twelve Days home page"
    return ..Save("/", .p)
}

ClassMethod Save(name As %String, ByRef props) As %Status
{
    if ##class(Security.Applications).Exists(name) {
        return ##class(Security.Applications).Modify(name, .props)
    }
    return ##class(Security.Applications).Create(name, .props)
}

}
