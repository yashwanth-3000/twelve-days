/// What the floor takes for one part on one pack day, from one lot or one inbound delivery, in the
/// plan with today's decisions. Rebuilt by TwelveDays.Plan.Packing.
Class TwelveDays.Data.PlanPick Extends %Persistent
{

Property packDay As %Date [ Required ];

Property partId As %String(MAXLEN = 50) [ Required ];

/// Inventory lot uid (SC_Data.ProductInventory) or the inbound shipment or purchase order uid.
Property source As %String(MAXLEN = 50) [ Required ];

/// Lot, SupplyShipment or PurchaseOrder.
Property sourceKind As %String(MAXLEN = 20);

Property quantity As %Numeric(SCALE = 4);

Index DayIdx On packDay;

}
