/// Which inbound (supply shipments and open purchase orders) each open store order waits for in the
/// plan, with the supplier: from a late supplier to the stores whose orders depend on it.
Class TwelveDays.BI.OrderInbound [ ClassType = view, CompileAfter = (TwelveDays.Data.PlanOrder), DdlAllowed, Owner = {_SYSTEM}, Not ProcedureBlock, SqlTableName = OrderInbound, ViewQuery = {
    SELECT %EXACT(o.salesOrderId) AS SalesOrderId, %EXACT(o.customerId) AS CustomerId, %EXACT(c.name) AS Customer,
    %EXACT(CASE WHEN o.wantedByChristmas = 1 THEN 'Yes' ELSE 'No' END) AS WantedByChristmas,
    %EXACT('Supply shipment') AS InboundKind, %EXACT(s.uid) AS InboundId, %EXACT(s.supplierId) AS SupplierId, %EXACT(sup.name) AS Supplier,
    CAST(s.estimatedTimeOfArrival AS DATE) AS Expected
    FROM TwelveDays_Data.PlanOrder o JOIN SC_Data.SupplyShipment s ON s.uid %INLIST $LISTFROMSTRING(o.dependsOn, ',')
    LEFT JOIN SC_Data.Customer c ON c.uid = o.customerId LEFT JOIN SC_Data.Supplier sup ON sup.uid = s.supplierId
    UNION ALL
    SELECT %EXACT(o.salesOrderId), %EXACT(o.customerId), %EXACT(c.name),
    %EXACT(CASE WHEN o.wantedByChristmas = 1 THEN 'Yes' ELSE 'No' END),
    %EXACT('Purchase order'), %EXACT(p.uid), %EXACT(p.supplierId), %EXACT(sup.name), CAST(p.requestedDeliveryDate AS DATE)
    FROM TwelveDays_Data.PlanOrder o JOIN SC_Data.PurchaseOrder p ON p.uid %INLIST $LISTFROMSTRING(o.dependsOn, ',')
    LEFT JOIN SC_Data.Customer c ON c.uid = o.customerId LEFT JOIN SC_Data.Supplier sup ON sup.uid = p.supplierId
} ]
{

}
