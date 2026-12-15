/// Forecast humidity hour by hour in each warehouse zone, with the lots above their own limit.
Class TwelveDays.BI.ZoneHumidity [ ClassType = view, CompileAfter = (TwelveDays.Data.ZoneHumidity,TwelveDays.Data.Zone), DdlAllowed, Owner = {_SYSTEM}, Not ProcedureBlock, SqlTableName = ZoneHumidity, ViewQuery = {
    SELECT %EXACT(h.zone) AS Zone, %EXACT(z.name) AS ZoneName, h.forecastHour AS ForecastHour, h.humidity AS Humidity,
    h.lotsAtRisk AS LotsAtRisk
    FROM TwelveDays_Data.ZoneHumidity h LEFT JOIN TwelveDays_Data.Zone z ON z.zone = h.zone
} ]
{

}
