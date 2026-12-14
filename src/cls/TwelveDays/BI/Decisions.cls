/// The plan's decisions as SCO Issues (PLAN- prefix), open and closed, with the note a person left.
Class TwelveDays.BI.Decisions [ ClassType = view, DdlAllowed, Owner = {_SYSTEM}, Not ProcedureBlock, SqlTableName = Decisions, ViewQuery = {
    SELECT i.uid AS IssueId,
    CASE WHEN i.uid %STARTSWITH 'PLAN-SHIPEARLY' THEN 'Pack early' WHEN i.uid %STARTSWITH 'PLAN-REPROMISE' THEN 'Re-promise'
    WHEN i.uid %STARTSWITH 'PLAN-CHASE' THEN 'Chase' ELSE 'Other' END AS Decision,
    i.description AS Description, i.severity AS Severity, i.urgency AS Urgency, i.status AS Status,
    i.recordCreatedTime AS Raised, i.closeTime AS Closed, i.resolutionNote AS Note
    FROM SC_Data.Issue i WHERE i.uid %STARTSWITH 'PLAN-'
} ]
{

}
