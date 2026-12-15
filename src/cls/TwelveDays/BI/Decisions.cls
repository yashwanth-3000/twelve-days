/// The plan's decisions as SCO Issues (PLAN- prefix), open and closed, with the note a person left.
/// Each Issue names the object it is about (impactedObjectType and impactedObjectId): a customer for a
/// re-promise, a store order for packing early, a shipment or purchase order to chase. The view turns that
/// into the store and the supplier, so a report can filter decisions by either.
Class TwelveDays.BI.Decisions [ ClassType = view, DdlAllowed, Owner = {_SYSTEM}, Not ProcedureBlock, SqlTableName = Decisions, ViewQuery = {
    SELECT %EXACT(d.IssueId) AS IssueId, %EXACT(d.Decision) AS Decision, %EXACT(d.CustomerId) AS CustomerId, %EXACT(c.name) AS Customer,
    %EXACT(d.SalesOrderId) AS SalesOrderId, %EXACT(d.SupplierId) AS SupplierId, %EXACT(sup.name) AS Supplier,
    %EXACT(d.Description) AS Description, d.Severity, d.Urgency, %EXACT(d.Status) AS Status, d.Raised, d.Closed, %EXACT(d.Note) AS Note
    FROM (SELECT i.uid AS IssueId,
        CASE WHEN i.uid %STARTSWITH 'PLAN-SHIPEARLY' THEN 'Pack early' WHEN i.uid %STARTSWITH 'PLAN-REPROMISE' THEN 'Re-promise'
        WHEN i.uid %STARTSWITH 'PLAN-CHASE' THEN 'Chase' ELSE 'Other' END AS Decision,
        CASE i.impactedObjectType WHEN 'Customer' THEN i.impactedObjectId
        WHEN 'SalesOrder' THEN (SELECT so.customerId FROM SC_Data.SalesOrder so WHERE so.uid = i.impactedObjectId) END AS CustomerId,
        CASE WHEN i.impactedObjectType = 'SalesOrder' THEN i.impactedObjectId END AS SalesOrderId,
        CASE i.impactedObjectType WHEN 'SupplyShipment' THEN (SELECT ss.supplierId FROM SC_Data.SupplyShipment ss WHERE ss.uid = i.impactedObjectId)
        WHEN 'PurchaseOrder' THEN (SELECT po.supplierId FROM SC_Data.PurchaseOrder po WHERE po.uid = i.impactedObjectId) END AS SupplierId,
        i.description AS Description, i.severity AS Severity, i.urgency AS Urgency, i.status AS Status,
        i.recordCreatedTime AS Raised, CASE WHEN i.status = 'closed' THEN COALESCE(i.closeTime, i.lastUpdatedTime) END AS Closed, i.resolutionNote AS Note
        FROM SC_Data.Issue i WHERE i.uid %STARTSWITH 'PLAN-') d
    LEFT JOIN SC_Data.Customer c ON c.uid = d.CustomerId
    LEFT JOIN SC_Data.Supplier sup ON sup.uid = d.SupplierId
} ]
{

}
