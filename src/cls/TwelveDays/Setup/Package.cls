/// Installs Twelve Days into a running SCO instance from its IPM package (module.xml). It does
/// what the Docker build does before and around TwelveDays.Setup.Installer: adds the Python
/// packages, fetches and verifies the contest dataset, and turns on IRIS BI for /csp/sc. The
/// weather comes from the recorded storm week, read in process (there is no replay container).
Class TwelveDays.Setup.Package
{

/// Contest dataset: the starter kit repository and the commit the checksums in
/// docker/dataset.sha256 belong to (the same pin as docker/fetch-dataset.sh).
Parameter KITREPO = "isc-chlangle/sc-developer-contest-setup";

Parameter KITSHA = "90f15b90705043aab2cd79092db925acc3604a62";

/// Longest the setup may take, in seconds.
Parameter TIMEOUT = 1800;

/// Called by IPM after it has copied the package files to <var>root</var>.
/// <var>loadData</var> 0 keeps SC data that is already loaded (for example a second install); it must be
/// the contest dataset, which the installer checks before changing anything.
///
/// IPM runs an install inside one transaction and keeps the locks it takes (for example on the
/// cubes it compiles) until that transaction ends. The setup loads about 100,000 rows into SCO's
/// tables, builds those cubes and updates the running production, so it cannot run inside it.
/// It runs in its own process instead, which waits for the package manager to finish first.
/// Follow it with <method>Wait</method>, or read install.log in <var>root</var>.
ClassMethod Install(root As %String, loadData As %Boolean = 1) As %Status
{
    set root = ##class(%File).NormalizeDirectory(root)
    kill ^TwelveDays.Setup("install")
    set ^TwelveDays.Setup("install", "status") = "starting"
    set ^TwelveDays.Setup("install", "log") = root_"install.log"
    job ..Setup(root, loadData, $job)::10
    if '$test return $$$ERROR($$$GeneralError, "could not start the Twelve Days setup process")
    write !, "Twelve Days: setup continues in process ", $zchild, " once the package is in place (about 2 minutes).",
          !, "Follow it with:  do ##class(TwelveDays.Setup.Package).Wait()", !
    return $$$OK
}

/// Called by IPM before it removes the package (zpm "uninstall twelve-days"); can also be run by hand.
/// Takes out everything the setup added to SCO outside the package's own classes: the weather and UBL items
/// in SCO's production, the web applications and roles, the demo login and its reset task, the KPI
/// definitions, the dashboard and pivots, the colour lists, the cube data and the plan's own tables.
/// Kept: the SCO Issues the plan raised (people may have left notes on them) and SCO's own tables,
/// which hold the contest dataset.
ClassMethod Uninstall() As %Status
{
    set sc = $$$OK
    try {
        // The production first, so no weather refresh starts while the rest goes.
        set prod = ##class(Ens.Config.Production).%OpenId(##class(TwelveDays.Setup.Production).#PRODUCTION)
        if $isobject(prod) {
            for i = prod.Items.Count():-1:1 {
                set item = prod.Items.GetAt(i)
                // Its own hosts, and the Workflow operation that stands for the person who answers.
                if (item.ClassName ? 1"TwelveDays.".E) || (item.Name = ##class(TwelveDays.BP.DecisionAnalysis).#PLANNER) {
                    do prod.Items.RemoveAt(i)
                    do ##class(Ens.Config.Item).%DeleteId(item.%Id())
                } elseif item.Name = "Queue Issue Analysis" {
                    // SCO's own host: back to its default interval.
                    for j = item.Settings.Count():-1:1 {
                        if (item.Settings.GetAt(j).Name = "CallInterval") do item.Settings.RemoveAt(j)
                    }
                }
            }
            $$$ThrowOnError(prod.%Save())
            if ##class(Ens.Director).IsProductionRunning() $$$ThrowOnError(##class(Ens.Director).UpdateProduction())
        }
        set kpis = ##class(TwelveDays.API.REST).#KPIS
        for i = 1:1:$length(kpis, ",") {
            do ##class(TwelveDays.Util.SCO).Call("DELETE", "scbi", "/kpi/definitions/"_$piece(kpis, ",", i))
        }
        do ##class(%DeepSee.UserLibrary.Utils).%DeleteFolderContents("Twelve Days")
        for list = ##class(TwelveDays.Setup.Dashboards).#PLANCOLOURS, ##class(TwelveDays.Setup.Dashboards).#EXPIRYCOLOURS,
                   ##class(TwelveDays.Setup.Dashboards).#ZONECOLOURS {
            do ##class(%DeepSee.TermList).%DeleteTermList(list)
        }
        set cubes = ##class(TwelveDays.Setup.Analytics).#CUBES
        for i = 1:1:$length(cubes, ",") { do ##class(%DeepSee.Utils).%KillCube($piece(cubes, ",", i)) }
        $$$ThrowOnError(..KillTables("TwelveDays."))
        kill ^TwelveDays.Setup, ^TwelveDays.Plan, ^TwelveDays.Issues, ^TwelveDays.Decision, ^TwelveDays.UBL
        if ##class(EnsLib.Workflow.RoleDefinition).%ExistsId(##class(TwelveDays.BP.DecisionAnalysis).#PLANNER) {
            do ##class(EnsLib.Workflow.RoleDefinition).%DeleteId(##class(TwelveDays.BP.DecisionAnalysis).#PLANNER)
        }
        $$$ThrowOnError(..UninstallSecurity())
        write !, "Twelve Days: removed from SCO. Its SCO Issues (PLAN-, HUMIDITY-) are kept.", !
    } catch ex {
        set sc = ex.AsStatus()
    }
    return sc
}

