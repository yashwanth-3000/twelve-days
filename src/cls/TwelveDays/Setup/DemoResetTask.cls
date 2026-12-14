/// The online demo's scheduled reset: see <class>TwelveDays.Setup.Demo</class>.
Class TwelveDays.Setup.DemoResetTask Extends %SYS.Task.Definition
{

Parameter TaskName = "Twelve Days demo reset";

Method OnTask() As %Status
{
    try {
        do ##class(TwelveDays.Setup.Demo).Reset()
    } catch ex {
        return ex.AsStatus()
    }
    return $$$OK
}

}
