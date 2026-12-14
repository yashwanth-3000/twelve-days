/// Imports the IRIS BI pivots and dashboard in dfi/ (folder "Twelve Days" in the User Portal).
/// Each pivot is a saved MDX query on one of the Twelve Days cubes; the dashboard lays them out.
Class TwelveDays.Setup.Dashboards
{

/// Chart colours per series, as term lists the dashboard widgets name in dataColorList: on the
/// shelf green and packed early orange; expired red, inside the 21-day window orange, shippable
/// green; one colour per warehouse zone, the dock in red.
Parameter PLANCOLOURS = "Twelve Days plan colours";

Parameter EXPIRYCOLOURS = "Twelve Days expiry colours";

Parameter ZONECOLOURS = "Twelve Days zone colours";

ClassMethod Run(root As %String) As %Status
{
    set sc = $$$OK
    try {
        $$$ThrowOnError(..Colours(..#PLANCOLOURS, "Plan colours", "Chart colour for Christmas orders on the shelf in time or packed early", "OnShelf=#009E73,ShipEarly=#E69F00"))
        $$$ThrowOnError(..Colours(..#EXPIRYCOLOURS, "Expiry colours", "Chart colour for inventory by expiry state", "Expired=#CC3311,Within21Days=#E69F00,Shippable=#009E73"))
        $$$ThrowOnError(..Colours(..#ZONECOLOURS, "Zone colours", "Chart colour for each warehouse zone", "CLIMATE=#0072B2,DOCK=#CC3311,MAIN=#009E73,NORTH=#E69F00"))
        set dir = ##class(%File).NormalizeDirectory(root_"/dfi")
        // Pivots first: the dashboard refers to them by name.
        for pattern = "*.pivot.dfi", "*.dashboard.dfi" {
            set rs = ##class(%ResultSet).%New("%File:FileSet")
            $$$ThrowOnError(rs.Execute(dir, pattern))
            while rs.Next() {
                $$$ThrowOnError(##class(%DeepSee.UserLibrary.Utils).%Import(rs.Get("Name"), 1, 0))
                write !, "  imported ", ##class(%File).GetFilename(rs.Get("Name"))
            }
        }
        write !
    } catch ex {
        set sc = ex.AsStatus()
    }
    return sc
}

/// Creates term list <var>list</var> with one chart colour per series, in the order the pivot shows
/// the series (IRIS BI takes the colours of dataColorList in that order).
/// <var>pairs</var> is "series=#rrggbb,...".
ClassMethod Colours(list As %String, caption As %String, description As %String, pairs As %String) As %Status
{
    $$$QuitOnError(##class(%DeepSee.TermList).%CreateTermList(list, caption, , , description))
    for i = 1:1:$length(pairs, ",") {
        set pair = $piece(pairs, ",", i)
        $$$QuitOnError(##class(%DeepSee.TermList).%SetValue(list, $piece(pair, "="), $piece(pair, "=", 2)))
    }
    return $$$OK
}

}
