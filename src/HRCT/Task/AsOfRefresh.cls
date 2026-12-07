Include %occInclude

/// Daily Task Manager task: rebuilds the as-of dependent cubes when the effective as-of date has
/// changed, which only happens when the setting is "today", and then brings the action list's SCO
/// issues up to date (SCO's own task raises an issue KPI's issue only once per record, see
/// <class>HRCT.Actions</class>). Scheduled by <class>HRCT.Setup</class>.
Class HRCT.Task.AsOfRefresh Extends %SYS.Task.Definition
{

Parameter TaskName = "HRCT as-of refresh";

Method OnTask() As %Status
{
	set rebuilt = ""
	set sc = ##class(HRCT.AsOf).Refresh(0, .rebuilt)
	if $$$ISOK(sc) && (rebuilt '= "") {
		do ##class(HRCT.Actions).RaiseIssues()
		try { do ##class(HRCT.Actions).Today() } catch {}
	}
	quit sc
}

}
