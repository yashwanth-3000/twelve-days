/// Imports the IRIS BI pivots and dashboard in dfi/ (folder "Twelve Days" in the User Portal).
/// Each pivot is a saved MDX query on one of the Twelve Days cubes; the dashboard lays them out.
Class TwelveDays.Setup.Dashboards
{

ClassMethod Run(root As %String) As %Status
{
    set sc = $$$OK
    try {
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

}
