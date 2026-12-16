/// One change a supplier's ship notice (TwelveDays.Data.UBLMessage) made in SCO: a field of a supply shipment
/// or shipment line with its value before and after, or a shipment or line it created (field "*", put back by
/// deleting it). What Undo and the demo reset put back. Written by TwelveDays.UBL.Inbound.
Class TwelveDays.Data.UBLChange Extends %Persistent
{

/// The UBLMessage row ID.
Property messageId As %Integer [ Required ];

/// SupplyShipment or SupplyShipmentLine.
Property objectType As %String(MAXLEN = 40) [ Required ];

Property objectId As %String(MAXLEN = 80) [ Required ];

/// The field changed, or "*" for an object the notice created.
Property field As %String(MAXLEN = 40) [ Required ];

Property before As %String(MAXLEN = 200);

Property after As %String(MAXLEN = 200);

Property changedAt As %TimeStamp [ InitialExpression = {$zdatetime($ztimestamp, 3)} ];

/// Set when Undo or the demo reset put the before value back (or deleted what was created).
Property revertedAt As %TimeStamp;

Index MessageIdx On messageId;

}
