/// Start one weather refresh for a location (sent by the poller or on demand from the API).
Class TwelveDays.Weather.RefreshRequest Extends Ens.Request
{

Property locationId As %String(MAXLEN = 50);

}
