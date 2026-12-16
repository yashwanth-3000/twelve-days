/// Applies a supplier's ship notice (UBL DespatchAdvice) to SCO: creates or updates the supply shipment and
/// its lines, then plans again. See TwelveDays.UBL.Inbound.
Class TwelveDays.UBL.SupplierNoticeOperation Extends Ens.BusinessOperation
{

Parameter INVOCATION = "Queue";

Method Apply(request As TwelveDays.UBL.Document, Output response As TwelveDays.UBL.Result) As %Status
{
    set response = ##class(TwelveDays.UBL.Result).%New()
    set answer = {}.%FromJSON(##class(TwelveDays.UBL.Inbound).Receive(request.xml.Read(10000000), request.channel))
    set response.messageId = answer.id, response.status = answer.status, response.note = $extract(answer.note, 1, 1000)
    do response.json.Write(answer.%ToJSON())
    if answer.status = "rejected" { $$$LOGWARNING("Ship notice rejected: "_answer.note) }
    return $$$OK
}

XData MessageMap
{
<MapItems>
  <MapItem MessageType="TwelveDays.UBL.Document">
    <Method>Apply</Method>
  </MapItem>
</MapItems>
}

}
