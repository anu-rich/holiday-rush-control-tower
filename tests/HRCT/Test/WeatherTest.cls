/// The humidity pipeline: the recorded forecast comes over HTTP from the weather container, time
/// conversion and bands work, and the custom object, cube and production item exist after the
/// container start.
Class HRCT.Test.WeatherTest Extends %UnitTest.TestCase
{

Method TestRecordedForecastComesOverHttp()
{
	set url = ##class(HRCT.Weather.Forecast).RecordedUrl()
	do $$$AssertTrue(url [ "://", "WEATHER_RECORDED_URL or the default points to a web service: "_url)
	set data = {}.%FromJSON(##class(HRCT.Weather.Forecast).Fetch("recorded", "40.26407", "-76.79541", url, "test", "2026-12-11"))
	do $$$AssertEquals(data.source, "recorded", "the weather container answered ("_data.attempts.%ToJSON()_")")
	do $$$AssertEquals(data.start, "2026-12-11 23:00:00", "the evening of the as-of date")
	do $$$AssertEquals(data.note, "recorded forecast of 2026-12-12")
	do $$$AssertEquals(data.hours.%Size(), 96, "the day before the window and its 72 hours")
	do $$$AssertEquals(..Humid(data), 19, "19 of the 72 hours from the evening of Dec 11 reach 85 percent")
	// another as-of date: the same hours, moved by whole days
	set moved = {}.%FromJSON(##class(HRCT.Weather.Forecast).Fetch("recorded", "40.26407", "-76.79541", url, "test", "2026-12-20"))
	do $$$AssertEquals(moved.start, "2026-12-20 23:00:00")
	do $$$AssertEquals(moved.note, "recorded forecast of 2026-12-12, moved by 9 days to the as-of date")
	do $$$AssertEquals(..Humid(moved), 19)
}

/// Hours at 85 percent or more among the 72 hours from the start of a fetched forecast.
ClassMethod Humid(data As %DynamicObject) As %Integer
{
	set from = ##class(HRCT.Util.SQL).Seconds(data.start), to = from + (72 * 3600), humid = 0
	set iter = data.hours.%GetIterator()
	while iter.%GetNext(.k, .h) {
		set t = ##class(HRCT.Util.SQL).Seconds(h.t)
		if (t >= from) && (t < to) && (h.rh >= 85) set humid = humid + 1
	}
	quit humid
}

Method TestDefaultSource()
{
	set setting = $zstrip($system.Util.GetEnviron("WEATHER_SOURCE"), "<>W")
	set expected = $select(setting '= "":##class(HRCT.Weather.Forecast).Normalize(setting), ##class(HRCT.AsOf).Setting() = "today":"auto", 1:"recorded")
	do $$$AssertEquals(##class(HRCT.Weather.Forecast).DefaultSource(), expected, "a fixed as-of date replays the recording of that weekend")
	do $$$AssertNotTrue(##class(HRCT.Weather.Forecast).ClosedByForecast("HRCT-HUMID-1999-01-01"))
	do $$$AssertTrue(##class(HRCT.Weather.Forecast).ClosedByForecast("HRCT-HUMID-1999-01-01", 1))
	do $$$AssertNotTrue(##class(HRCT.Weather.Forecast).ClosedByForecast("HRCT-HUMID-1999-01-01", 0))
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
	do $$$AssertEquals(##class(HRCT.Weather.Forecast).Normalize("fixture"), "recorded", "the earlier name still works")
	do $$$AssertEquals(##class(HRCT.Weather.Forecast).Normalize("moon"), "auto")
}

Method TestNoRecordingInsideIRIS()
{
	do $$$AssertNotTrue(##class(%File).DirectoryExists(##class(HRCT.Setup).Home()_"data/weather"), "the recording is not installed into IRIS")
}

Method TestPipelineInstalled()
{
	do $$$AssertTrue(##class(%Dictionary.CompiledClass).%ExistsId("SC.Data.HumidityReading"), "custom object created through the Data Model API")
	do $$$AssertTrue(##class(%Dictionary.CompiledClass).%ExistsId("HRCT.Cube.Humidity"), "humidity cube compiled")
	do $$$AssertTrue(##class(HRCT.Weather.Setup).ItemConfigured(), "forecast service in SCO's production")
	set summary = ##class(HRCT.Weather.Forecast).Summary()
	do $$$AssertTrue(summary.available, "a forecast is stored ("_summary.source_")")
	do $$$AssertEquals(summary.hours.%Size(), 72, "72 hours in the window")
}

}
