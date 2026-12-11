/// Date rules shared by cubes, KPIs and the REST API, so every screen agrees.
Class TwelveDays.Util.Dates
{

/// The day the contest snapshot was taken. Everything is measured from here, not from the real clock.
Parameter ASOF = "2026-12-11";

/// "OnTime", "Late" or "InTransit". A shipment is on time when it arrives on or before the
/// day the buyer asked for; the hour is ignored, because the warehouse receives by the day.
ClassMethod Outcome(arrived As %String, requested As %String) As %String
{
    if arrived = "" return "InTransit"
    return $select($piece(arrived, " ") ] $piece(requested, " "): "Late", 1: "OnTime")
}

/// Whole days between the requested day and the arrival day (0 when on time or not arrived).
ClassMethod DaysLate(arrived As %String, requested As %String) As %Integer
{
    if (arrived = "") || (requested = "") return 0
    set late = $zdateh($piece(arrived, " "), 3) - $zdateh($piece(requested, " "), 3)
    return $select(late > 0: late, 1: 0)
}

/// Last day an order can arrive and still be in time for Christmas.
Parameter CHRISTMASEVE = "2026-12-24";

/// Days of shelf life a lot needs left when it ships.
Parameter MINDAYS = 21;

/// "Expired" (before the snapshot day), "Within21Days" (expires on or before snapshot + 21 days,
/// so it can no longer ship) or "Shippable". Same day-level rule as the lot API.
ClassMethod ExpiryState(expires As %String) As %String
{
    if expires = "" return "Shippable"
    set day = $zdateh($piece(expires, " "), 3), asof = $zdateh(..#ASOF, 3)
    return $select(day < asof: "Expired", day <= (asof + ..#MINDAYS): "Within21Days", 1: "Shippable")
}

/// "Expiring" for expired and within-21-days lots, otherwise "Shippable".
ClassMethod ExpiryRisk(expires As %String) As %String
{
    return $select(..ExpiryState(expires) = "Shippable": "Shippable", 1: "Expiring")
}

}
