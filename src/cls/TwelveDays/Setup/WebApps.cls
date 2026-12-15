/// Registers the Twelve Days web applications: the REST API and the web page that uses it.
Class TwelveDays.Setup.WebApps
{

/// <var>root</var> is the folder holding web/.
ClassMethod Run(root As %String = "/opt/twelvedays") As %Status
{
    new $namespace
    set $namespace = "%SYS"
    // The API's code queries SC_Data and keeps the plan in TwelveDays_Data. SQL checks table privileges apart
    // from resources, so a user SCO lets read its data (SC_Data_API) could still not run those queries; only
    // %All skips the check. SCO's own APIs solve this the same way: they give their users SQL-only roles. So the
    // API gives everyone who signs in to it one role holding exactly these SQL privileges, and what each user
    // may ask for is still decided by the SC_Data_API READ/WRITE checks in TwelveDays.API.REST.
    // The role also reads SCO's KPIs (SC_BI_API:READ), so the desk can show Twelve Days' KPIs to a user
    // with SCO's read-only role; GET /kpi only serves the KPIs Twelve Days defines.
    if '##class(Security.Roles).Exists("TwelveDaysAPI") {
        $$$ThrowOnError(##class(Security.Roles).Create("TwelveDaysAPI", "SQL privileges the Twelve Days API runs with", "SC_BI_API:R"))
    } else {
        kill r
        set r("Resources") = "SC_BI_API:R"
        $$$ThrowOnError(##class(Security.Roles).Modify("TwelveDaysAPI", .r))
    }
    $$$ThrowOnError(..GrantSQL("TwelveDaysAPI"))
    // TwelveDaysDesk is for a user who may work the desk (close its decisions, re-plan) but must not change
    // SCO's data anywhere else, such as the online demo's public login. It holds no rights of its own outside
    // this API (it only lets the user open IRIS BI dashboards: SCO's /csp/sc application asks for %Ens_Portal,
    // the dashboard viewer for %DeepSee_Portal); inside it, the application roles below add SCO's write
    // rights, so its only ways to change anything are this API's own endpoints.
    kill r
    set r("Description") = "Works the Twelve Days desk without other SCO write rights"
    set r("Resources") = "%Ens_Portal:U,%DeepSee_Portal:U"
    if ##class(Security.Roles).Exists("TwelveDaysDesk") {
        $$$ThrowOnError(##class(Security.Roles).Modify("TwelveDaysDesk", .r))
    } else {
        $$$ThrowOnError(##class(Security.Roles).Create("TwelveDaysDesk", r("Description"), r("Resources")))
    }
    kill p
    set p("DispatchClass") = "TwelveDays.API.REST"
    set p("NameSpace") = "SC"
    set p("AutheEnabled") = 32          // password, same login as SCO's own APIs
    // Application roles, each "role a user holds:roles added in this application", as SCO's own APIs do:
    // everyone gets the API's SQL role and SCO's KPI SQL role; SCO's CRUD role gets its SQL role, as in
    // SCO's data API; TwelveDaysDesk gets SCO's write roles here, and only here.
    set p("MatchRoles") = ":%DB_SC:TwelveDaysAPI:SC_SC_KPI_Select,SC_SC_API_CRUD:SC_SC_Dictionary_All,"_
        "TwelveDaysDesk:SC_SC_API_CRUD:SC_SC_API_Analytics:SC_SC_Dictionary_All"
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

/// Reading SCO's data; reading and writing the plan's own tables. Granted per schema, so tables added later
/// are covered too.
ClassMethod GrantSQL(role As %String) As %Status
{
    new $namespace
    set $namespace = "SC"
    for stmt = "GRANT SELECT ON SCHEMA SC_Data TO "_role, "GRANT SELECT, INSERT, UPDATE, DELETE ON SCHEMA TwelveDays_Data TO "_role {
        set rs = ##class(%SQL.Statement).%ExecDirect(, stmt)
        if rs.%SQLCODE < 0 return $$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message)
    }
    return $$$OK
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
