/// Relative humidity above which a part starts to spoil (our own data, see data/humidity-limits.csv).
Class TwelveDays.Data.HumidityLimit Extends %Persistent
{

Property productId As %String(MAXLEN = 50) [ Required ];

Property maxHumidity As %Integer;

Property effect As %String(MAXLEN = 200);

Index ProductIdx On productId [ IdKey, Unique ];

}
