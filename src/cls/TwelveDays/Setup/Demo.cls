/// Turns a container into the public online demo. Developer Cloud calls it after IRIS starts
/// (IRIS init method <b>SC:##class(TwelveDays.Setup.Demo).Run()</b>); a local install never runs it.
/// <ul>
/// <li>SuperUser, _SYSTEM and Admin get the password in the ADMIN_PASSWORD variable, or a random
/// one nobody knows when it is not set, so the image's well-known password never faces the
/// internet.</li>
/// <li>A demo user (DEMO_USER / DEMO_PASSWORD, default demo / holiday-rush) gets only SCO's own API
/// roles: it can use every desk page, including marking a decision done, but has no Management
/// Portal, no code and no security rights.</li>
/// <li>The forecast operation replays the recorded storm week in process, since the replay
/// container does not exist there (WEATHER_MODE=live uses Open-Meteo instead).</li>
/// <li>Every 30 minutes, decisions closed by hand more than 30 minutes ago are opened again, so the
/// next visitor finds the same morning.</li>
/// </ul>
Class TwelveDays.Setup.Demo
{

Parameter ROLES = "SC_SC_API_CRUD,SC_SC_API_Analytics";

Parameter TASK = "Twelve Days demo reset";

/// Minutes a decision closed by hand stays closed before the reset opens it again.
Parameter KEEPMINUTES = 30;

ClassMethod Run(root As %String = "/opt/twelvedays") As %Status
{
    set sc = $$$OK
    try {
        $$$ThrowOnError(..Lock())
        $$$ThrowOnError(..DemoUser())
        if $zconvert($system.Util.GetEnviron("WEATHER_MODE"), "L") '= "live" {
            $$$ThrowOnError(##class(TwelveDays.Setup.Production).Run("file://"_##class(%File).NormalizeDirectory(root_"/weather-replay")))
        }
        $$$ThrowOnError(..Schedule())
        write !, "Online demo ready; reset: ", ..Reset(), !
    } catch ex {
        set sc = ex.AsStatus()
    }
    return sc
}

/// Replaces the image's default passwords on the administrator accounts.
ClassMethod Lock() As %Status
{
    new $namespace
    set $namespace = "%SYS"
    set password = $system.Util.GetEnviron("ADMIN_PASSWORD")
    if password = "" set password = $translate($system.Encryption.Base64Encode($system.Encryption.GenCryptRand(24)), "+/=", "xyz")
    for user = "SuperUser", "_SYSTEM", "Admin" {
        continue:'##class(Security.Users).Exists(user)
        kill p
        set p("Password") = password, p("ChangePassword") = 0, p("PasswordNeverExpires") = 1
        set sc = ##class(Security.Users).Modify(user, .p)
        return:$$$ISERR(sc) sc
    }
    return $$$OK
}

ClassMethod DemoUser() As %Status
{
    new $namespace
    set $namespace = "%SYS"
    set name = ..DemoName()
    set password = $system.Util.GetEnviron("DEMO_PASSWORD")
    set:password="" password = "holiday-rush"
    kill p
    set p("Password") = password, p("Roles") = ..#ROLES, p("NameSpace") = "SC", p("Enabled") = 1
    set p("FullName") = "Twelve Days demo", p("ChangePassword") = 0, p("PasswordNeverExpires") = 1
    if '##class(Security.Users).Exists(name) {
        set sc = ##class(Security.Users).Create(name, ..#ROLES, password, "Twelve Days demo", "SC")
        return:$$$ISERR(sc) sc
    }
    return ##class(Security.Users).Modify(name, .p)
}

ClassMethod DemoName() As %String
{
    set name = $system.Util.GetEnviron("DEMO_USER")
    return $select(name = "": "demo", 1: name)
}

/// Runs the reset every 30 minutes, as SuperUser (it reopens Issues through SCO's own API).
ClassMethod Schedule() As %Status
{
    new $namespace
    set $namespace = "%SYS"
    set id = "", name = ..#TASK
    &sql(SELECT ID INTO :id FROM %SYS.Task WHERE Name = :name)
    set task = $select(SQLCODE = 0: ##class(%SYS.Task).%OpenId(id), 1: ##class(%SYS.Task).%New())
    set task.Name = ..#TASK, task.NameSpace = "SC", task.TaskClass = "TwelveDays.Setup.DemoResetTask"
    set task.Description = "Opens again the decisions the online demo's visitors closed"
    set task.RunAsUser = "SuperUser"
    set task.TimePeriod = 0, task.DailyFrequency = 1, task.DailyFrequencyTime = 0, task.DailyIncrement = 30
    set task.DailyStartTime = 0, task.DailyEndTime = 86399
    return task.%Save()
}

/// Opens again, through SCO's own Issue API, every Twelve Days decision closed by hand (on the demo, by a
/// visitor) that has not changed for KEEPMINUTES. Issues the plan closed itself, whose note starts
/// "No longer needed:", are left alone: re-planning manages those. Returns how many it opened.
/// (SCO's close action records neither who closed an Issue nor closeTime, so the note and
/// lastUpdatedTime are what tell them apart.) <var>minutes</var> overrides KEEPMINUTES; 0 opens them all now.
ClassMethod Reset(minutes As %Integer = -1) As %Integer [ Language = python ]
{
    import iris, json

    sco = iris.cls("TwelveDays.Util.SCO")
    keep = int(minutes) if int(minutes) >= 0 else int(iris.cls("TwelveDays.Setup.Demo")._GetParameter("KEEPMINUTES"))
    opened = 0
    for (uid,) in list(iris.sql.exec(
            "SELECT %EXACT(uid) FROM SC_Data.Issue WHERE status = 'closed' "
            "AND (uid %STARTSWITH 'PLAN-' OR uid %STARTSWITH 'HUMIDITY-') "
            "AND (resolutionNote IS NULL OR NOT (resolutionNote %STARTSWITH 'No longer needed:')) "
            "AND lastUpdatedTime <= DATEADD('mi', ?, GETUTCDATE())", -keep)):
        got = json.loads(sco.CallJSON("GET", "scdata", f"/issues/{uid}", ""))
        if int(got["status"]) != 200:
            raise RuntimeError(f"SCO refused GET /issues/{uid}: {got}")
        issue = got["body"]
        issue.update({"status": "open", "resolutionNote": "", "resolutionType": ""})
        # Fields SCO fills in itself are refused on the way back in.
        for k in ("ID", "closeTime", "resolutionUser", "lastUpdatedTime", "recordCreatedTime"):
            issue.pop(k, None)
        put = json.loads(sco.CallJSON("PUT", "scdata", f"/issues/{uid}", json.dumps(issue)))
        if int(put["status"]) not in (200, 201):
            raise RuntimeError(f"SCO refused PUT /issues/{uid}: {put}")
        opened += 1
    return opened
}

}
