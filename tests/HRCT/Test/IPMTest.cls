/// The application is installed as an IPM module. The image build falls back to a direct compile
/// when IPM cannot be installed or zpm "load" fails; the application then works but is not registered
/// with IPM, and this test fails so that CI catches it.
Class HRCT.Test.IPMTest Extends %UnitTest.TestCase
{

Method TestModuleRegistered()
{
	do $$$AssertTrue(..IPMInstalled(), "IPM is installed (the image build installs it in %SYS)")
	set registered = 0
	try { set registered = +$classmethod("%IPM.Storage.Module", "NameExists", "holiday-rush-control-tower") } catch {}
	do $$$AssertTrue(registered, "module holiday-rush-control-tower is registered with IPM (not the direct-compile fallback)")
}

ClassMethod IPMInstalled() As %Boolean
{
	new $namespace
	set $namespace = "%SYS"
	quit ##class(%Dictionary.CompiledClass).%ExistsId("%IPM.Main")
}

}
