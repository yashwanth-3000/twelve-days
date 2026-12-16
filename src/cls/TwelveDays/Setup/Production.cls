/// Adds the Twelve Days hosts to SCO's own production, SC.Core.BP.SCDefaultProduction: the weather feed,
/// the decision analysis process, and the OASIS UBL ship notices in and out.
/// SCO runs one production per namespace, so new integrations are added to it rather than
/// started as a second production.
Class TwelveDays.Setup.Production
{

Parameter PRODUCTION = "SC.Core.BP.SCDefaultProduction";

/// <var>weatherURL</var>, when given, becomes the forecast operation's BaseURL.
ClassMethod Run(weatherURL As %String = "") As %Status
{
    try {
        set prod = ##class(Ens.Config.Production).%OpenId(..#PRODUCTION, , .sc)
        $$$ThrowOnError(sc)
        do ..AddItem(prod, "TwelveDays.Weather.PollService", "TwelveDays.Weather.PollService", "CallInterval", 3600, "Adapter")
        do ..AddItem(prod, "TwelveDays.Weather.HumidityProcess", "TwelveDays.Weather.HumidityProcess")
        do ..AddItem(prod, "TwelveDays.Weather.ForecastOperation", "TwelveDays.Weather.ForecastOperation")
        if weatherURL '= "" do ..SetHostSetting(prod, "TwelveDays.Weather.ForecastOperation", "BaseURL", weatherURL)
        // SCO's issue analysis runs this process for every plan decision, and it asks Sam through the
        // Workflow operation (its name is the workflow role).
        do ..AddItem(prod, "TwelveDays.BP.DecisionAnalysis", "TwelveDays.BP.DecisionAnalysis")
        do ..AddItem(prod, ##class(TwelveDays.BP.DecisionAnalysis).#PLANNER, "EnsLib.Workflow.Operation")
        $$$ThrowOnError(..PlannerRole())
        // OASIS UBL ship notices: in from suppliers (a folder, or POST /ubl through the document service) and
        // out to the stores (written to a folder).
        set folders = ..UBLFolders()
        do ..AddItem(prod, "TwelveDays.UBL.DocumentService", "TwelveDays.UBL.DocumentService")
        do ..AddItem(prod, "TwelveDays.UBL.FileService", "TwelveDays.UBL.FileService")
        do ..SetHostSetting(prod, "TwelveDays.UBL.FileService", "FilePath", folders.in, "Adapter")
        do ..SetHostSetting(prod, "TwelveDays.UBL.FileService", "FileSpec", "*.xml", "Adapter")
        do ..SetHostSetting(prod, "TwelveDays.UBL.FileService", "ArchivePath", folders.done, "Adapter")
        do ..SetHostSetting(prod, "TwelveDays.UBL.FileService", "Charset", "Binary", "Adapter")
        do ..AddItem(prod, "TwelveDays.UBL.SupplierNoticeOperation", "TwelveDays.UBL.SupplierNoticeOperation")
        do ..AddItem(prod, "TwelveDays.UBL.StoreNoticeOperation", "TwelveDays.UBL.StoreNoticeOperation")
        do ..SetHostSetting(prod, "TwelveDays.UBL.StoreNoticeOperation", "FilePath", folders.out, "Adapter")
        do ..SetHostSetting(prod, "TwelveDays.UBL.StoreNoticeOperation", "Charset", "UTF-8", "Adapter")
        // SCO's queue starts one issue analysis at a time; it looks every 30 seconds by default, so the
        // decisions of a plan would take minutes to be priced. Every 5 seconds is enough.
        do ..SetHostSetting(prod, "Queue Issue Analysis", "CallInterval", 5, "Adapter")
        $$$ThrowOnError(prod.%Save())
        set sc = $$$OK
        if ##class(Ens.Director).IsProductionRunning() {
            set sc = ##class(Ens.Director).UpdateProduction()
        }
    } catch ex {
        set sc = ex.AsStatus()
    }
    return sc
}

/// The folders for UBL ship notices, made if missing: in (suppliers' notices to read), in/done (read), out
/// (notices sent to stores). Under /data/twelvedays/ubl when the container has a /data volume, else under the
/// instance's mgr directory. Returns {"in", "done", "out"}.
ClassMethod UBLFolders() As %DynamicObject
{
    set base = $select(##class(%File).DirectoryExists("/data"): "/data/twelvedays/ubl", 1: ##class(%File).ManagerDirectory()_"twelvedays/ubl")
    set folders = {}
    for name = "in", "done", "out" {
        set dir = ##class(%File).NormalizeDirectory(base_"/"_$select(name = "done": "in/done", 1: name))
        if '##class(%File).DirectoryExists(dir) && '##class(%File).CreateDirectoryChain(dir) {
            $$$ThrowStatus($$$ERROR($$$GeneralError, "cannot make the folder "_dir))
        }
        do folders.%Set(name, dir)
    }
    return folders
}

/// The workflow role Sam's tasks go to, with SuperUser and the demo login as members, so the tasks
/// also show in IRIS's Workflow inbox (User Portal). Safe to run again.
ClassMethod PlannerRole() As %Status
{
    set role = ##class(TwelveDays.BP.DecisionAnalysis).#PLANNER
    try {
        if '##class(EnsLib.Workflow.RoleDefinition).%ExistsId(role) {
            $$$ThrowOnError(##class(EnsLib.Workflow.RoleDefinition).CreateRole(role))
        }
        for user = "SuperUser", ##class(TwelveDays.Setup.Demo).DemoName() {
            if '##class(EnsLib.Workflow.UserDefinition).%ExistsId(user) {
                $$$ThrowOnError(##class(EnsLib.Workflow.UserDefinition).CreateUser(user, $select(user = "SuperUser": "Planner", 1: "Planner (demo login)")))
            }
            set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM EnsLib_Workflow.RoleMembership WHERE RoleName = ? AND UserName = ?", role, user)
            if rs.%Next() && (rs.n = 0) {
                $$$ThrowOnError(##class(EnsLib.Workflow.RoleDefinition).AddUserToRole(role, user))
            }
        }
        set sc = $$$OK
    } catch ex {
        set sc = ex.AsStatus()
    }
    return sc
}

ClassMethod SetHostSetting(prod As Ens.Config.Production, itemName As %String, name As %String, value As %String, target As %String = "Host")
{
    for i = 1:1:prod.Items.Count() {
        set item = prod.Items.GetAt(i)
        continue:item.Name'=itemName
        for j = 1:1:item.Settings.Count() {
            set s = item.Settings.GetAt(j)
            if (s.Name = name) && (s.Target = target) set s.Value = value return
        }
        set s = ##class(Ens.Config.Setting).%New()
        set s.Name = name, s.Value = value, s.Target = target
        do item.Settings.Insert(s)
    }
}

ClassMethod AddItem(prod As Ens.Config.Production, name As %String, className As %String, setting As %String = "", value As %String = "", target As %String = "Host")
{
    for i = 1:1:prod.Items.Count() {
        if prod.Items.GetAt(i).Name = name return
    }
    set item = ##class(Ens.Config.Item).%New()
    set item.Name = name, item.ClassName = className, item.PoolSize = 1, item.Enabled = 1
    if setting '= "" {
        set s = ##class(Ens.Config.Setting).%New()
        set s.Name = setting, s.Value = value, s.Target = target
        do item.Settings.Insert(s)
    }
    do prod.Items.Insert(item)
}

}
