/// One UBL document on its way through SCO's production: a ship notice to a store, or one a supplier sent.
Class TwelveDays.UBL.Document Extends Ens.Request
{

/// The TwelveDays.Data.UBLMessage row it is stored as (out), or empty until it is stored (in).
Property messageId As %Integer;

/// out (warehouse to store) or in (supplier to warehouse).
Property direction As %String(MAXLEN = 3);

Property docType As %String(MAXLEN = 40);

Property docId As %String(MAXLEN = 80);

Property partyId As %String(MAXLEN = 50);

Property orderId As %String(MAXLEN = 50);

/// Where it came from: the file name in the in folder, or "REST".
Property channel As %String(MAXLEN = 255);

Property xml As %Stream.GlobalCharacter;

}
