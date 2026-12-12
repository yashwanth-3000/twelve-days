/// One open sales order in the packing plan: when it can be packed, when it reaches the shelf,
/// and what the plan suggests doing about it. Rebuilt by TwelveDays.Plan.Packing.
Class TwelveDays.Data.PlanOrder Extends %Persistent
{

Property salesOrderId As %String(MAXLEN = 50) [ Required ];

Property customerId As %String(MAXLEN = 50);

/// Baskets still to pack on this order.
Property baskets As %Integer;

Property orderValue As %Numeric(SCALE = 2);

Property requestShipDate As %Date;

Property requestedDelivery As %Date;

Property committedDelivery As %Date;

/// 1 when the customer asked for delivery by Christmas Eve.
Property wantedByChristmas As %Boolean;

/// Plan as the orders stand: no basket packed before the customer's requested ship date.
Property packDay As %Date;

Property onShelf As %Date;

/// Plan with today's decisions (Christmas orders packed early enough to arrive in time).
Property decidedPackDay As %Date;

Property decidedOnShelf As %Date;

/// OnShelf, ShipEarly, Misses or AfterChristmas.
Property outcome As %String(MAXLEN = 20);

/// 1 when the order is promised after Christmas but the plan gets it there in time.
Property repromise As %Boolean;

/// Inbound shipments and purchase orders the order's baskets are packed from, comma-separated.
Property dependsOn As %String(MAXLEN = 2000);

Index OrderIdx On salesOrderId [ Unique ];

}
