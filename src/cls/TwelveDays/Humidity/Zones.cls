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

/// Rebuilds TwelveDays.Data.ZoneHumidity for one location from its weather hours.
ClassMethod Recompute(locationId As %String) As %Integer [ Language = python ]
{
    import iris

    zones = list(iris.sql.exec(
        "SELECT zone, winterTempC FROM TwelveDays_Data.Zone WHERE locationId = ?", locationId))
    # Humidity limit of every non-empty lot, per zone.
    limits = {}
    for zone, limit in iris.sql.exec(
            "SELECT z.zone, h.maxHumidity FROM TwelveDays_Data.LotZone z "
            "JOIN SC_Data.ProductInventory i ON i.uid = z.lotUid "
            "JOIN TwelveDays_Data.HumidityLimit h ON h.productId = z.productId "
            "WHERE i.quantity > 0"):
        limits.setdefault(zone, []).append(int(limit))

    hours = list(iris.sql.exec(
        "SELECT forecastHour, dewPointC FROM TwelveDays_Data.WeatherHour WHERE locationId = ? ORDER BY forecastHour",
        locationId))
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

/// Finds, for each zone, the first stretch of at least MINHOURS hours in the next HORIZON hours
/// where some stored lot is above its humidity limit, and keeps one open SCO Issue per such
/// stretch. Issues for stretches that are no longer forecast are closed, and reopened if the
/// risk comes back. Returns a JSON summary of what was raised, updated, reopened and closed.
ClassMethod Evaluate(locationId As %String, fromHour As %String) As %String [ Language = python ]
{
    import iris, json
    from datetime import datetime, timedelta

    cls = iris.cls("TwelveDays.Humidity.Zones")
    sco = iris.cls("TwelveDays.Util.SCO")
    start = datetime.fromisoformat(fromHour[:16])
    end = start + timedelta(hours=int(cls._GetParameter("HORIZON")))
    min_hours = int(cls._GetParameter("MINHOURS"))
    AUTO_CLOSE_NOTE = "No longer forecast:"
    summary = {"raised": [], "updated": [], "reopened": [], "closed": [], "zones": {}}

    names = dict(iris.sql.exec("SELECT zone, name FROM TwelveDays_Data.Zone WHERE locationId = ?", locationId))
    wanted = {}
    for zone in names:
        rows = list(iris.sql.exec(
            "SELECT forecastHour, humidity, lotsAtRisk FROM TwelveDays_Data.ZoneHumidity "
            "WHERE zone = ? AND locationId = ? AND forecastHour >= ? AND forecastHour < ? ORDER BY forecastHour",
            zone, locationId, start.strftime("%Y-%m-%d %H:%M:%S"), end.strftime("%Y-%m-%d %H:%M:%S")))
        run, best = [], None
        for hour, rh, risk in rows + [(None, 0, 0)]:
            if risk and risk > 0:
                run.append((str(hour), int(rh), int(risk)))
                continue
            if len(run) >= min_hours:
                best = run
                break
            run = []
        peak = max((r[1] for r in rows), default=None)
        summary["zones"][zone] = {"peakHumidity": peak, "atRisk": best is not None}
        if best:
            first, last = best[0][0], best[-1][0]
            uid = f"HUMIDITY-{zone}-{first[:10].replace('-', '')}"
            top = max(r[1] for r in best)
            lots = max(r[2] for r in best)
            when = (datetime.fromisoformat(first[:16]).strftime("%a %d %b %H:%M") + "-"
                    + datetime.fromisoformat(last[:16]).strftime("%a %H:%M"))
            hours_away = (datetime.fromisoformat(first[:16]) - start).total_seconds() / 3600
            wanted[uid] = {
                "uid": uid,
                "description": f"{names[zone]}: humidity up to {top}% {when}; {lots} lots above their limit"[:128],
                "triggerType": "externalEvent",
                "impactedObjectType": "Location",
                "impactedObjectId": locationId,
                "status": "open",
                "severity": 1 if top >= 90 else 2 if top >= 75 else 3,
                "urgency": 1 if hours_away < 24 else 2 if hours_away < 48 else 3,
            }

    # Open humidity issues we raised earlier for this location.
    # A closed issue is reopened only if this process closed it (forecast improved, then worsened
    # again). One closed by a person stays closed: their decision wins.
    existing, auto_closed = {}, set()
    for uid, status, note in iris.sql.exec(
            "SELECT uid, status, resolutionNote FROM SC_Data.Issue "
            "WHERE uid %STARTSWITH 'HUMIDITY-' AND impactedObjectId = ?", locationId):
        existing[uid] = status
        if status == "closed" and (note or "").startswith(AUTO_CLOSE_NOTE):
            auto_closed.add(uid)

    for uid, issue in wanted.items():
        if uid not in existing:
            resp = json.loads(sco.CallJSON("POST", "scdata", "/issues", json.dumps(issue)))
            if int(resp["status"]) not in (200, 201):
                raise RuntimeError(f"SCO refused issue {uid}: {resp}")
            summary["raised"].append(uid)
        elif existing[uid] != "closed" or uid in auto_closed:
            resp = json.loads(sco.CallJSON("PUT", "scdata", f"/issues/{uid}", json.dumps(issue)))
            if int(resp["status"]) not in (200, 201):
                raise RuntimeError(f"SCO refused update of {uid}: {resp}")
            summary["reopened" if existing[uid] == "closed" else "updated"].append(uid)

    for uid, status in existing.items():
        if uid not in wanted and status != "closed":
            body = json.dumps({"comment": AUTO_CLOSE_NOTE + " the latest weather keeps this zone below its limits."})
            resp = json.loads(sco.CallJSON("POST", "scbi", f"/closeissue/{uid}", body))
            if int(resp["status"]) == 200:
                summary["closed"].append(uid)
    return json.dumps(summary)
}

}
