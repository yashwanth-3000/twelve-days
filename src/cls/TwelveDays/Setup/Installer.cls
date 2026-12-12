/// Builds a ready-to-use Twelve Days instance on a fresh SCO Community Edition image.
/// Called once from docker/iris.script at image build time; safe to re-run.
Class TwelveDays.Setup.Installer
{

/// Entry point. <var>root</var> is the folder the repository was copied to.
ClassMethod Run(root As %String = "/opt/twelvedays") As %Status
{
    set sc = $$$OK
    try {
        set dataset = ##class(%File).NormalizeDirectory(root_"/dataset")
        $$$ThrowOnError(..LoadContestData(dataset))
        $$$ThrowOnError(##class(TwelveDays.Setup.DataFixes).Apply(dataset))
        $$$ThrowOnError(##class(TwelveDays.Setup.DataCheck).Run(dataset))
        $$$ThrowOnError(##class(TwelveDays.Setup.OwnData).Load(##class(%File).NormalizeDirectory(root_"/data")))
        // The plan's decisions become SCO Issues at the first weather refresh, once SCO is serving.
        write !, "Packing plan: ", ##class(TwelveDays.Plan.Packing).Run(), !
        $$$ThrowOnError(##class(TwelveDays.Setup.Analytics).Run(root))
        $$$ThrowOnError(##class(TwelveDays.Setup.Dashboards).Run(root))
        $$$ThrowOnError(##class(TwelveDays.Setup.WebApps).Run())
        $$$ThrowOnError(##class(TwelveDays.Setup.Production).Run())
    } catch ex {
        set sc = ex.AsStatus()
    }
    return sc
}

/// Loads the 17 contest CSV files with SCO's own loader.
/// It reads the files exactly as published; DataFixes fills in what it leaves out.
ClassMethod LoadContestData(dataset As %String) As %Status
{
    // Start from empty tables so a re-run never duplicates rows.
    $$$ThrowOnError(##class(SC.Core.Util.DataLoader).DeleteAll())
    return ##class(SC.Core.Util.DataLoader).LoadData(dataset)
}

}
