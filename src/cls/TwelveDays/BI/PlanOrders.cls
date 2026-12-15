/// Every open store order in the packing plan: when it is packed and reaches the shelf as the
/// orders stand and with today's decisions, and its outcome.
Class TwelveDays.BI.PlanOrders [ ClassType = view, CompileAfter = (TwelveDays.Data.PlanOrder), DdlAllowed, Owner = {_SYSTEM}, Not ProcedureBlock, SqlTableName = PlanOrders, ViewQuery = {
    SELECT %EXACT(o.salesOrderId) AS SalesOrderId, %EXACT(o.customerId) AS CustomerId, %EXACT(c.name) AS Customer,
    o.baskets AS Baskets, o.orderValue AS OrderValue,
    o.requestedDelivery AS RequestedDelivery, o.committedDelivery AS CommittedDelivery,
    %EXACT(CASE WHEN o.wantedByChristmas = 1 THEN 'Yes' ELSE 'No' END) AS WantedByChristmas,
    %EXACT(CASE o.outcome WHEN 'OnShelf' THEN 'On the shelf by Christmas Eve' WHEN 'ShipEarly' THEN 'Pack early'
    WHEN 'AfterChristmas' THEN 'After Christmas' ELSE o.outcome END) AS Outcome,
    o.packDay AS PackDay, o.onShelf AS OnShelf, o.decidedPackDay AS DecidedPackDay, o.decidedOnShelf AS DecidedOnShelf,
    %EXACT(CASE WHEN o.repromise = 1 THEN 'Yes' ELSE 'No' END) AS Repromise
    FROM TwelveDays_Data.PlanOrder o LEFT JOIN SC_Data.Customer c ON c.uid = o.customerId
} ]
{

}
