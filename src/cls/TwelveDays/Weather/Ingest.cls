/// Stores a received Open-Meteo forecast as TwelveDays.Data.WeatherHour rows.
Class TwelveDays.Weather.Ingest
{

/// Returns the number of hours stored. A newer forecast for the same hour replaces the old one.
ClassMethod Store(locationId As %String, source As %String, json As %String) As %Integer [ Language = python ]
{
    import iris, json as j
    from datetime import datetime

    hourly = j.loads(json)["hourly"]
    now = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    count = 0
    for i, t in enumerate(hourly["time"]):
        hour = t.replace("T", " ") + ":00"
        values = (hourly.get("temperature_2m", [None])[i], hourly.get("dew_point_2m", [None])[i],
                  hourly.get("relative_humidity_2m", [None])[i], hourly.get("precipitation", [None])[i])
        if values[1] is None:
            continue
        existing = list(iris.sql.exec(
            "SELECT ID FROM TwelveDays_Data.WeatherHour WHERE locationId = ? AND forecastHour = ?", locationId, hour))
        if existing:
            iris.sql.exec("UPDATE TwelveDays_Data.WeatherHour SET tempC = ?, dewPointC = ?, outdoorHumidity = ?, "
                          "precipitationMm = ?, source = ?, receivedAt = ? WHERE ID = ?",
                          *values, source, now, existing[0][0])
        else:
            iris.sql.exec("INSERT INTO TwelveDays_Data.WeatherHour (locationId, forecastHour, tempC, dewPointC, "
                          "outdoorHumidity, precipitationMm, source, receivedAt) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                          locationId, hour, *values, source, now)
        count += 1
    return count
}

/// The hour the forecast window starts from. With the replay weather (the default) this is
/// 06:00 on the snapshot day, so the demo always shows the same week; with live weather
/// (WEATHER_MODE=live) it is the current hour.
ClassMethod ForecastFrom() As %String [ Language = python ]
{
    import os
    from datetime import datetime
    if os.environ.get("WEATHER_MODE", "replay") == "live":
        return datetime.now().strftime("%Y-%m-%d %H:00")
    return "2026-12-11 06:00"
}

}
