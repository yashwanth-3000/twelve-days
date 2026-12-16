/// What one sales order line is packed from, per part: a lot (with its expiry) or an inbound delivery, in the
/// plan with today's decisions. The ship notice to the store lists these lots. Rebuilt by TwelveDays.Plan.Packing.
Class TwelveDays.Data.PlanLot Extends %Persistent
{

Property salesOrderId As %String(MAXLEN = 50) [ Required ];

Property salesOrderLineId As %String(MAXLEN = 60) [ Required ];

Property partId As %String(MAXLEN = 50) [ Required ];

/// Inventory lot uid (SC_Data.ProductInventory) or the inbound shipment or purchase order uid.
Property source As %String(MAXLEN = 50) [ Required ];

/// Lot, SupplyShipment or PurchaseOrder.
Property sourceKind As %String(MAXLEN = 20);

Property quantity As %Numeric(SCALE = 4);

Index OrderIdx On salesOrderId;

}
