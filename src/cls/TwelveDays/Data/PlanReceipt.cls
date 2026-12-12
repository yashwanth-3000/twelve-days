/// One inbound shipment or purchase order that Christmas orders are packed from, and what it
/// costs at Christmas if it comes as late as its supplier has ever been. Rebuilt with the plan.
Class TwelveDays.Data.PlanReceipt Extends %Persistent
{

/// The supply shipment uid, or the purchase order uid when nothing has shipped yet.
Property receiptId As %String(MAXLEN = 50) [ Required ];

/// SupplyShipment or PurchaseOrder.
Property kind As %String(MAXLEN = 20);

Property supplierId As %String(MAXLEN = 50);

/// The parts on it, as PART001 x 240, ...
Property parts As %String(MAXLEN = 500);

Property expected As %Date;

/// 1 when the expected day has already passed (the shipment is overdue).
Property overdue As %Boolean;

/// Days late the supplier has been at worst, measured from its delivered shipments.
Property worstSlipDays As %Integer;

/// Christmas orders that reach the shelf in time with it and miss Christmas if it slips.
Property ordersAtRisk As %Integer;

Property valueAtRisk As %Numeric(SCALE = 2);

/// First day the plan packs a Christmas basket from it.
Property neededBy As %Date;

Index ReceiptIdx On receiptId [ Unique ];

}
