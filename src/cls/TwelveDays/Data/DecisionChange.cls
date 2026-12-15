/// One field Sam's answer to a plan decision changed in SCO, with its value before and after: the
/// record of what a decision did, and what Undo and the demo reset put back. Written by
/// TwelveDays.Plan.Options when an option is picked on a decision (an SCO Issue, PLAN-...).
Class TwelveDays.Data.DecisionChange Extends %Persistent
{

/// The SCO Issue the answer closed (PLAN-...).
Property issueUid As %String(MAXLEN = 80) [ Required ];

/// The option picked: the optionNumber of SCO's scenario (A, B).
Property optionNumber As %String(MAXLEN = 5);

Property optionName As %String(MAXLEN = 100);

/// The user who picked it.
Property decidedBy As %String(MAXLEN = 128);

Property decidedAt As %TimeStamp;

Property comment As %String(MAXLEN = 512);

/// The SCO object changed: SalesOrder, SupplyShipment or PurchaseOrder. Empty for an answer that
/// changed nothing.
Property objectType As %String(MAXLEN = 40);

Property objectId As %String(MAXLEN = 80);

Property field As %String(MAXLEN = 40);

Property before As %String(MAXLEN = 200);

Property after As %String(MAXLEN = 200);

/// Why: "Packed 18 Dec so it is on the shelf by Christmas Eve."
Property reason As %String(MAXLEN = 500);

/// Set when Undo or the demo reset put the before value back.
Property revertedAt As %TimeStamp;

Index IssueIdx On issueUid;

}
