/// Baskets of one product to pack for one sales order on one pack day, in the plan with today's
/// decisions. Rebuilt by TwelveDays.Plan.Packing.
Class TwelveDays.Data.PlanPack Extends %Persistent
{

Property packDay As %Date [ Required ];

Property salesOrderId As %String(MAXLEN = 50) [ Required ];

Property customerId As %String(MAXLEN = 50);

/// The basket (finished product) to pack.
Property productId As %String(MAXLEN = 50);

Property baskets As %Integer;

/// 1 when the customer asked for delivery by Christmas Eve.
Property wantedByChristmas As %Boolean;

/// 1 when this is packed before the order's requested ship day so it arrives by Christmas Eve.
Property shipEarly As %Boolean;

Index DayIdx On packDay;

}
