/// Expected relative humidity inside one warehouse zone for one hour, worked out from the
/// outside dew point and the zone's temperature. One row per zone and hour.
Class TwelveDays.Data.ZoneHumidity Extends %Persistent
{

Property zone As %String(MAXLEN = 20) [ Required ];

Property locationId As %String(MAXLEN = 50);

Property forecastHour As %TimeStamp [ Required ];

Property humidity As %Integer;

/// Number of lots stored in the zone whose humidity limit this hour exceeds.
Property lotsAtRisk As %Integer;

Index ZoneHourIdx On (zone, forecastHour) [ Unique ];

}
