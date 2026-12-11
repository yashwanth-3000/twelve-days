/// The forecast as returned by the weather source (Open-Meteo JSON), plus where it came from.
Class TwelveDays.Weather.FetchResponse Extends Ens.Response
{

Property source As %String(MAXLEN = 500);

Property forecast As %Stream.GlobalCharacter;

}
