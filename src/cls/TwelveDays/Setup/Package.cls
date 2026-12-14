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
/// <var>loadData</var> 0 keeps SC data that is already loaded (for example a second install).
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
        $$$ThrowOnError(##class(TwelveDays.Setup.Installer).Run(root, loadData, "file://"_root_"weather-replay/"))
        write !, "Twelve Days: ready at /twelvedays/index.html", !
    } catch ex {
        set sc = ex.AsStatus()
        write !, "Twelve Days setup failed: ", $system.Status.GetErrorText(sc), !
    }
    close log
    set ^TwelveDays.Setup("install", "status") = sc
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
