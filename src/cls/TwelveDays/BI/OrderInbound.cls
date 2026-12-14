/// Which inbound (supply shipments and open purchase orders) each open store order waits for in the
/// plan, with the supplier: from a late supplier to the stores whose orders depend on it.
Class TwelveDays.BI.OrderInbound [ ClassType = view, CompileAfter = (TwelveDays.Data.PlanOrder), DdlAllowed, Owner = {_SYSTEM}, Not ProcedureBlock, SqlTableName = OrderInbound, ViewQuery = {
    SELECT o.salesOrderId AS SalesOrderId, o.customerId AS CustomerId, c.name AS Customer,
    CASE WHEN o.wantedByChristmas = 1 THEN 'Yes' ELSE 'No' END AS WantedByChristmas,
    'Supply shipment' AS InboundKind, s.uid AS InboundId, s.supplierId AS SupplierId, sup.name AS Supplier,
    CAST(s.estimatedTimeOfArrival AS DATE) AS Expected
    FROM TwelveDays_Data.PlanOrder o JOIN SC_Data.SupplyShipment s ON s.uid %INLIST $LISTFROMSTRING(o.dependsOn, ',')
    LEFT JOIN SC_Data.Customer c ON c.uid = o.customerId LEFT JOIN SC_Data.Supplier sup ON sup.uid = s.supplierId
    UNION ALL
    SELECT o.salesOrderId, o.customerId, c.name,
    CASE WHEN o.wantedByChristmas = 1 THEN 'Yes' ELSE 'No' END,
    'Purchase order', p.uid, p.supplierId, sup.name, p.requestedDeliveryDate
    FROM TwelveDays_Data.PlanOrder o JOIN SC_Data.PurchaseOrder p ON p.uid %INLIST $LISTFROMSTRING(o.dependsOn, ',')
    LEFT JOIN SC_Data.Customer c ON c.uid = o.customerId LEFT JOIN SC_Data.Supplier sup ON sup.uid = p.supplierId
} ]
{

}
