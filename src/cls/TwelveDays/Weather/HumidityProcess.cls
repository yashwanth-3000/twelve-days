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

    set fetch = ##class(TwelveDays.Weather.FetchRequest).%New()
    set fetch.locationId = request.locationId, fetch.latitude = lat, fetch.longitude = lon
    $$$ThrowOnError(..SendRequestSync(..Operation, fetch, .forecast))

    set stored = ##class(TwelveDays.Weather.Ingest).Store(request.locationId, forecast.source, forecast.forecast.Read(10000000))
    set from = ##class(TwelveDays.Weather.Ingest).ForecastFrom()
    set zones = ##class(TwelveDays.Humidity.Zones).Recompute(request.locationId, from)
    $$$ThrowOnError(##class(%DeepSee.Utils).%BuildCube("TwelveDaysZoneHumidity", 0, 0))
    set result = ##class(TwelveDays.Humidity.Zones).Evaluate(request.locationId, from)
    $$$LOGINFO("Stored "_stored_" weather hours, "_zones_" zone hours; issues: "_result)

    set plan = ##class(TwelveDays.Plan.Packing).Run()
    $$$ThrowOnError(##class(%DeepSee.Utils).%BuildCube("TwelveDaysPlan", 0, 0))
    $$$LOGINFO("Packing plan: "_plan_"; decisions: "_##class(TwelveDays.Plan.Decisions).Raise())
    return $$$OK
}

}
