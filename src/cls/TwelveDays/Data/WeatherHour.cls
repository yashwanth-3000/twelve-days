/// One hour of outside weather for a location, as received from the weather source.
/// A newer forecast for the same hour replaces the older one.
Class TwelveDays.Data.WeatherHour Extends %Persistent
{

Property locationId As %String(MAXLEN = 50) [ Required ];

Property forecastHour As %TimeStamp [ Required ];

Property tempC As %Numeric(SCALE = 1);

Property dewPointC As %Numeric(SCALE = 1);

Property outdoorHumidity As %Integer;

Property precipitationMm As %Numeric(SCALE = 1);

Property source As %String(MAXLEN = 200);

Property receivedAt As %TimeStamp;

Index LocationHourIdx On (locationId, forecastHour) [ Unique ];

}
