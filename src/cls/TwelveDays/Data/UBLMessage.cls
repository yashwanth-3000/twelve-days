/// One OASIS UBL 2.1 document that went out or came in: a ship notice (DespatchAdvice) sent to a store, or
/// one a supplier sent to the warehouse. Written by TwelveDays.UBL.Outbound and TwelveDays.UBL.Inbound.
Class TwelveDays.Data.UBLMessage Extends %Persistent
{

/// out (warehouse to store) or in (supplier to warehouse).
Property direction As %String(MAXLEN = 3) [ Required ];

/// The UBL document type, from the root element: DespatchAdvice.
Property docType As %String(MAXLEN = 40);

/// The document's own cbc:ID.
Property docId As %String(MAXLEN = 80);

/// The store (customer uid) a notice went to, or the supplier one came from.
Property partyId As %String(MAXLEN = 50);

/// The SCO order it refers to: the sales order (out) or the purchase order (in).
Property orderId As %String(MAXLEN = 50);

/// The SCO supply shipment an incoming notice created or updated.
Property shipmentId As %String(MAXLEN = 50);

/// out: sent. in: applied (SCO changed), accepted (nothing to change) or rejected.
Property status As %String(MAXLEN = 20);

/// Why it was rejected, or what it did.
Property note As %String(MAXLEN = 1000);

/// Where it came from or went: the file name, or "REST".
Property channel As %String(MAXLEN = 255);

/// What moved in the plan when it was applied, as JSON.
Property moved As %String(MAXLEN = "");

/// For a ship notice: a fingerprint of its content, so a notice that has not changed is not sent again.
Property contentKey As %String(MAXLEN = 40);

Property xml As %Stream.GlobalCharacter;

Property createdAt As %TimeStamp [ InitialExpression = {$zdatetime($ztimestamp, 3)} ];

/// Set when Undo or the demo reset put back what it changed in SCO.
Property undoneAt As %TimeStamp;

Index DirectionIdx On direction;

Index OrderIdx On orderId;

}
