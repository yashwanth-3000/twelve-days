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
/// </ul>
Class TwelveDays.Util.Issues
{

/// <var>wanted</var> is a JSON object of uid → Issue fields, every uid starting with
/// <var>prefix</var>. <var>closeNote</var> is the reason given when an Issue is no longer wanted.
/// Returns a JSON summary of what changed.
ClassMethod Sync(prefix As %String, wanted As %String, closeNote As %String) As %String [ Language = python ]
{
    import iris, json

    sco = iris.cls("TwelveDays.Util.SCO")
    AUTO = "No longer needed:"
    wanted = json.loads(wanted)
    summary = {"raised": [], "updated": [], "reopened": [], "closed": [], "kept closed": []}

    def call(method, api, path, body):
        resp = json.loads(sco.CallJSON(method, api, path, json.dumps(body)))
        if int(resp["status"]) not in (200, 201):
            raise RuntimeError(f"SCO refused {method} {path}: {resp}")

    existing = {}
    for uid, status, note, desc, sev, urg in iris.sql.exec(
            "SELECT %EXACT(uid), status, resolutionNote, description, severity, urgency FROM SC_Data.Issue "
            "WHERE uid %STARTSWITH ?", prefix):
        existing[uid] = {"status": status, "auto": status == "closed" and (note or "").startswith(AUTO),
                         "fields": (desc, int(sev or 0), int(urg or 0))}

    for uid, issue in wanted.items():
        issue = {**issue, "description": issue["description"][:128]}
        e = existing.get(uid)
        if e is None:
            call("POST", "scdata", "/issues", {"uid": uid, "status": "open", **issue})
            summary["raised"].append(uid)
        elif e["status"] == "closed":
            if e["auto"]:
                call("PUT", "scdata", f"/issues/{uid}", {"uid": uid, "status": "open", **issue})
                summary["reopened"].append(uid)
            else:
                summary["kept closed"].append(uid)
        elif e["fields"] != (issue["description"], issue["severity"], issue["urgency"]):
            call("PUT", "scdata", f"/issues/{uid}", {"uid": uid, "status": e["status"], **issue})
            summary["updated"].append(uid)

    for uid, e in existing.items():
        if uid not in wanted and e["status"] != "closed":
            call("POST", "scbi", f"/closeissue/{uid}", {"comment": f"{AUTO} {closeNote}"})
            summary["closed"].append(uid)
    return json.dumps(summary)
}

}
