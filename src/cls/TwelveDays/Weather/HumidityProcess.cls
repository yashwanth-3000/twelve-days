/// One refresh: get the forecast, store each hour, work out humidity per warehouse zone,
/// then raise, update or close SCO Issues for zones where stored lots are expected to get damp.
/// The packing plan is made again afterwards, since its stress test depends on which lots are
/// at risk, and so the plan and its decisions follow the latest data every hour.
Class TwelveDays.Weather.HumidityProcess Extends Ens.BusinessProcess
{

Property Operation As Ens.DataType.ConfigName [ InitialExpression = "TwelveDays.Weather.ForecastOperation" ];

Parameter SETTINGS = "Operation:Basic";

Method OnRequest(request As TwelveDays.Weather.RefreshRequest, Output response As Ens.Response) As %Status
{
    &sql(SELECT latitude, longitude INTO :lat, :lon FROM SC_Data.Location WHERE uid = :request.locationId)
    if SQLCODE '= 0 return $$$ERROR($$$GeneralError, "Unknown location "_request.locationId)

    set sc = $$$OK
    try {
        set fetch = ##class(TwelveDays.Weather.FetchRequest).%New()
        set fetch.locationId = request.locationId, fetch.latitude = lat, fetch.longitude = lon
        $$$ThrowOnError(..SendRequestSync(..Operation, fetch, .forecast))

        set stored = ##class(TwelveDays.Weather.Ingest).Store(request.locationId, forecast.source, forecast.forecast.Read(10000000))
        set from = ##class(TwelveDays.Weather.Ingest).ForecastFrom()
        set zones = ##class(TwelveDays.Humidity.Zones).Recompute(request.locationId, from)
        $$$ThrowOnError(##class(%DeepSee.Utils).%BuildCube("TwelveDaysZoneHumidity", 0, 0))
        set result = ##class(TwelveDays.Humidity.Zones).Evaluate(request.locationId, from)
        $$$LOGINFO("Stored "_stored_" weather hours, "_zones_" zone hours; issues: "_result)
    } catch ex {
        // No forecast this time (the weather service is down, no internet in live mode): the humidity
        // view keeps the last forecast, and the plan below still runs, so its decisions stay current.
        set sc = ex.AsStatus()
        $$$LOGERROR("Forecast refresh failed, planning without it: "_$system.Status.GetErrorText(sc))
    }

    // Plan again with the new forecast; waits for a re-plan asked for on the web page to finish.
    $$$LOGINFO("Packing plan: "_##class(TwelveDays.Plan.Packing).Replan(300))
    return sc
}

}
