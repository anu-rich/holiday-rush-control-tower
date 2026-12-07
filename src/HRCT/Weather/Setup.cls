Include %occInclude

/// Container-start setup of the humidity pipeline, all through SCO's documented interfaces:
/// <ol>
/// <li>creates the custom object HumidityReading with SCO's Data Model API
/// (POST /scmodel/v1/objects, definition in model/HumidityReading.json) and regenerates the Data API
/// for custom objects (POST /scmodel/v1/updatecustomapi), which adds /scdata/v1/humidityreadings;</li>
/// <li>compiles the humidity cube (runtime/HRCT/Cube/Humidity.cls), which can only compile once
/// SC.Data.HumidityReading exists;</li>
/// <li>adds the forecast service <class>HRCT.Weather.Service</class> to SCO's production and updates
/// the running production.</li>
/// </ol>
/// Every step checks first, so running it again changes nothing.
Class HRCT.Weather.Setup
{

Parameter OBJECT = "HumidityReading";

Parameter ITEM = "HRCT Humidity Forecast";

/// Seconds between two forecasts.
Parameter INTERVAL = 3600;

ClassMethod Run(verbose As %Boolean = 1) As %Status
{
	set sc = ..EnsureObject(verbose)
	if $$$ISOK(sc) set sc = ..CompileCube(verbose)
	if $$$ISOK(sc) set sc = ..EnsureProductionItem(verbose)
	quit sc
}

/// Create the custom object through the Data Model API unless its class exists.
ClassMethod EnsureObject(verbose As %Boolean = 1) As %Status
{
	if ##class(%Dictionary.CompiledClass).%ExistsId("SC.Data."_..#OBJECT) {
		if verbose write "  custom object ", ..#OBJECT, " exists", !
		quit $$$OK
	}
	set file = ##class(HRCT.Setup).Home()_"model/"_..#OBJECT_".json"
	set stream = ##class(%Stream.FileCharacter).%New()
	set stream.TranslateTable = "UTF8"
	set sc = stream.LinkToFile(file)
	if $$$ISERR(sc) quit sc
	set definition = stream.Read(1000000)
	set prefix = ##class(HRCT.Util.SCORest).Prefix()
	set code = ##class(HRCT.Util.SCORest).Call("POST", prefix_"/scmodel/v1/objects", definition, .response, .error)
	if verbose write "  POST /scmodel/v1/objects: HTTP ", code, " ", $extract(response, 1, 200), !
	if (code '= 200) && (code '= 201) quit $$$ERROR($$$GeneralError, "Creating custom object "_..#OBJECT_": HTTP "_code_" "_error_" "_$extract(response, 1, 300))
	set code = ##class(HRCT.Util.SCORest).Call("POST", prefix_"/scmodel/v1/updatecustomapi", , .response, .error)
	if verbose write "  POST /scmodel/v1/updatecustomapi: HTTP ", code, " ", $extract(response, 1, 200), !
	if '##class(%Dictionary.CompiledClass).%ExistsId("SC.Data."_..#OBJECT) quit $$$ERROR($$$GeneralError, "SC.Data."_..#OBJECT_" was not created")
	quit $$$OK
}

/// Compile the humidity cube from the installed runtime folder.
ClassMethod CompileCube(verbose As %Boolean = 1) As %Status
{
	set file = ##class(HRCT.Setup).Home()_"runtime/HRCT/Cube/Humidity.cls"
	if '##class(%File).Exists(file) quit $$$ERROR($$$GeneralError, "Missing "_file)
	set sc = $system.OBJ.Load(file, "ck-d", .errors)
	if verbose write "  humidity cube compiled: ", $select($$$ISOK(sc):"OK", 1:$system.Status.GetErrorText(sc)), !
	quit sc
}

/// Add the forecast service to SCO's production (once) and update the running production.
ClassMethod EnsureProductionItem(verbose As %Boolean = 1) As %Status
{
	set sc = $$$OK
	try {
		set name = "", state = ""
		do ##class(Ens.Director).GetProductionStatus(.name, .state)
		if name = "" set name = "SC.Core.BP.SCDefaultProduction"
		set production = ##class(Ens.Config.Production).%OpenId(name)
		if '$isobject(production) $$$ThrowStatus($$$ERROR($$$GeneralError, "Production "_name_" not found"))
		set item = ""
		for i = 1:1:production.Items.Count() {
			set candidate = production.Items.GetAt(i)
			if candidate.Name = ..#ITEM {
				set item = candidate
				quit
			}
		}
		if $isobject(item) {
			if verbose write "  production item '", ..#ITEM, "' exists in ", name, !
		} else {
			set item = ##class(Ens.Config.Item).%New()
			set item.Name = ..#ITEM, item.ClassName = "HRCT.Weather.Service", item.PoolSize = 1, item.Enabled = 1
			set item.Comment = "Hourly humidity forecast for the distribution center, stored as SCO HumidityReading records"
			set setting = ##class(Ens.Config.Setting).%New()
			set setting.Name = "CallInterval", setting.Target = "Adapter", setting.Value = ..#INTERVAL
			do item.Settings.Insert(setting)
			do production.Items.Insert(item)
			$$$ThrowOnError(production.%Save())
			$$$ThrowOnError(production.SaveToClass())
			if verbose write "  production item '", ..#ITEM, "' added to ", name, !
		}
		if state = 1 {
			set sc = ##class(Ens.Director).UpdateProduction(60)
			if verbose write "  production updated: ", $select($$$ISOK(sc):"OK", 1:$system.Status.GetErrorText(sc)), !
		} else {
			if verbose write "  production state ", state, ": not running, the item starts with it", !
		}
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// Is the forecast service configured and enabled in the production?
ClassMethod ItemConfigured() As %Boolean
{
	set found = 0
	try {
		set name = "", state = ""
		do ##class(Ens.Director).GetProductionStatus(.name, .state)
		if name = "" set name = "SC.Core.BP.SCDefaultProduction"
		set production = ##class(Ens.Config.Production).%OpenId(name)
		if $isobject(production) {
			for i = 1:1:production.Items.Count() {
				set item = production.Items.GetAt(i)
				if (item.Name = ..#ITEM) && item.Enabled set found = 1
			}
		}
	} catch {
	}
	quit found
}

}
