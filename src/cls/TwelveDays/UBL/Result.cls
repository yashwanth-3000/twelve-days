/// What became of a supplier's ship notice: stored as applied, accepted or rejected, with what moved in the plan.
Class TwelveDays.UBL.Result Extends Ens.Response
{

Property messageId As %Integer;

/// applied, accepted or rejected.
Property status As %String(MAXLEN = 20);

Property note As %String(MAXLEN = 1000);

/// The whole answer as JSON, as POST /ubl returns it.
Property json As %Stream.GlobalCharacter;

}
