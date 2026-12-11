/// Which zone an inventory lot (SC_Data.ProductInventory) is stored in (our own data).
Class TwelveDays.Data.LotZone Extends %Persistent
{

Property lotUid As %String(MAXLEN = 50) [ Required ];

Property productId As %String(MAXLEN = 50);

Property zone As %String(MAXLEN = 20);

Index LotIdx On lotUid [ IdKey, Unique ];

Index ZoneIdx On zone;

}
