/// Every inventory lot with its part, zone and expiry, and the last day it can still ship under the
/// 21-day rule (it ships on day D only if it expires after D + 21 days).
Class TwelveDays.BI.Lots [ ClassType = view, CompileAfter = (TwelveDays.Data.LotZone), DdlAllowed, Owner = {_SYSTEM}, Not ProcedureBlock, SqlTableName = Lots, ViewQuery = {
    SELECT %EXACT(i.uid) AS LotUid, %EXACT(i.lotNumber) AS LotNumber, %EXACT(i.productId) AS PartId, %EXACT(p.name) AS Part,
    %EXACT(z.zone) AS Zone, i.quantity AS Quantity, i.inventoryValue AS Value,
    CAST(i.expirationDate AS DATE) AS Expires,
    CAST(DATEADD('dd', -22, CAST(i.expirationDate AS DATE)) AS DATE) AS LastShipDay
    FROM SC_Data.ProductInventory i LEFT JOIN SC_Data.Product p ON p.uid = i.productId
    LEFT JOIN TwelveDays_Data.LotZone z ON z.lotUid = i.uid
} ]
{

}
