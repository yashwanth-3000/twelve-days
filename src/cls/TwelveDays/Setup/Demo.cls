/// Turns a container into the public online demo. Developer Cloud calls it after IRIS starts
/// (IRIS init method <b>SC:##class(TwelveDays.Setup.Demo).Run()</b>); a local install never runs it.
/// <ul>
/// <li>SuperUser, _SYSTEM and Admin get the password in the ADMIN_PASSWORD variable, or a random
/// one nobody knows when it is not set, so the image's well-known password never faces the
/// internet.</li>
/// <li>A demo user (DEMO_USER / DEMO_PASSWORD, default demo / holiday-rush) can read SCO through SCO's
/// read-only API role and work the desk through Twelve Days' API: answer decisions or undo an answer,
/// re-plan, refresh the forecast, send a supplier ship notice or undo it, open the IRIS BI dashboard.
/// It cannot change or delete anything else in SCO, and has no Management Portal page past the empty
/// home page, no code and no security rights (see TwelveDays.Setup.WebApps for the TwelveDaysDesk role).</li>
/// <li>The forecast operation replays the recorded storm week in process, since the replay
/// container does not exist there (WEATHER_MODE=live uses Open-Meteo instead).</li>
/// <li>Every 30 minutes, answers given more than 30 minutes ago are undone and their decisions opened
/// again, and what supplier ship notices sent more than 30 minutes ago changed in SCO is put back, so
/// the next visitor finds the same morning.</li>
/// </ul>
Class TwelveDays.Setup.Demo
{

Parameter ROLES = "SC_SC_API_RO,TwelveDaysDesk";

Parameter TASK = "Twelve Days demo reset";

/// Minutes a decision closed by hand stays closed before the reset opens it again.
Parameter KEEPMINUTES = 30;

ClassMethod Run(root As %String = "/opt/twelvedays") As %Status
{
    set sc = $$$OK
    try {
        $$$ThrowOnError(..Lock())
        $$$ThrowOnError(..DemoUser())
        $$$ThrowOnError(..Announce(root))
        if $zconvert($system.Util.GetEnviron("WEATHER_MODE"), "L") '= "live" {
            $$$ThrowOnError(##class(TwelveDays.Setup.Production).Run(##class(TwelveDays.Setup.Package).FileURL(##class(%File).NormalizeDirectory(root_"/weather-replay"))))
        }
        $$$ThrowOnError(..Schedule())
        // Fetch the forecast and plan now: the hourly poll may have run before the forecast moved in
        // process, and visitors should not find an empty desk until the next hour.
        try {
            $$$ThrowOnError(##class(Ens.Director).CreateBusinessService("TwelveDays.Weather.PollService", .service))
            $$$ThrowOnError(service.ProcessInput(##class(Ens.StringContainer).%New()))
        } catch ex {
            write !, "First forecast not started (the hourly poll will do it): ", ex.DisplayString(), !
        }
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

/// Puts the demo login in web/demo.json, so the sign-in card starts filled in with it. The Docker install
/// gets the file from docker-compose.yml instead; an install into an existing SCO has none, and the card
/// asks for the reader's own SCO login.
ClassMethod Announce(root As %String) As %Status
{
    set password = $system.Util.GetEnviron("DEMO_PASSWORD")
    set:password="" password = "holiday-rush"
    set file = ##class(%Stream.FileCharacter).%New()
    $$$QuitOnError(file.LinkToFile(##class(%File).NormalizeDirectory(root_"/web")_"demo.json"))
    set file.TranslateTable = "UTF8"
    do file.Write({"user": (..DemoName()), "password": (password)}.%ToJSON())
    return file.%Save()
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
    set task.Description = "Undoes the answers the online demo's visitors gave and opens their decisions again"
    set task.RunAsUser = "SuperUser"
    set task.TimePeriod = 0, task.DailyFrequency = 1, task.DailyFrequencyTime = 0, task.DailyIncrement = 30
    set task.DailyStartTime = 0, task.DailyEndTime = 86399
    // A new task's StartDate defaults to tomorrow; the demo needs its reset from the first day.
    set task.StartDate = +$horolog
    return task.%Save()
}

/// Puts back what visitors' answers to decisions and their supplier ship notices changed in SCO
/// (TwelveDays.Plan.Options.Revert, TwelveDays.UBL.Inbound.Revert), then
/// opens again, through SCO's own Issue API, every Twelve Days decision closed by hand (on the demo, by a
/// visitor) that has not changed for KEEPMINUTES. Issues Twelve Days closed itself are left alone,
/// since re-planning and the humidity check manage those: the plan's notes start "No longer needed:",
/// the humidity check's "No longer forecast:" (TwelveDays.Humidity.Zones). Returns how many it opened.
/// (SCO's close action records neither who closed an Issue nor closeTime, so the note and
/// lastUpdatedTime are what tell them apart.) <var>minutes</var> overrides KEEPMINUTES; 0 opens them all now.
ClassMethod Reset(minutes As %Integer = -1) As %Integer [ Language = python ]
{
    import iris, json

    sco = iris.cls("TwelveDays.Util.SCO")
    keep = int(minutes) if int(minutes) >= 0 else int(iris.cls("TwelveDays.Setup.Demo")._GetParameter("KEEPMINUTES"))
    # First put back the dates visitors' answers changed in SCO's orders and shipments, and what the supplier
    # ship notices they sent changed (shipments they created are deleted).
    restored = iris.cls("TwelveDays.Plan.Options").Revert(keep)
    restored += iris.cls("TwelveDays.UBL.Inbound").Revert(keep, 0)
    opened = 0
    for (uid,) in list(iris.sql.exec(
            "SELECT %EXACT(uid) FROM SC_Data.Issue WHERE status = 'closed' "
            "AND (uid %STARTSWITH 'PLAN-' OR uid %STARTSWITH 'HUMIDITY-') "
            "AND (resolutionNote IS NULL OR NOT (resolutionNote %STARTSWITH 'No longer needed:' "
            "OR resolutionNote %STARTSWITH 'No longer forecast:')) "
            "AND lastUpdatedTime <= DATEADD('mi', ?, GETUTCDATE())", -keep)):
        got = json.loads(sco.CallJSON("GET", "scdata", f"/issues/{uid}", ""))
        if int(got["status"]) != 200:
            raise RuntimeError(f"SCO refused GET /issues/{uid}: {got}")
        issue = got["body"]
        issue.update({"status": "open", "resolutionNote": "", "resolutionType": ""})
        # Fields SCO fills in itself are refused on the way back in.
        for k in ("ID", "closeTime", "resolutionUser", "lastUpdatedTime", "recordCreatedTime", "latestAnalysis"):
            issue.pop(k, None)
        put = json.loads(sco.CallJSON("PUT", "scdata", f"/issues/{uid}", json.dumps(issue)))
        if int(put["status"]) not in (200, 201):
            raise RuntimeError(f"SCO refused PUT /issues/{uid}: {put}")
        opened += 1
    if restored or opened:
        # Plan again: the decisions get their options priced from the data as it was.
        iris.cls("TwelveDays.Plan.Packing").Replan(120)
    return opened
}

}
