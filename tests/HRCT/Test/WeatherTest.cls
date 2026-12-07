/// The humidity pipeline: the recorded forecast parses, time conversion and bands work, and the
/// custom object, cube and production item exist after the container start.
Class HRCT.Test.WeatherTest Extends %UnitTest.TestCase
{

Method TestFixtureParses()
{
	set fixture = ##class(HRCT.Setup).Home()_"data/weather/open-meteo-harrisburg.json"
	set data = {}.%FromJSON(##class(HRCT.Weather.Forecast).Fetch("fixture", "40.26407", "-76.79541", fixture, "test"))
	do $$$AssertEquals(data.source, "fixture")
	do $$$AssertEquals(data.start, "2026-12-01 10:00:00", "the hour the forecast was recorded")
	do $$$AssertEquals(data.hours.%Size(), 72)
	set from = ##class(HRCT.Util.SQL).Seconds(data.start), to = from + (48 * 3600), humid = 0
	set iter = data.hours.%GetIterator()
	while iter.%GetNext(.k, .h) {
		set t = ##class(HRCT.Util.SQL).Seconds(h.t)
		if (t >= from) && (t < to) && (h.rh >= 85) set humid = humid + 1
	}
	do $$$AssertEquals(humid, 17, "17 of the 48 hours from the recording reach 85 percent")
}

Method TestLocalTime()
{
	do $$$AssertEquals(##class(HRCT.Weather.Forecast).Local("2026-12-02 02:00:00"), "2026-12-01 21:00 EST")
	do $$$AssertEquals(##class(HRCT.Weather.Forecast).Local("2026-07-01 12:00:00"), "2026-07-01 08:00 EDT")
	do $$$AssertEquals(##class(HRCT.Weather.Forecast).Local("2026-12-02 02:00:00", 1), "Tue Dec 1, 21:00 EST")
}

Method TestBands()
{
	do $$$AssertEquals(##class(HRCT.Weather.Forecast).Band(85), "Humid")
	do $$$AssertEquals(##class(HRCT.Weather.Forecast).Band(84.9), "Damp")
	do $$$AssertEquals(##class(HRCT.Weather.Forecast).Band(40), "Dry")
	do $$$AssertEquals(##class(HRCT.Weather.Forecast).EventKeyOf("HRCT-HUMID-2026-12-01"), "2026-12-01")
}

Method TestPipelineInstalled()
{
	do $$$AssertTrue(##class(%Dictionary.CompiledClass).%ExistsId("SC.Data.HumidityReading"), "custom object created through the Data Model API")
	do $$$AssertTrue(##class(%Dictionary.CompiledClass).%ExistsId("HRCT.Cube.Humidity"), "humidity cube compiled")
	do $$$AssertTrue(##class(HRCT.Weather.Setup).ItemConfigured(), "forecast service in SCO's production")
	set summary = ##class(HRCT.Weather.Forecast).Summary()
	do $$$AssertTrue(summary.available, "a forecast is stored ("_summary.source_")")
	do $$$AssertEquals(summary.hours.%Size(), 48, "48 hours in the window")
}

}
