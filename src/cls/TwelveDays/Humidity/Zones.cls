/// Turns the outside weather into expected humidity inside each warehouse zone, and raises,
/// updates or closes an SCO Issue for every zone where stored lots are expected to get damp.
///
/// Why dew point and not outside humidity: winter air in Harrisburg is above 85% relative
/// humidity on most days, but cold air holds little water. What matters is how much water the
/// air carries (its dew point) compared with the temperature it reaches inside each zone.
/// Air that leaks into a 9 C dock and holds the same water vapour reaches a higher relative
/// humidity than it had outside on a cold day, and a lower one than outside on a warm one.
Class TwelveDays.Humidity.Zones
{

/// Hours a zone must stay above a lot's limit before it counts as a real risk.
Parameter MINHOURS = 3;

/// How far ahead to look, in hours.
Parameter HORIZON = 96;

/// Relative humidity (%) of air with dew point <var>dewPointC</var> once it is at <var>tempC</var>.
/// Magnus formula, as used by the WMO; accurate to well under 1% in this range.
ClassMethod RelativeHumidity(dewPointC As %Numeric, tempC As %Numeric) As %Integer [ Language = python ]
{
    import math
    es = lambda t: 6.112 * math.exp(17.62 * t / (243.12 + t))
    return int(round(min(100.0, 100.0 * es(float(dewPointC)) / es(float(tempC)))))
}

/// Rebuilds TwelveDays.Data.ZoneHumidity for one location from its weather hours, for the
/// forecast window that starts at <var>fromHour</var> plus the MINHOURS hours before it (so a damp
/// stretch that is already under way still counts). Older weather is not included, so the cube
/// and KPIs describe the same window as the API.
ClassMethod Recompute(locationId As %String, fromHour As %String) As %Integer [ Language = python ]
{
    import iris
    from datetime import datetime, timedelta

    cls = iris.cls("TwelveDays.Humidity.Zones")
    start = datetime.fromisoformat(fromHour[:16])
    first = start - timedelta(hours=int(cls._GetParameter("MINHOURS")))
    end = start + timedelta(hours=int(cls._GetParameter("HORIZON")))

    zones = list(iris.sql.exec(
        "SELECT zone, winterTempC FROM TwelveDays_Data.Zone WHERE locationId = ?", locationId))
    # Humidity limit of every non-empty lot, per zone. A lot already expired on the snapshot day cannot be
    # shipped whatever the weather, so it is not counted as at risk.
    as_of = iris.cls("TwelveDays.Util.Dates")._GetParameter("ASOF")
    limits = {}
    for zone, limit in iris.sql.exec(
            "SELECT z.zone, h.maxHumidity FROM TwelveDays_Data.LotZone z "
            "JOIN SC_Data.ProductInventory i ON i.uid = z.lotUid "
            "JOIN TwelveDays_Data.HumidityLimit h ON h.productId = z.productId "
            "WHERE i.quantity > 0 AND i.expirationDate >= ?", as_of):
        limits.setdefault(zone, []).append(int(limit))

    hours = list(iris.sql.exec(
        "SELECT forecastHour, dewPointC FROM TwelveDays_Data.WeatherHour "
        "WHERE locationId = ? AND forecastHour >= ? AND forecastHour < ? ORDER BY forecastHour",
        locationId, first.strftime("%Y-%m-%d %H:%M:%S"), end.strftime("%Y-%m-%d %H:%M:%S")))
    if next(iter(iris.sql.exec("SELECT COUNT(*) FROM TwelveDays_Data.ZoneHumidity WHERE locationId = ?", locationId)))[0]:
        iris.sql.exec("DELETE FROM TwelveDays_Data.ZoneHumidity WHERE locationId = ?", locationId)
    rh_of = iris.cls("TwelveDays.Humidity.Zones").RelativeHumidity
    rows = 0
    for zone, temp in zones:
        for hour, dew in hours:
            if dew is None:
                continue
            rh = rh_of(dew, temp)
            if zone == "CLIMATE":
                rh = min(rh, 50)          # the dehumidifier holds the climate room at 50% or below
            at_risk = sum(1 for lim in limits.get(zone, []) if rh > lim)
            iris.sql.exec("INSERT INTO TwelveDays_Data.ZoneHumidity (zone, locationId, forecastHour, humidity, lotsAtRisk) "
                          "VALUES (?, ?, ?, ?, ?)", zone, locationId, hour, rh, at_risk)
            rows += 1
    return rows
}

/// Finds, for each zone, the first stretch of at least MINHOURS hours where some stored lot is
/// above its humidity limit, and that is under way or starts within the next HORIZON hours. Keeps
/// one open SCO Issue per zone for it:
/// <ul>
/// <li>an Issue already open for the zone is updated (only when its text, severity or urgency
/// changed), so a stretch that moves past midnight or shifts in a new forecast keeps its Issue;</li>
/// <li>otherwise an Issue HUMIDITY-zone-yyyymmdd is raised for the day the stretch starts. If that
/// Issue was closed earlier by this process it is reopened; if a person closed it, it stays closed;</li>
/// <li>open Issues of zones no longer at risk are closed with a note saying why.</li>
/// </ul>
/// Returns a JSON summary of what was raised, updated, reopened and closed.
ClassMethod Evaluate(locationId As %String, fromHour As %String) As %String [ Language = python ]
{
    import iris, json
    from datetime import datetime, timedelta

    cls = iris.cls("TwelveDays.Humidity.Zones")
    sco = iris.cls("TwelveDays.Util.SCO")
    start = datetime.fromisoformat(fromHour[:16])
    min_hours = int(cls._GetParameter("MINHOURS"))
    first_hour = start - timedelta(hours=min_hours)
    end = start + timedelta(hours=int(cls._GetParameter("HORIZON")))
    AUTO_CLOSE_NOTE = "No longer forecast:"
    summary = {"raised": [], "updated": [], "reopened": [], "closed": [], "kept closed": [], "zones": {}}

    def call(method, api, path, body):
        resp = json.loads(sco.CallJSON(method, api, path, json.dumps(body)))
        if int(resp["status"]) not in (200, 201):
            raise RuntimeError(f"SCO refused {method} {path}: {resp}")

    # Humidity Issues raised earlier for this location, by zone.
    existing = {}
    for uid, status, note, desc, sev, urg in iris.sql.exec(
            "SELECT %EXACT(uid), status, resolutionNote, description, severity, urgency FROM SC_Data.Issue "
            "WHERE uid %STARTSWITH 'HUMIDITY-' AND impactedObjectId = ?", locationId):
        existing[uid] = {"status": status, "auto": status == "closed" and (note or "").startswith(AUTO_CLOSE_NOTE),
                         "description": desc, "severity": int(sev or 0), "urgency": int(urg or 0)}

    names = dict(iris.sql.exec("SELECT zone, name FROM TwelveDays_Data.Zone WHERE locationId = ?", locationId))
    damp_lots = {z["zone"]: len(z["lotsAtRisk"])
                 for z in json.loads(iris.cls("TwelveDays.Humidity.Report").Build(locationId))["zones"]}
    kept = set()
    for zone in names:
        rows = list(iris.sql.exec(
            "SELECT forecastHour, humidity, lotsAtRisk FROM TwelveDays_Data.ZoneHumidity "
            "WHERE zone = ? AND locationId = ? AND forecastHour >= ? AND forecastHour < ? ORDER BY forecastHour",
            zone, locationId, first_hour.strftime("%Y-%m-%d %H:%M:%S"), end.strftime("%Y-%m-%d %H:%M:%S")))
        run, best = [], None
        for hour, rh, risk in rows + [(None, 0, 0)]:
            if risk and risk > 0:
                run.append((str(hour)[:16], int(rh), int(risk)))
                continue
            # A stretch counts if it is long enough and has not ended before the window starts.
            if len(run) >= min_hours and datetime.fromisoformat(run[-1][0]) >= start:
                best = run
                break
            run = []
        window = [r for r in rows if str(r[0])[:16] >= start.strftime("%Y-%m-%d %H:%M")]
        summary["zones"][zone] = {"peakHumidity": max((int(r[1]) for r in window), default=None),
                                  "atRisk": best is not None}
        if not best:
            continue

        first, last = best[0][0], best[-1][0]
        top = max(r[1] for r in best)
        # The lots the Humidity view lists: above their own limit for MINHOURS hours in a row.
        lots = damp_lots.get(zone, 0)
        when = (datetime.fromisoformat(first).strftime("%a %d %b %H:%M") + "-"
                + datetime.fromisoformat(last).strftime("%a %H:%M"))
        hours_away = max(0.0, (datetime.fromisoformat(first) - start).total_seconds() / 3600)
        issue = {
            "description": f"{names[zone]}: humidity up to {top}% {when}; {lots} lots above their limit"[:128],
            "triggerType": "externalEvent",
            "impactedObjectType": "Location",
            "impactedObjectId": locationId,
            "severity": 1 if top >= 90 else 2 if top >= 75 else 3,
            "urgency": 1 if hours_away < 24 else 2 if hours_away < 48 else 3,
        }
        open_now = [u for u, e in existing.items() if u.startswith(f"HUMIDITY-{zone}-") and e["status"] != "closed"]
        if open_now:
            uid = sorted(open_now)[0]
            e = existing[uid]
            if (e["description"], e["severity"], e["urgency"]) != (issue["description"], issue["severity"], issue["urgency"]):
                call("PUT", "scdata", f"/issues/{uid}", {"uid": uid, "status": e["status"], **issue})
                summary["updated"].append(uid)
            kept.add(uid)
            continue
        uid = f"HUMIDITY-{zone}-{first[:10].replace('-', '')}"
        if uid not in existing:
            call("POST", "scdata", "/issues", {"uid": uid, "status": "open", **issue})
            summary["raised"].append(uid)
        elif existing[uid]["auto"]:
            call("PUT", "scdata", f"/issues/{uid}", {"uid": uid, "status": "open", **issue})
            summary["reopened"].append(uid)
        else:
            summary["kept closed"].append(uid)     # a person closed it: their decision wins
        kept.add(uid)

    for uid, e in existing.items():
        if uid not in kept and e["status"] != "closed":
            call("POST", "scbi", f"/closeissue/{uid}",
                 {"comment": AUTO_CLOSE_NOTE + " the latest weather keeps this zone below its limits."})
            summary["closed"].append(uid)
    return json.dumps(summary)
}

}
