Include Ensemble

/// Data Integration host in SCO's production (SC.Core.BP.SCDefaultProduction, added by
/// <class>HRCT.Weather.Setup</class>): every CallInterval seconds it fetches the humidity forecast for
/// the distribution center and stores it as SCO HumidityReading records
/// (<class>HRCT.Weather.Forecast</class>), which also opens or closes the damp-weather issue.
Class HRCT.Weather.Service Extends Ens.BusinessService
{

Parameter ADAPTER = "Ens.InboundAdapter";

/// Empty (the default): the WEATHER_SOURCE setting decides, and without it the as-of setting
/// (<method>HRCT.Weather.Forecast.DefaultSource</method>: the recording for a fixed as-of date, the live
/// services for "today"). Or one of auto (Open-Meteo, then the US National Weather Service, then the
/// recording replayed by the weather container), open-meteo, nws or recorded.
Property Source As %String(VALUELIST = ",auto,open-meteo,nws,recorded");

Parameter SETTINGS = "Source:Basic";

Method OnProcessInput(pInput As %RegisteredObject, Output pOutput As %RegisteredObject) As %Status
{
	set sc = $$$OK
	try {
		set result = ##class(HRCT.Weather.Forecast).Refresh(..Source)
		set tried = "", iter = result.attempts.%GetIterator()
		while iter.%GetNext(.k, .a) {
			set tried = tried_$select(tried = "":"", 1:", ")_a.source_$select(a.ok:" ok", 1:" failed ("_a.error_")")
		}
		$$$LOGINFO("Humidity forecast: "_result.stored_" readings from "_result.source_"; "_result.humidHours_" of the next "_result.windowHours_" h at "_result.threshold_" percent or more. Tried: "_tried)
		if result.issueError '= "" $$$LOGWARNING("Damp-weather issue not updated: "_result.issueError)
	} catch ex {
		set sc = ex.AsStatus()
		$$$LOGERROR("Humidity forecast failed: "_$system.Status.GetErrorText(sc))
	}
	quit sc
}

}
