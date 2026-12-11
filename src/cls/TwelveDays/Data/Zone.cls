/// A storage zone inside a warehouse (our own data, see data/warehouse-zones.csv).
Class TwelveDays.Data.Zone Extends %Persistent
{

Property zone As %String(MAXLEN = 20) [ Required ];

Property name As %String(MAXLEN = 100);

Property locationId As %String(MAXLEN = 50);

/// Typical air temperature in the zone in winter. Colder zones turn the same outside air more humid.
Property winterTempC As %Numeric(SCALE = 1);

Property description As %String(MAXLEN = 300);

Index ZoneIdx On zone [ IdKey, Unique ];

}
