/// Keeps a family of SCO Issues in step with what a job currently finds, so the job can run as
/// often as it likes without piling up or churning Issues.
///
/// <ul>
/// <li>An Issue that is wanted and does not exist is raised.</li>
/// <li>An open Issue is updated only when its description, severity or urgency changed, and keeps
/// whatever status someone gave it.</li>
/// <li>An Issue the job closed earlier comes back if it is wanted again; one a person closed stays
/// closed, because their decision wins.</li>
/// <li>An open Issue that is no longer wanted is closed with a note saying why.</li>
/// <li>Any call SCO refuses is an error, not a silent skip.</li>
/// <li>With a <var>process</var>, each Issue names it as its processName, and SCO's issue analysis
/// runs it whenever the Issue is raised, reopened or changed, or has not been analysed by it yet. An
/// optional "_inputs" fingerprint per Issue (never sent to SCO) has it analysed again whenever what the
/// analysis prices changes, even if the Issue's text does not.</li>
/// </ul>
Class TwelveDays.Util.Issues
{

/// <var>wanted</var> is a JSON object of uid → Issue fields, every uid starting with
/// <var>prefix</var>. When an Issue is no longer wanted it is closed with the note
/// "No longer needed: <var>closeNote</var>"; that start is how a later run tells its own closes from a person's.
/// Returns a JSON summary of what changed.
ClassMethod Sync(prefix As %String, wanted As %String, closeNote As %String, process As %String = "") As %String [ Language = python ]
{
    import iris, json

    tag = "No longer needed:"

    sco = iris.cls("TwelveDays.Util.SCO")
    wanted = json.loads(wanted)
    summary = {"raised": [], "updated": [], "reopened": [], "closed": [], "kept closed": [], "analysed": []}

    def call(method, api, path, body):
        resp = json.loads(sco.CallJSON(method, api, path, json.dumps(body)))
        if int(resp["status"]) not in (200, 201):
            raise RuntimeError(f"SCO refused {method} {path}: {resp}")

    # Runs still on their way; a run waiting in workflow counts only while the Issue waits too.
    RUNNING = ("created", "in progress", "running custom bp", "awaiting sam run", "running sam")
    existing = {}
    for uid, status, note, desc, sev, urg, proc, run in iris.sql.exec(
            "SELECT %EXACT(i.uid), i.status, i.resolutionNote, i.description, i.severity, i.urgency, i.processName, "
            "(SELECT TOP 1 a.status FROM SC_Core_Data_Internal.IssueAnalysis a WHERE a.issueId = i.ID "
            "AND a.processName = ? ORDER BY a.runSequence DESC) "
            "FROM SC_Data.Issue i WHERE i.uid %STARTSWITH ?", process, prefix):
        existing[uid] = {"status": status, "auto": status == "closed" and (note or "").startswith(tag),
                         "fields": (desc, int(sev or 0), int(urg or 0)), "process": proc or "", "run": run or ""}

    rerun = []
    # The fingerprint of what each Issue's last queued analysis priced (see "_inputs" below).
    priced = iris.gref("^TwelveDays.Issues")
    inputs = {}

    for uid, issue in wanted.items():
        inputs[uid] = issue.get("_inputs") or ""
        issue = {k: v for k, v in issue.items() if k not in ("uid", "status", "_inputs")}
        issue["description"] = issue["description"][:128]
        if process:
            issue["processName"] = process
        e = existing.get(uid)
        if e is None:
            call("POST", "scdata", "/issues", {"uid": uid, "status": "open", **issue})
            summary["raised"].append(uid)
            rerun.append(uid)
        elif e["status"] == "closed":
            if e["auto"]:
                call("PUT", "scdata", f"/issues/{uid}", {"uid": uid, "status": "open", **issue})
                summary["reopened"].append(uid)
                rerun.append(uid)
            else:
                summary["kept closed"].append(uid)
        elif e["status"] not in ("open", "workflow"):
            # An answer is being carried out (workflow action triggered, success or error): SCO's process
            # owns the Issue until it closes it, so it is left alone this time.
            pass
        elif e["fields"] != (issue["description"], issue["severity"], issue["urgency"]) or e["process"] != process:
            # Only the fields that describe it: a partial update never touches the status, so an answer
            # SCO's process carries out meanwhile (and the close that follows) is not undone.
            call("PATCH", "scdata", f"/issues/{uid}", issue)
            summary["updated"].append(uid)
            rerun.append(uid)
        elif process and inputs[uid] and priced["inputs", uid] != inputs[uid]:
            # Same text, other figures (an optional "_inputs" fingerprint of what the analysis prices
            # changed): the options are priced again, so they never show an older result.
            rerun.append(uid)
        elif process and e["status"] == "open" and e["run"] not in RUNNING:
            # Open with no run on its way (never analysed, reopened by hand or by the demo reset, or its
            # last run failed or still waits on a task nobody can answer): analyse it again. SCO cancels
            # the old run's task, and that run ends without touching the Issue.
            rerun.append(uid)

    # SCO's issue analysis (queued, so this returns at once): the process prices the options again
    # from the review just made. A rerun replaces a run still waiting for the buyer.
    # SCO refuses a new run while the Issue's last one is still finishing (for example the run that just
    # carried out a decision, or the one the previous sync queued seconds ago). That Issue is asked again in
    # the background once the run is done, so its options are never left priced on an older result.
    summary["analysis busy"] = []
    busy = []
    for uid in rerun if process else []:
        resp = json.loads(sco.CallJSON("POST", "scbi", f"/runissueanalysis/{uid}", json.dumps({"processName": process})))
        if inputs.get(uid):
            priced["inputs", uid] = inputs[uid]
        if int(resp["status"]) in (200, 201):
            summary["analysed"].append(uid)
        elif any(t in json.dumps(resp.get("body")) for t in ("still running", "already closed")):
            # Still finishing its last run, or answered and closed in the meantime.
            summary["analysis busy"].append(uid)
            if "still running" in json.dumps(resp.get("body")):
                busy.append(uid)
        else:
            raise RuntimeError(f"SCO refused POST /runissueanalysis/{uid}: {resp}")
    if busy:
        iris.cls("TwelveDays.Util.Issues").QueueRetry(json.dumps(busy), process)

    for uid, e in existing.items():
        if uid not in wanted and e["status"] != "closed":
            if e["status"] == "workflow":
                # Its analysis process waits for an answer: end that wait first (the process takes any
                # answer that is not one of the options as "replaced" and leaves the Issue alone).
                sco.CallJSON("POST", "scbi", f"/completeissueworkflow/{uid}",
                             json.dumps({"selectedOption": "Cancelled", "comment": f"{tag} {closeNote}"}))
            call("POST", "scbi", f"/closeissue/{uid}", {"comment": f"{tag} {closeNote}"})
            summary["closed"].append(uid)
    return json.dumps(summary)
}

/// Asks SCO again, in a background job, to analyse Issues whose analysis it refused because the last
/// run was still finishing.
ClassMethod QueueRetry(uids As %String, process As %String)
{
    job ..Retry(uids, process)
}

/// Every 3 seconds, for up to 4 minutes, asks SCO to analyse each Issue in <var>uids</var> again. An
/// Issue drops out once SCO takes the run, once it is closed, or once a newer run than the one that
/// was finishing has started (someone else already asked).
ClassMethod Retry(uids As %String, process As %String) [ Language = python ]
{
    import iris, json, time

    sco = iris.cls("TwelveDays.Util.SCO")

    def latest(uid):
        for (aid,) in iris.sql.exec(
                "SELECT TOP 1 a.ID FROM SC_Core_Data_Internal.IssueAnalysis a, SC_Data.Issue i "
                "WHERE a.issueId = i.ID AND i.uid = ? AND a.processName = ? ORDER BY a.runSequence DESC", uid, process):
            return aid
        return None

    pending = {uid: latest(uid) for uid in json.loads(uids)}
    for _ in range(80):
        time.sleep(3)
        for uid, seen in list(pending.items()):
            if latest(uid) != seen:
                del pending[uid]
                continue
            resp = json.loads(sco.CallJSON("POST", "scbi", f"/runissueanalysis/{uid}", json.dumps({"processName": process})))
            if int(resp["status"]) in (200, 201) or "still running" not in json.dumps(resp.get("body")):
                del pending[uid]
        if not pending:
            return
    iris.cls("%SYS.System").WriteToConsoleLog(f"TwelveDays: SCO did not take a new analysis of {', '.join(pending)}")
}

}
