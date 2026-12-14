/// Baskets packed each day in the plan, Christmas baskets among them, against the day's capacity.
Class TwelveDays.BI.PackingDays [ ClassType = view, CompileAfter = (TwelveDays.Data.PlanDay), DdlAllowed, Owner = {_SYSTEM}, Not ProcedureBlock, SqlTableName = PackingDays, ViewQuery = {
    SELECT d.packDay AS PackDay, d.baskets AS Baskets, d.christmasBaskets AS ChristmasBaskets, d.capacity AS Capacity
    FROM TwelveDays_Data.PlanDay d
} ]
{

}
