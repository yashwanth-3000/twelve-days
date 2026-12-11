/// Registers the Twelve Days web applications (REST API now; the web page later).
Class TwelveDays.Setup.WebApps
{

ClassMethod Run() As %Status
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
    return ..Save("/api/twelvedays/v1", .p)
}

ClassMethod Save(name As %String, ByRef props) As %Status
{
    if ##class(Security.Applications).Exists(name) {
        return ##class(Security.Applications).Modify(name, .props)
    }
    return ##class(Security.Applications).Create(name, .props)
}

}
