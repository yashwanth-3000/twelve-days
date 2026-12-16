/// Builds a ready-to-use Twelve Days instance on a fresh SCO Community Edition image.
/// Called from docker/iris.script at image build time, and by TwelveDays.Setup.Package when the
/// IPM package is installed; safe to re-run.
Class TwelveDays.Setup.Installer
{

/// Entry point. <var>root</var> is the folder the repository was copied to, with the dataset in
/// root/dataset. <var>loadData</var> 0 keeps the SC data already loaded instead of replacing it
/// with the contest dataset; that data must then be the contest dataset (for example a second
/// install), which is checked before anything is changed. <var>weatherURL</var> sets where the
/// forecast comes from.
ClassMethod Run(root As %String = "/opt/twelvedays", loadData As %Boolean = 1, weatherURL As %String = "") As %Status
{
    set sc = $$$OK
    try {
        set dataset = ##class(%File).NormalizeDirectory(root_"/dataset")
        if loadData {
            $$$ThrowOnError(..LoadContestData(dataset))
        } else {
            // DataFixes below completes the contest data; on any other data it would overwrite rows.
            // So stop first, with nothing changed, unless the data loaded is the contest dataset.
            $$$ThrowOnError(##class(TwelveDays.Setup.DataCheck).Run(dataset))
        }
        $$$ThrowOnError(##class(TwelveDays.Setup.DataFixes).Apply(dataset))
        $$$ThrowOnError(##class(TwelveDays.Setup.DataCheck).Run(dataset))
        $$$ThrowOnError(##class(TwelveDays.Setup.OwnData).Load(##class(%File).NormalizeDirectory(root_"/data")))
        // The supplier ship notice the desk can send as a try (POST /ubl).
        set ^TwelveDays.Setup("ubl", "sample") = ##class(%File).NormalizeDirectory(root_"/data/ubl")_"supplier-despatch-advice.xml"
        // The plan's decisions become SCO Issues at the first weather refresh, once SCO is serving.
        write !, "Packing plan: ", ##class(TwelveDays.Plan.Packing).Run(), !
        $$$ThrowOnError(##class(TwelveDays.Setup.Analytics).Run(root))
        $$$ThrowOnError(##class(TwelveDays.Setup.Dashboards).Run(root))
        $$$ThrowOnError(##class(TwelveDays.Setup.WebApps).Run(root))
        $$$ThrowOnError(##class(TwelveDays.Setup.Production).Run(weatherURL))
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
