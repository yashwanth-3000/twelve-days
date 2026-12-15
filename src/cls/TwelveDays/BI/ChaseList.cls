/// Inbound that Christmas baskets wait for, with how late its supplier has ever been and the orders
/// and value at risk if it slips that far: the plan's chase list.
Class TwelveDays.BI.ChaseList [ ClassType = view, CompileAfter = (TwelveDays.Data.PlanReceipt), DdlAllowed, Owner = {_SYSTEM}, Not ProcedureBlock, SqlTableName = ChaseList, ViewQuery = {
    SELECT %EXACT(r.receiptId) AS InboundId, %EXACT(r.kind) AS InboundKind, %EXACT(r.supplierId) AS SupplierId, %EXACT(sup.name) AS Supplier,
    %EXACT(r.parts) AS Parts, r.expected AS Expected, r.neededBy AS NeededBy,
    %EXACT(CASE WHEN r.overdue = 1 THEN 'Yes' ELSE 'No' END) AS Overdue,
    r.worstSlipDays AS WorstSlipDays, r.ordersAtRisk AS OrdersAtRisk, r.valueAtRisk AS ValueAtRisk
    FROM TwelveDays_Data.PlanReceipt r LEFT JOIN SC_Data.Supplier sup ON sup.uid = r.supplierId
} ]
{

}
