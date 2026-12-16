/// Sends a ship notice (UBL DespatchAdvice) to a store: writes it to the out folder as one XML file,
/// named after the notice, and marks the stored notice sent.
Class TwelveDays.UBL.StoreNoticeOperation Extends Ens.BusinessOperation
{

Parameter ADAPTER = "EnsLib.File.OutboundAdapter";

Parameter INVOCATION = "Queue";

Method Send(request As TwelveDays.UBL.Document, Output response As Ens.Response) As %Status
{
    set name = request.docId_"-"_request.messageId_".xml"
    $$$QuitOnError(..Adapter.PutStream(name, request.xml))
    set msg = ##class(TwelveDays.Data.UBLMessage).%OpenId(request.messageId)
    if $isobject(msg) {
        set msg.status = "sent", msg.channel = ##class(%File).NormalizeFilename(name, ..Adapter.FilePath)
        $$$QuitOnError(msg.%Save())
    }
    return $$$OK
}

XData MessageMap
{
<MapItems>
  <MapItem MessageType="TwelveDays.UBL.Document">
    <Method>Send</Method>
  </MapItem>
</MapItems>
}

}
