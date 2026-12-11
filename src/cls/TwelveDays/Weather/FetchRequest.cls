/// Ask the weather operation for the hourly forecast at one location.
Class TwelveDays.Weather.FetchRequest Extends Ens.Request
{

Property locationId As %String(MAXLEN = 50);

Property latitude As %Numeric(SCALE = 5);

Property longitude As %Numeric(SCALE = 5);

}
