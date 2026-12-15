/// Builds the humidity picture for one warehouse: per zone, the expected humidity over the
/// forecast window, when it goes above the limits of the lots stored there, which lots, and the
/// SCO Issue raised for it.
Class TwelveDays.Humidity.Report
{

ClassMethod Build(locationId As %String = "LOC-WARE-001") As %String [ Language = python ]
{
    import iris, json
    from datetime import datetime, timedelta

    zones_cls = iris.cls("TwelveDays.Humidity.Zones")
    start = datetime.fromisoformat(iris.cls("TwelveDays.Weather.Ingest").ForecastFrom())
    end = start + timedelta(hours=int(zones_cls._GetParameter("HORIZON")))
    s, e = start.strftime("%Y-%m-%d %H:%M:%S"), end.strftime("%Y-%m-%d %H:%M:%S")

    source = next(iter(iris.sql.exec(
        "SELECT TOP 1 source, receivedAt FROM TwelveDays_Data.WeatherHour WHERE locationId = ? ORDER BY receivedAt DESC",
        locationId)), (None, None))
    num = lambda v, kind=float: kind(float(v)) if v is not None else None
    outdoor = [{"hour": str(h)[:16], "tempC": num(t), "dewPointC": num(d), "humidity": num(rh, int)}
               for h, t, d, rh in iris.sql.exec(
                   "SELECT forecastHour, tempC, dewPointC, outdoorHumidity FROM TwelveDays_Data.WeatherHour "
                   "WHERE locationId = ? AND forecastHour >= ? AND forecastHour < ? ORDER BY forecastHour",
                   locationId, s, e)]

    issues = {uid: {"uid": uid, "status": st, "severity": sev, "urgency": urg, "description": desc}
              for uid, st, sev, urg, desc in iris.sql.exec(
                  "SELECT uid, status, severity, urgency, description FROM SC_Data.Issue "
                  "WHERE uid %STARTSWITH 'HUMIDITY-' AND impactedObjectId = ?", locationId)}

    min_hours = int(zones_cls._GetParameter("MINHOURS"))
    zones = []
    for zone, name, temp, desc in iris.sql.exec(
            "SELECT zone, name, winterTempC, description FROM TwelveDays_Data.Zone WHERE locationId = ? ORDER BY winterTempC",
            locationId):
        hours = [(str(h)[:16], int(rh), int(n)) for h, rh, n in iris.sql.exec(
            "SELECT forecastHour, humidity, lotsAtRisk FROM TwelveDays_Data.ZoneHumidity "
            "WHERE zone = ? AND forecastHour >= ? AND forecastHour < ? ORDER BY forecastHour", zone, s, e)]
        peak = max(hours, key=lambda x: x[1]) if hours else None
        risky = [h for h in hours if h[2] > 0]

        def damp_from(limit):
            """First hour of the first stretch of at least MINHOURS hours above limit, or None."""
            run = []
            for h, rh, _ in hours:
                run = run + [h] if rh > limit else []
                if len(run) >= min_hours:
                    return run[0]
            return None

        lots = []
        for lot, product, pname, qty, expires, limit, effect in iris.sql.exec(
                "SELECT i.lotNumber, i.productId, p.name, i.quantity, i.expirationDate, h.maxHumidity, h.effect "
                "FROM TwelveDays_Data.LotZone z JOIN SC_Data.ProductInventory i ON i.uid = z.lotUid "
                "JOIN SC_Data.Product p ON p.uid = i.productId "
                "JOIN TwelveDays_Data.HumidityLimit h ON h.productId = i.productId "
                "WHERE z.zone = ? AND i.quantity > 0 AND i.expirationDate >= ? ORDER BY h.maxHumidity, i.expirationDate",
                zone, iris.cls("TwelveDays.Util.Dates")._GetParameter("ASOF")):
            first = damp_from(limit)
            if first:
                lots.append({"lotNumber": lot, "productId": product, "name": pname,
                             "quantity": int(float(qty)), "expires": str(expires)[:10],
                             "maxHumidity": int(limit), "effect": effect, "aboveLimitFrom": first})
        issue = next((v for k, v in issues.items() if k.startswith(f"HUMIDITY-{zone}-")
                      and v["status"] != "closed"), None)
        zones.append({
            "zone": zone, "name": name, "winterTempC": float(temp), "description": desc,
            "peakHumidity": peak[1] if peak else None, "peakAt": peak[0] if peak else None,
            "hoursAtRisk": len(risky),
            "riskFrom": risky[0][0] if risky else None, "riskTo": risky[-1][0] if risky else None,
            "lotsAtRisk": lots, "issue": issue,
            "hourly": [{"hour": h, "humidity": rh} for h, rh, _ in hours],
        })

    return json.dumps({
        "locationId": locationId, "from": start.strftime("%Y-%m-%d %H:%M"), "to": end.strftime("%Y-%m-%d %H:%M"),
        "source": source[0], "receivedAt": str(source[1])[:19] if source[1] else None,
        "rule": f"A zone is at risk when a stored lot is above its humidity limit for at least "
                f"{zones_cls._GetParameter('MINHOURS')} hours in a row",
        "outdoor": outdoor, "zones": zones,
    })
}

}