/// Deletes the rows of every table the package's classes store (the plan, the weather hours, the
/// cube facts), so removing the classes leaves no data behind.
ClassMethod KillTables(package As %String) As %Status
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT Name FROM %Dictionary.CompiledClass WHERE Name %STARTSWITH ? AND ClassType = 'persistent'", package)
    if rs.%SQLCODE < 0 return $$$ERROR($$$SQLError, rs.%SQLCODE, rs.%Message)
    while rs.%Next() {
        // Classes a business process generates for its own lists have no extent of their own: their
        // rows are stored with the process, and go with its extent.
        continue:'##class(%Dictionary.CompiledMethod).%ExistsId(rs.Name_"||%KillExtent")
        set sc = $classmethod(rs.Name, "%KillExtent")
        return:$$$ISERR(sc) sc
        // %KillExtent leaves a class's stream properties (a UBL document's XML) in their own global.
        set st = ##class(%SQL.Statement).%ExecDirect(, "SELECT StreamLocation FROM %Dictionary.CompiledStorage WHERE parent = ?", rs.Name)
        while st.%Next() {
            set loc = st.StreamLocation
            if (loc ? 1"^"1.E) && (loc '[ "(") kill @loc
        }
    }
    return $$$OK
}

ClassMethod UninstallSecurity() As %Status
{
    set name = ##class(TwelveDays.Setup.Demo).DemoName(), task = ##class(TwelveDays.Setup.Demo).#TASK
    new $namespace
    set $namespace = "%SYS"
    &sql(SELECT ID INTO :id FROM %SYS.Task WHERE Name = :task)
    if SQLCODE = 0 $$$QuitOnError(##class(%SYS.Task).%DeleteId(id))
    if ##class(Security.Users).Exists(name) $$$QuitOnError(##class(Security.Users).Delete(name))
    for app = "/twelvedays", "/api/twelvedays/v1" {
        if ##class(Security.Applications).Exists(app) $$$QuitOnError(##class(Security.Applications).Delete(app))
    }
    // The root application only when it is the one the demo container added.
    set root = ##class(Security.Applications).%OpenId("/")
    if $isobject(root) && (root.DispatchClass = "TwelveDays.Web.Home") {
        kill root
        $$$QuitOnError(##class(Security.Applications).Delete("/"))
    }
    for role = "TwelveDaysAPI", "TwelveDaysDesk", "TwelveDaysWeb" {
        if ##class(Security.Roles).Exists(role) $$$QuitOnError(##class(Security.Roles).Delete(role))
    }
    return $$$OK
}

/// Waits for the setup started by <method>Install</method> to finish, prints its log and
/// returns its status.
ClassMethod Wait(timeout As %Integer = {..#TIMEOUT}) As %Status
{
    set waited = 0
    while ($get(^TwelveDays.Setup("install", "status")) ? 1(1"starting",1"running")) && (waited < timeout) {
        hang 2
        set waited = waited + 2
    }
    set file = ##class(%Stream.FileCharacter).%New()
    if file.LinkToFile($get(^TwelveDays.Setup("install", "log"))) = 1 {
        while 'file.AtEnd { write file.ReadLine(), ! }
    }
    set status = $get(^TwelveDays.Setup("install", "status"))
    if status = "" return $$$ERROR($$$GeneralError, "no Twelve Days setup has been started")
    if status ? 1(1"starting",1"running") return $$$ERROR($$$GeneralError, "the setup is still "_status)
    return status
}

/// The setup itself, in its own process. Waits until the process that started it (IPM) has
/// left its transaction, then does what the Docker build does; output goes to install.log.
ClassMethod Setup(root As %String, loadData As %Boolean, parent As %Integer)
{
    set waited = 0
    while waited < 600 {
        set p = ##class(%SYS.ProcessQuery).%OpenId(parent)
        quit:'$isobject(p)
        quit:'p.InTransaction
        hang 1
        set waited = waited + 1
    }
    set ^TwelveDays.Setup("install", "status") = "running"
    set log = ^TwelveDays.Setup("install", "log"), sc = $$$OK
    open log:("NWS"):5
    if '$test set ^TwelveDays.Setup("install", "status") = $$$ERROR($$$GeneralError, "cannot write "_log) quit
    use log
    try {
        write "Twelve Days: installing from ", root, !
        $$$ThrowOnError(..PythonPackages(root_"docker/requirements.txt"))
        $$$ThrowOnError(..FetchDataset(root_"docker/dataset.sha256", root_"dataset/"))
        $$$ThrowOnError(..EnableAnalytics())
        $$$ThrowOnError(##class(TwelveDays.Setup.Installer).Run(root, loadData, ..FileURL(root_"weather-replay/")))
        write !, "Twelve Days: ready at /twelvedays/", !
    } catch ex {
        set sc = ex.AsStatus()
        write !, "Twelve Days setup failed: ", $system.Status.GetErrorText(sc), !
    }
    close log
    set ^TwelveDays.Setup("install", "status") = sc
}

/// A file:// URL for a folder: file:///opt/x/ on Linux and macOS, file:///C:/InterSystems/x/ on Windows.
ClassMethod FileURL(folder As %String) As %String
{
    set path = $translate(folder, "\", "/")
    return "file://"_$select($extract(path) = "/": "", 1: "/")_path
}

/// Adds the pinned, hash-checked wheels in <var>requirements</var> to IRIS's embedded Python,
/// the same way the Dockerfile does. Skipped when they are already there.
ClassMethod PythonPackages(requirements As %String) As %Status [ Language = python ]
{
    import iris, os, re, shutil, subprocess, sys
    from importlib import metadata

    wanted = {}
    with open(requirements, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"\s*([A-Za-z0-9_.-]+)==([^\s;]+)", line)
            if m:
                wanted[m.group(1)] = m.group(2)
    def installed(name):
        try:
            return metadata.version(name)
        except metadata.PackageNotFoundError:
            return None
    if all(installed(n) == v for n, v in wanted.items()):
        print("Python packages already there:", ", ".join(f"{n} {v}" for n, v in wanted.items()))
        return iris.cls("%SYSTEM.Status").OK()
    target = os.path.join(iris.cls("%Library.File").ManagerDirectory(), "python")
    python = shutil.which("python3") or shutil.which("python")
    if not python:
        return iris.cls("%SYSTEM.Status").Error(5001, "python3 with pip is needed to add " + ", ".join(wanted))
    run = subprocess.run([python, "-m", "pip", "install", "--no-cache-dir", "--require-hashes", "--no-deps",
                          "--only-binary=:all:", "--upgrade", "--target", target, "-r", requirements],
                         capture_output=True, text=True, timeout=600)
    print(run.stdout[-2000:])
    if run.returncode != 0:
        return iris.cls("%SYSTEM.Status").Error(5001, "pip failed: " + run.stderr[-500:])
    return iris.cls("%SYSTEM.Status").OK()
}

/// Downloads the contest CSV files listed in <var>sums</var> ("sha256  file" per line) at the
/// pinned commit into <var>dest</var>, retrying slow downloads, and checks every checksum.
ClassMethod FetchDataset(sums As %String, dest As %String) As %Status [ Language = python ]
{
    import hashlib, iris, os, time, urllib.request

    cls = iris.cls("TwelveDays.Setup.Package")
    base = f"https://raw.githubusercontent.com/{cls._GetParameter('KITREPO')}/{cls._GetParameter('KITSHA')}/dataset/"
    os.makedirs(dest, exist_ok=True)
    with open(sums, encoding="utf-8") as f:
        files = [line.split() for line in f if line.strip()]
    for digest, name in files:
        path = os.path.join(dest, name)
        if os.path.exists(path) and hashlib.sha256(open(path, "rb").read()).hexdigest() == digest:
            continue
        for attempt in range(1, 6):
            try:
                with urllib.request.urlopen(base + name, timeout=60) as resp:
                    data = resp.read()
                break
            except OSError as e:
                if attempt == 5:
                    return iris.cls("%SYSTEM.Status").Error(5001, f"could not download {name}: {e}")
                time.sleep(2 * attempt)
        if hashlib.sha256(data).hexdigest() != digest:
            return iris.cls("%SYSTEM.Status").Error(5001, f"{name} does not match its checksum")
        with open(path, "wb") as out:
            out.write(data)
    print(f"dataset: {len(files)} files verified at {cls._GetParameter('KITSHA')}")
    return iris.cls("%SYSTEM.Status").OK()
}

/// SCO's /csp/sc web application ships with IRIS BI turned off; the dashboard needs it on.
ClassMethod EnableAnalytics() As %Status
{
    new $namespace
    set $namespace = "%SYS"
    set p("DeepSeeEnabled") = 1
    return ##class(Security.Applications).Modify("/csp/sc", .p)
}

}
