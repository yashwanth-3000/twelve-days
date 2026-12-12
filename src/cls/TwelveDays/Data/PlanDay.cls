/// Baskets packed per day in the plan with today's decisions.
Class TwelveDays.Data.PlanDay Extends %Persistent
{

Property packDay As %Date [ Required ];

Property baskets As %Integer;

Property christmasBaskets As %Integer;

Property capacity As %Integer;

Index DayIdx On packDay [ Unique ];

}
