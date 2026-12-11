/// Stores a received Open-Meteo forecast as TwelveDays.Data.WeatherHour rows.
Class TwelveDays.Weather.Ingest
{

/// Returns the number of hours stored. A newer forecast for the same hour replaces the old one.
/// Values the source leaves out are left empty (a Python None must never be bound to SQL: it is
/// not stored as NULL).
ClassMethod Store(locationId As %String, source As %String, json As %String) As %Integer [ Language = python ]
{
    import iris, json as j

    hourly = j.loads(json)["hourly"]
    now = iris.cls("TwelveDays.Weather.Ingest").LocalNow()
    fields = {"tempC": "temperature_2m", "dewPointC": "dew_point_2m",
              "outdoorHumidity": "relative_humidity_2m", "precipitationMm": "precipitation"}

    def value(name, i):
        series = hourly.get(name) or []
        return series[i] if i < len(series) else None

    count = 0
    for i, t in enumerate(hourly.get("time") or []):
        hour = t.replace("T", " ") + ":00"
        values = {col: value(name, i) for col, name in fields.items()}
        if values["dewPointC"] is None:
            continue                       # nothing to work with for this hour
        values = {k: v for k, v in values.items() if v is not None}
        values.update(source=source, receivedAt=now)
        existing = list(iris.sql.exec(
            "SELECT ID FROM TwelveDays_Data.WeatherHour WHERE locationId = ? AND forecastHour = ?", locationId, hour))
        if existing:
            # Clear every value first, so a field missing from the new forecast does not keep an old value.
            iris.sql.exec("UPDATE TwelveDays_Data.WeatherHour SET tempC = NULL, outdoorHumidity = NULL, "
                          "precipitationMm = NULL WHERE ID = ?", existing[0][0])
            iris.sql.exec(f"UPDATE TwelveDays_Data.WeatherHour SET {', '.join(k + ' = ?' for k in values)} WHERE ID = ?",
                          *values.values(), existing[0][0])
        else:
            values.update(locationId=locationId, forecastHour=hour)
            iris.sql.exec(f"INSERT INTO TwelveDays_Data.WeatherHour ({', '.join(values)}) "
                          f"VALUES ({', '.join('?' * len(values))})", *values.values())
        count += 1
    return count
}

/// "live" when WEATHER_MODE=live, otherwise "replay" (the recorded storm week).
ClassMethod Mode() As %String [ Language = python ]
{
    import os
    return "live" if os.environ.get("WEATHER_MODE", "").strip().lower() == "live" else "replay"
}

/// Current time at the warehouse. The forecast is requested in America/New_York time, while the
/// container clock runs on UTC, so the two must not be mixed.
ClassMethod LocalNow() As %String [ Language = python ]
{
    from datetime import datetime
    from zoneinfo import ZoneInfo
    return datetime.now(ZoneInfo("America/New_York")).strftime("%Y-%m-%d %H:%M:%S")
}

/// The hour the forecast window starts from. With the replay weather (the default) this is
/// 06:00 on the snapshot day, so the demo always shows the same week; with live weather it is the
/// current hour at the warehouse.
ClassMethod ForecastFrom() As %String
{
    if ..Mode() = "live" return $extract(..LocalNow(), 1, 13)_":00"
    return "2026-12-11 06:00"
}

}
