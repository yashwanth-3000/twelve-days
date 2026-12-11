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

}
