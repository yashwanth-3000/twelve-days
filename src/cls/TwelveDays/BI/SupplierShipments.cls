/// Every supply shipment with its supplier and whether it came on time: arrived on or before the
/// requested day (by day, as in the SupplierOnTimeDelivery KPI). The dataset leaves shipment line
/// values empty, so value is units times the part's cost. For a BI tool such as Tableau.
Class TwelveDays.BI.SupplierShipments [ ClassType = view, DdlAllowed, Owner = {_SYSTEM}, Not ProcedureBlock, SqlTableName = SupplierShipments, ViewQuery = {
    SELECT %EXACT(s.uid) AS ShipmentId, %EXACT(s.supplierId) AS SupplierId, %EXACT(sup.name) AS Supplier, %EXACT(s.status) AS Status,
    CAST(s.requestedTimeOfArrival AS DATE) AS RequestedDay,
    CAST(s.estimatedTimeOfArrival AS DATE) AS EstimatedDay,
    CAST(s.actualTimeOfArrival AS DATE) AS ArrivedDay,
    %EXACT(CASE WHEN s.actualTimeOfArrival IS NULL THEN 'In transit'
    WHEN CAST(s.actualTimeOfArrival AS DATE) <= CAST(s.requestedTimeOfArrival AS DATE) THEN 'On time'
    ELSE 'Late' END) AS Outcome,
    CASE WHEN s.actualTimeOfArrival IS NULL THEN NULL
    WHEN CAST(s.actualTimeOfArrival AS DATE) <= CAST(s.requestedTimeOfArrival AS DATE) THEN 0
    ELSE DATEDIFF('dd', CAST(s.requestedTimeOfArrival AS DATE), CAST(s.actualTimeOfArrival AS DATE)) END AS DaysLate,
    (SELECT SUM(l.quantityShipped) FROM SC_Data.SupplyShipmentLine l WHERE l.supplyShipmentId = s.uid) AS Units,
    (SELECT SUM(l.quantityShipped * p.standardCost) FROM SC_Data.SupplyShipmentLine l JOIN SC_Data.Product p ON p.uid = l.productId
    WHERE l.supplyShipmentId = s.uid) AS ShipmentValue
    FROM SC_Data.SupplyShipment s LEFT JOIN SC_Data.Supplier sup ON sup.uid = s.supplierId
} ]
{

}
