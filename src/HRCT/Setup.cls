Include %occInclude

/// Installation and runtime entry points of the application.
/// <ul>
/// <li><method>Activate</method>: run by IPM after the module is compiled (and by the Docker installer
/// if IPM cannot be installed). Copies the web, Python, KPI, model and data files, creates the web
/// application, enables Analytics on the namespace's CSP application, downloads the contest dataset
/// (pinned commit, SHA-256 checked) and loads it with this application's own dataset, builds the
/// cubes, loads the IRIS BI dashboard and schedules the as-of refresh task. Running it again is
/// harmless.</li>
/// <li><method>AfterStart</method>: run by the container each time it starts. Applies AS_OF_DATE,
/// sets up the humidity pipeline through SCO's Data Model API and production, stores a first forecast,
/// deploys the Business KPIs through SCO's Analytics API and lets SCO raise the action issues, then
/// marks the container ready.</li>
/// <li><method>RunTests</method>: the ObjectScript unit tests, for people and CI.</li>
/// <li><method>Verify</method>: checks an installation, one line per check.</li>
/// </ul>
Class HRCT.Setup
{

Parameter APPNAME = "holiday-rush-control-tower";

Parameter VERSION = "0.2.0";

/// The web application with the status page (/ui/) and the REST API (/api/v1/).
Parameter WEBAPP = "/hrct";

/// Written when AfterStart has finished; the container healthcheck looks for it.
Parameter READYFILE = "/tmp/hrct-ready";

/// IPM state of this application: {installed, registered}.
ClassMethod IPMState() As %DynamicObject
{
	set (installed, registered) = 0
	try {
		new $namespace
		set ns = $namespace
		set $namespace = "%SYS"
		set installed = ##class(%Dictionary.CompiledClass).%ExistsId("%IPM.Main")
		set $namespace = ns
		if installed set registered = +$classmethod("%IPM.Storage.Module", "NameExists", ..#APPNAME)
	} catch {
	}
	set state = {}
	do state.%Set("installed", installed, "boolean"), state.%Set("registered", registered, "boolean")
	quit state
}

/// Address of the Streamlit supplier call page in the browser (STREAMLIT_PUBLIC_URL, set by
/// docker-compose.yml), or "" when there is none.
ClassMethod StreamlitUrl() As %String
{
	quit $zstrip($system.Util.GetEnviron("STREAMLIT_PUBLIC_URL"), "<>W")
}

/// Folder holding the installed web, python, kpi and data files: &lt;mgr&gt;/hrct/.
ClassMethod Home() As %String
{
	quit ##class(%File).NormalizeDirectory("hrct", $system.Util.ManagerDirectory())
}

/// IPM Activate step. <var>root</var> is the module's source folder (IPM passes ${root}).
ClassMethod Activate(root As %String = "", verbose As %Boolean = 1) As %Status
{
	set sc = $$$OK
	try {
		if root = "" set root = $get(^HRCT.Config("root"))
		if root = "" $$$ThrowStatus($$$ERROR($$$GeneralError, "Module source folder not given"))
		set root = ##class(%File).NormalizeDirectory(root)
		set ^HRCT.Config("root") = root
		if $get(^HRCT.Config("asOf")) = "" set ^HRCT.Config("asOf") = ##class(HRCT.AsOf).#DEFAULT
		do ..Step("Files copied to "_..Home(), ..CopyFiles(root), verbose)
		do ..Step("Web application "_..#WEBAPP, ..WebApplication(), verbose)
		do ..Step("Analytics enabled on /csp/"_$zconvert($namespace, "L"), ..EnableAnalytics(), verbose)
		set loadedNow = 0, dataset = ""
		if verbose write "Transaction level: ", $tlevel, !
		do ..Step("Contest dataset downloaded to "_##class(HRCT.Data.Loader).ContestFolder(), ##class(HRCT.Data.Loader).Download(.dataset, verbose), verbose)
		do ..Step("Contest dataset", ##class(HRCT.Data.Loader).Load(dataset, .loadedNow, verbose), verbose)
		do ..Step("Own dataset: supplier capacity (data/capacity)", ##class(HRCT.Data.Loader).Load(..Home()_"data/capacity/", , verbose, "capacity"), verbose)
		if loadedNow && $tlevel {
			// zpm "load" runs this step inside a transaction. SCO's per-minute task synchronizes SCO's
			// cubes over the new rows and can keep a cube locked until they are committed, so building
			// SCO's cubes here could wait for ever: FinishInstall builds them after the commit.
			set ^HRCT.Config("scoCubes") = "pending"
			if verbose write "SCO built-in cubes: built after the install is committed (FinishInstall)", !
		} elseif loadedNow {
			do ..Step("SCO built-in cubes", ..BuildSCOCubes(), verbose)
		}
		do ..Step("As-of cubes built for "_##class(HRCT.AsOf).Date(), ##class(HRCT.AsOf).Refresh(1), verbose)
		do ..Step("Daily as-of refresh task", ..ScheduleTask(), verbose)
		do ..Step("IRIS BI pivots and dashboard", ..LoadDashboards(), verbose)
		if '##class(HRCT.BI).Exists() {
			set bi = ##class(HRCT.BI).Create()
			if verbose write "IRIS BI dashboard created by code: ", $select($$$ISOK(bi):"OK", 1:"FAILED "_$system.Status.GetErrorText(bi)), !
		}
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// Work that must run outside the install's transaction: build SCO's built-in cubes when the dataset
/// was loaded by a zpm "load" (see <method>Activate</method>). Called by the image build after
/// zpm "load" and, as a safety net, at container start. Running it again is harmless.
ClassMethod FinishInstall(verbose As %Boolean = 1) As %Status
{
	if $get(^HRCT.Config("scoCubes")) '= "pending" quit $$$OK
	set sc = ..BuildSCOCubes()
	if verbose write "SCO built-in cubes: ", $select($$$ISOK(sc):"OK", 1:"FAILED "_$system.Status.GetErrorText(sc)), !
	if $$$ISOK(sc) kill ^HRCT.Config("scoCubes")
	quit sc
}

/// Container start hook (docker/after-start.sh). Output goes to /tmp/hrct-after-start.log.
ClassMethod AfterStart() As %Status
{
	set sc = $$$OK, t0 = $zhorolog
	kill ^HRCT.State("ready")
	try {
		write "After start, ", $zdatetime($horolog, 3), !
		set env = $zstrip($system.Util.GetEnviron("AS_OF_DATE"), "<>W")
		if env '= "" {
			if ##class(HRCT.AsOf).Resolve(env) = "" {
				write "AS_OF_DATE '", env, "' is neither YYYY-MM-DD nor 'today'; keeping ", ##class(HRCT.AsOf).Setting(), !
			} else {
				set ^HRCT.Config("asOf") = $zconvert(env, "L")
			}
		}
		do ..Step("Install finished", ..FinishInstall(1), 1)
		set rebuilt = ""
		do ..Step("As-of date "_##class(HRCT.AsOf).Date()_" (setting: "_##class(HRCT.AsOf).Setting()_")", ##class(HRCT.AsOf).Refresh(0, .rebuilt), 1)
		if rebuilt '= "" write "  rebuilt cubes: ", rebuilt, !
		set version = ""
		do ..Step("SCO REST API through "_##class(HRCT.Util.SCORest).Base(), ##class(HRCT.Util.SCORest).WaitReady(300, .version), 1)
		write "  SCO backend version ", version, !
		if '..IPMState().registered write "WARNING: the module ", ..#APPNAME, " is NOT registered with IPM in this image (the build fell back to a direct compile).", !
		do ..Step("Humidity pipeline (custom object, cube, production item)", ##class(HRCT.Weather.Setup).Run(1), 1)
		try {
			set forecast = ##class(HRCT.Weather.Forecast).Refresh()
			write "Humidity forecast: ", forecast.stored, " readings from ", forecast.source, ", ", forecast.humidHours, " damp hours in the next ", forecast.windowHours, !
			set iter = forecast.attempts.%GetIterator()
			while iter.%GetNext(.k, .attempt) { write "  ", attempt.source, ": ", $select(attempt.ok:"ok", 1:attempt.error), ! }
			if forecast.issueError '= "" write "  damp-weather issue: ", forecast.issueError, !
		} catch ex {
			write "Humidity forecast FAILED (the service retries every hour): ", ex.DisplayString(), !
		}
		do ..Step("Business KPIs", ##class(HRCT.KPI.Deploy).All(), 1)
		do ..Step("SCO issues for the action list", ##class(HRCT.Actions).RaiseIssues(1), 1)
		set ^HRCT.State("ready") = $zdatetime($horolog, 3)
		do ..WriteFile(..#READYFILE, ^HRCT.State("ready"))
		write "Ready after ", $fnumber($zhorolog - t0, "", 1), " s", !
	} catch ex {
		set sc = ex.AsStatus()
		write "After start FAILED: ", $system.Status.GetErrorText(sc), !
	}
	quit sc
}

/// Run the ObjectScript unit tests (tests/HRCT/Test/*.cls) and print a summary.
/// The process ends with exit status 1 when a test fails, so the calling shell (and CI) sees it.
ClassMethod RunTests(dir As %String = "") As %Status
{
	if dir = "" set dir = $get(^HRCT.Config("root"))_"tests/"
	set dir = ##class(%File).NormalizeDirectory(dir)
	if '##class(%File).DirectoryExists(dir_"HRCT") {
		write "No unit tests found in ", dir, !
		do $system.Process.Terminate($job, 1)
		quit $$$ERROR($$$GeneralError, "No unit tests found")
	}
	set ^UnitTestRoot = dir
	set previous = $order(^UnitTest.Result(""), -1)
	set sc = ##class(%UnitTest.Manager).RunTest("HRCT", "/nodelete")
	set id = $order(^UnitTest.Result(""), -1), passed = 0, failed = 0
	if (id = "") || (id = previous) {
		write "UNIT TESTS FAILED: no test results were recorded", !
		if $$$ISERR(sc) write "RunTest: ", $system.Status.GetErrorText(sc), !
		do $system.Process.Terminate($job, 1)
		quit $$$ERROR($$$GeneralError, "No test results")
	}
	set suite = ""
	for {
		set suite = $order(^UnitTest.Result(id, suite))
		quit:suite=""
		set case = ""
		for {
			set case = $order(^UnitTest.Result(id, suite, case))
			quit:case=""
			set method = "", methods = 0
			for {
				set method = $order(^UnitTest.Result(id, suite, case, method))
				quit:method=""
				set methods = methods + 1
				set node = $get(^UnitTest.Result(id, suite, case, method))
				if $listget(node, 1) = 1 {
					set passed = passed + 1
					continue
				}
				set failed = failed + 1
				write !, "FAILED ", case, ":", method, "  ", $listtostring(node, " | ", 1), !
				set n = ""
				for {
					set n = $order(^UnitTest.Result(id, suite, case, method, n))
					quit:n=""
					set assert = $get(^UnitTest.Result(id, suite, case, method, n))
					if $listget(assert, 1) '= 1 write "    ", $listtostring(assert, " | ", 1), !
				}
			}
			if 'methods && ($listget($get(^UnitTest.Result(id, suite, case)), 1) '= 1) {
				set failed = failed + 1
				write !, "FAILED ", case, "  ", $listtostring($get(^UnitTest.Result(id, suite, case)), " | ", 1), !
			}
		}
	}
	write !, "Unit tests: ", passed, " passed, ", failed, " failed (result ", id, ")", !
	if $$$ISERR(sc) write "RunTest: ", $system.Status.GetErrorText(sc), !
	if failed || 'passed || $$$ISERR(sc) {
		write "UNIT TESTS FAILED", !
		do $system.Process.Terminate($job, 1)
		quit $$$ERROR($$$GeneralError, "Unit tests failed")
	}
	write "UNIT TESTS PASSED", !
	quit $$$OK
}

/// Check the installation; one line per check. Returns an error when a check fails.
ClassMethod Verify() As %Status
{
	set failed = ""
	do ..Check("web application "_..#WEBAPP, ..WebApplicationExists(), "", .failed)
	// dataset
	set state = ##class(HRCT.API.V1).DatasetState()
	do ..Check("dataset loaded", state.loaded, state.rows_" of "_state.expected_" rows", .failed)
	set own = ##class(HRCT.API.V1).DatasetState(, "capacity")
	do ..Check("own dataset loaded", own.loaded, own.rows_" of "_own.expected_" rows", .failed)
	// as-of cube versus SQL
	set facts = "", sc = $$$OK
	try {
		set rs = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT FROM [HRCTLotExpiry]", , .sc)
		if $isobject(rs) set facts = rs.%GetOrdinalValue()
	} catch ex { set sc = ex.AsStatus() }
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data.ProductInventory WHERE quantity > 0")
	set lots = $select(rs.%Next():rs.%Get("n"), 1:-1)
	do ..Check("as-of cube HRCTLotExpiry", (facts = lots) && (lots > 0), facts_" facts, "_lots_" lots in stock"_$select($$$ISERR(sc):" "_$system.Status.GetErrorText(sc), 1:""), .failed)
	// the other cubes have one fact per row of their source table
	for pair = "HRCTStoreOrderRisk:SalesOrder", "HRCTSupplierRisk:Supplier", "HRCTSiteRisk:Location", "HRCTBasketPlan:Product" {
		set cube = $piece(pair, ":", 1), table = $piece(pair, ":", 2), facts = "", sc = $$$OK
		try {
			set rs = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT FROM ["_cube_"]", , .sc)
			if $isobject(rs) set facts = rs.%GetOrdinalValue()
		} catch ex { set sc = ex.AsStatus() }
		set rows = ##class(HRCT.Data.Loader).Count(table)
		do ..Check("cube "_cube, (facts = rows) && (rows > 0), facts_" facts, "_rows_" rows in "_table_$select($$$ISERR(sc):" "_$system.Status.GetErrorText(sc), 1:""), .failed)
	}
	// Embedded Python
	set version = ""
	try { set version = ##class(HRCT.Py).Version() } catch ex { set version = ex.DisplayString() }
	do ..Check("Embedded Python", $extract(version, 1, 2) = "3.", version, .failed)
	// as-of refresh task
	do ..Check("as-of refresh task", ..FindTask() '= "", "", .failed)
	if failed '= "" quit $$$ERROR($$$GeneralError, "Failed checks:"_failed)
	quit $$$OK
}

/// Copy web/, python/, kpi/, data/contest/ (the dataset manifest), data/capacity/ (the own dataset),
/// model/, runtime/ and dfi/ from the source folder to <method>Home</method>. The weather recording
/// is not copied: it is served from outside IRIS by the weather container.
ClassMethod CopyFiles(root As %String) As %Status
{
	set home = ..Home()
	for dir = "web", "python", "kpi", "data/contest", "data/capacity", "model", "runtime", "dfi" {
		set from = ##class(%File).NormalizeDirectory(root_dir)
		set to = ##class(%File).NormalizeDirectory(home_dir)
		if (from = to) || '##class(%File).DirectoryExists(from) continue
		do ##class(%File).RemoveDirectoryTree(to)
		if '##class(%File).CreateDirectoryChain(to) return $$$ERROR($$$GeneralError, "Cannot create "_to)
		if '##class(%File).CopyDir(from, to, 1) return $$$ERROR($$$GeneralError, "Cannot copy "_from_" to "_to)
	}
	quit $$$OK
}

/// Create or update the web application. IRIS admits requests without valid credentials as
/// UnknownUser (with the application role for the namespace's code database, so the dispatch class
/// can run), and HRCT.API.Base answers them 401 with a Basic challenge. With password-only
/// authentication IRIS itself would answer such requests 404, and a browser would never ask for a login.
ClassMethod WebApplication() As %Status
{
	set ns = $namespace, resource = ..CodeDatabaseResource(ns)
	new $namespace
	set $namespace = "%SYS"
	set props("NameSpace") = ns
	set props("DispatchClass") = "HRCT.API.Dispatch"
	set props("Enabled") = 1
	set props("AutheEnabled") = 96
	set props("MatchRoles") = ":"_resource
	set props("Description") = "Holiday Rush Control Tower: status page and REST API"
	if ##class(Security.Applications).Exists(..#WEBAPP) quit ##class(Security.Applications).Modify(..#WEBAPP, .props)
	quit ##class(Security.Applications).Create(..#WEBAPP, .props)
}

/// Resource of the database that holds the namespace's code, e.g. %DB_SC.
ClassMethod CodeDatabaseResource(ns As %String) As %String [ Private ]
{
	new $namespace
	set $namespace = "%SYS"
	set db = "", resource = ""
	if $$$ISOK(##class(Config.Namespaces).Get(ns, .nsprops)) set db = $get(nsprops("Routines"))
	if (db '= "") && $$$ISOK(##class(Config.Databases).Get(db, .dbprops)) {
		try { set resource = ##class(SYS.Database).%OpenId($get(dbprops("Directory"))).ResourceName } catch {}
	}
	quit $select(resource '= "":resource, 1:"%DB_"_$zconvert($select(db '= "":db, 1:ns), "U"))
}

ClassMethod WebApplicationExists() As %Boolean
{
	new $namespace
	set $namespace = "%SYS"
	quit ##class(Security.Applications).Exists(..#WEBAPP)
}

/// SCO ships the namespace's CSP application without Analytics, so the IRIS BI portal answers 403.
ClassMethod EnableAnalytics() As %Status
{
	set app = "/csp/"_$zconvert($namespace, "L")
	new $namespace
	set $namespace = "%SYS"
	if '##class(Security.Applications).Exists(app) quit $$$OK
	set sc = ##class(Security.Applications).Get(app, .props)
	if $$$ISERR(sc) quit sc
	if $get(props("DeepSeeEnabled")) quit $$$OK
	set change("DeepSeeEnabled") = 1
	quit ##class(Security.Applications).Modify(app, .change)
}

/// Build SCO's built-in cubes with SCO's own task (the one its daily schedule runs at midnight).
/// SCO's per-minute task synchronizes the same cubes and can hold a cube's lock at that moment
/// (ERROR #20005 "Unable to obtain the lock on cube"), even while the image is built: right after the
/// dataset is loaded its synchronization can hold a lock for a minute or more. A build that fails on a
/// lock is tried again every 10 seconds for up to 5 minutes.
ClassMethod BuildSCOCubes() As %Status
{
	if '##class(%Dictionary.CompiledClass).%ExistsId("SC.Core.Tasks.BuildCubes") quit $$$OK
	set sc = $$$OK
	for attempt = 1:1:30 {
		set task = $classmethod("SC.Core.Tasks.BuildCubes", "%New")
		set sc = task.OnTask()
		if $$$ISOK(sc) quit
		if $system.Status.GetErrorText(sc) '[ "#20005" quit
		write "  a cube is locked by SCO's per-minute task; trying again in 10 s (attempt ", attempt, " of 30)", !
		hang 10
	}
	quit sc
}

/// Load the IRIS BI pivots and dashboards shipped as DFI files in dfi/ (none is fine).
ClassMethod LoadDashboards() As %Status
{
	set dir = ..Home()_"dfi/"
	if '##class(%File).DirectoryExists(dir) quit $$$OK
	set sc = $$$OK
	set files = ##class(%ResultSet).%New("%File:FileSet")
	do files.Execute(dir, "*.xml", "Name", 0)
	while files.Next() {
		set sc1 = $system.OBJ.Load(files.Get("Name"), "-d")
		if $$$ISERR(sc1) set sc = $$$ADDSC(sc, sc1)
	}
	quit sc
}

/// Schedule <class>HRCT.Task.AsOfRefresh</class> daily at 00:05 (once).
ClassMethod ScheduleTask() As %Status
{
	if ..FindTask() '= "" quit $$$OK
	set task = ##class(%SYS.Task).%New()
	set task.Name = ##class(HRCT.Task.AsOfRefresh).#TaskName
	set task.Description = "Rebuilds the as-of dependent cubes when the as-of date is 'today'"
	set task.NameSpace = $namespace
	set task.TaskClass = "HRCT.Task.AsOfRefresh"
	set task.TimePeriod = 0
	set task.TimePeriodEvery = 1
	set task.DailyFrequency = 0
	set task.DailyStartTime = 300
	quit task.%Save()
}

/// ID of the as-of refresh task, or "".
ClassMethod FindTask() As %String
{
	set id = ""
	try { set id = ##class(%SYS.Task).FindId(##class(HRCT.Task.AsOfRefresh).#TaskName) } catch {}
	quit id
}

ClassMethod Step(title As %String, sc As %Status, verbose As %Boolean = 1) [ Private ]
{
	if verbose write title, ": ", $select($$$ISOK(sc):"OK", 1:"FAILED "_$system.Status.GetErrorText(sc)), !
	$$$ThrowOnError(sc)
}

ClassMethod Check(name As %String, ok As %Boolean, detail As %String, ByRef failed As %String) [ Private ]
{
	write "CHECK ", name, ": ", $select(ok:"PASS", 1:"FAIL"), $select(detail '= "":" ("_detail_")", 1:""), !
	if 'ok set failed = failed_" "_name_";"
}

ClassMethod WriteFile(path As %String, text As %String) [ Private ]
{
	set file = ##class(%Stream.FileCharacter).%New()
	do file.LinkToFile(path)
	do file.WriteLine(text)
	do file.%Save()
}

}
