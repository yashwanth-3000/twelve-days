/// Watches the in folder for supplier ship notices (UBL DespatchAdvice, *.xml) and hands each one to the
/// operation that applies it to SCO, the same code as POST /api/twelvedays/v1/ubl. The adapter moves each
/// file it has read to the archive folder.
Class TwelveDays.UBL.FileService Extends Ens.BusinessService
{

Parameter ADAPTER = "EnsLib.File.InboundAdapter";

Property Target As Ens.DataType.ConfigName [ InitialExpression = "TwelveDays.UBL.SupplierNoticeOperation" ];

Parameter SETTINGS = "Target:Basic:selector?context={Ens.ContextSearch/ProductionItems?targets=1&productionName=@productionId}";

Method OnProcessInput(pInput As %Stream.Object, Output pOutput As %RegisteredObject) As %Status
{
    set doc = ##class(TwelveDays.UBL.Document).%New()
    set doc.direction = "in", doc.channel = ##class(%File).GetFilename(pInput.Attributes("Filename"))
    // The file is read as bytes; the operation decodes it as the XML declaration says.
    do doc.xml.CopyFrom(pInput)
    set sc = ..SendRequestSync(..Target, doc, .result)
    if $$$ISOK(sc) && $isobject($get(result)) {
        $$$LOGINFO(doc.channel_": "_result.status_". "_result.note)
    }
    return sc
}

}
