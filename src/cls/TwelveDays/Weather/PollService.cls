/// Wakes up on a schedule (CallInterval, default one hour) and asks for fresh weather for
/// every warehouse. Also used on demand by POST /api/twelvedays/v1/humidity/refresh.
Class TwelveDays.Weather.PollService Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

Property TargetConfigName As Ens.DataType.ConfigName [ InitialExpression = "TwelveDays.Weather.HumidityProcess" ];

Parameter SETTINGS = "TargetConfigName:Basic:selector?context={Ens.ContextSearch/ProductionItems?targets=1&productionName=@productionId}";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT uid FROM SC_Data.Location WHERE type = 'Warehouse'")
    while rs.%Next() {
        set req = ##class(TwelveDays.Weather.RefreshRequest).%New()
        set req.locationId = rs.uid
        $$$ThrowOnError(..SendRequestAsync(..TargetConfigName, req))
    }
    return $$$OK
}

}
