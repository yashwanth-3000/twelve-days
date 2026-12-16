/// Takes UBL documents into SCO's production when no file is involved: the ship notices the plan sends to
/// the stores (TwelveDays.UBL.Outbound), and the supplier notices posted to POST /api/twelvedays/v1/ubl.
/// Ship notices go on to the store notice operation; supplier notices to the operation that applies them to
/// SCO, and the service waits for its answer.
Class TwelveDays.UBL.DocumentService Extends Ens.BusinessService
{

Property StoreTarget As Ens.DataType.ConfigName [ InitialExpression = "TwelveDays.UBL.StoreNoticeOperation" ];

Property SupplierTarget As Ens.DataType.ConfigName [ InitialExpression = "TwelveDays.UBL.SupplierNoticeOperation" ];

Parameter SETTINGS = "StoreTarget:Basic:selector?context={Ens.ContextSearch/ProductionItems?targets=1&productionName=@productionId},SupplierTarget:Basic:selector?context={Ens.ContextSearch/ProductionItems?targets=1&productionName=@productionId}";

Method OnProcessInput(pInput As TwelveDays.UBL.Document, Output pOutput As TwelveDays.UBL.Result) As %Status
{
    if pInput.direction = "out" return ..SendRequestAsync(..StoreTarget, pInput)
    return ..SendRequestSync(..SupplierTarget, pInput, .pOutput)
}

}
