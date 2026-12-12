Include %occInclude

/// Humidity forecast for the CrunchCo Distribution Center (Harrisburg, PA).
/// <ol>
/// <li><method>Fetch</method> (Embedded Python) gets the hourly forecast. With a fixed as-of date it
/// is the recording of that weekend (Open-Meteo's values for 9 to 16 December 2026), so the page
/// shows one date; with the as-of setting "today" it asks Open-Meteo, then the US National Weather
/// Service, and falls back to the recording when neither answers (<method>DefaultSource</method>).
/// The recording is served over HTTP by the weather container of docker-compose.yml
/// (docker/weather, an Open-Meteo look-alike at WEATHER_RECORDED_URL), so every forecast comes from
/// outside IRIS. Neither public service needs a key (Open-Meteo's free API is for non-commercial
/// use); requests carry this application's User-Agent and nothing else.</li>
/// <li><method>Store</method> writes the hours as records of SCO's custom object HumidityReading
/// (created through SCO's Data Model API by <class>HRCT.Weather.Setup</class>).</li>
/// <li>The humidity cube is rebuilt and <method>SyncIssue</method> opens an SCO issue (external event)
/// when 3 or more of the next 72 hours reach 85 percent relative humidity, and closes it when the
/// forecast drops below that.</li>
/// </ol>
/// The recording's window starts on the evening of the as-of date (23:00 UTC, 18:00 at the warehouse);
/// for another as-of date than the recording's own its hours are moved by whole days, and the label
/// says so. A live forecast starts at the current hour and is labelled with its source and fetch
/// time. <class>HRCT.Weather.Service</class> runs this every hour in SCO's production.
Class HRCT.Weather.Forecast
{

Parameter LOCATION = "LOC-WARE-001";

Parameter LATITUDE = "40.26407";

Parameter LONGITUDE = "-76.79541";

Parameter USERAGENT = "holiday-rush-control-tower/1.2 (+https://github.com/anu-rich/holiday-rush-control-tower)";

/// Relative humidity (percent) from which an hour counts as damp.
Parameter THRESHOLD = 85;

/// Hours of forecast that are looked at, from its first hour.
Parameter WINDOWHOURS = 72;

/// Damp hours in the window that raise the SCO issue.
Parameter MINHOURS = 3;

/// triggerObjectId of the SCO issue.
Parameter TRIGGER = "HRCTHumidity72h";

Parameter CUBE = "HRCTHumidity";

/// Fetch, store, rebuild the cube and open or close the issue. <var>source</var> is auto, open-meteo,
/// nws or recorded (fixture is accepted for recorded); without it <method>DefaultSource</method> decides.
/// Returns <method>Summary</method> plus stored and attempts.
ClassMethod Refresh(source As %String = "") As %DynamicObject
{
	set chosen = (source '= "")
	set source = $select(chosen:..Normalize(source), 1:..DefaultSource())
	lock +^HRCT.Weather("refresh"):30
	try {
		set data = {}.%FromJSON(..Fetch(source, ..#LATITUDE, ..#LONGITUDE, ..RecordedUrl(), ..#USERAGENT, ##class(HRCT.AsOf).Date()))
		// nobody asked for the recording and its service does not answer (an install without the
		// weather container): the live services
		if 'chosen && (source = "recorded") && (data.source = "") {
			set data = {}.%FromJSON(..Fetch("auto", ..#LATITUDE, ..#LONGITUDE, ..RecordedUrl(), ..#USERAGENT, ##class(HRCT.AsOf).Date()))
		}
		set stored = ..Store(data)
		if stored > 0 {
			set ^HRCT.Weather("last") = {"source":(data.source), "fetchedAt":(data.fetchedAt), "start":(data.start), "note":(data.note), "attempts":(data.attempts)}.%ToJSON()
		}
		do ..BuildCube()
		set summary = ..Summary()
		set summary.stored = stored, summary.attempts = data.attempts
		try {
			set sc = ..SyncIssue(summary)
			if $$$ISERR(sc) set summary.issueError = $system.Status.GetErrorText(sc)
		} catch ex {
			set summary.issueError = ex.DisplayString()
		}
	} catch ex {
		lock -^HRCT.Weather("refresh")
		throw ex
	}
	lock -^HRCT.Weather("refresh")
	quit summary
}

/// The WEATHER_SOURCE setting (auto, open-meteo, nws or recorded). When it is not set: recorded for a
/// fixed as-of date, so that the forecast belongs to the date on the page, and auto (the live
/// services) when the as-of setting is "today".
ClassMethod DefaultSource() As %String
{
	set setting = $zstrip($system.Util.GetEnviron("WEATHER_SOURCE"), "<>W")
	if setting '= "" quit ..Normalize(setting)
	quit $select(##class(HRCT.AsOf).Setting() = "today":"auto", 1:"recorded")
}

/// A source name: auto, open-meteo, nws or recorded ("fixture", the earlier name, means recorded).
ClassMethod Normalize(source As %String) As %String
{
	set s = $zconvert($zstrip(source, "<>W"), "L")
	if s = "fixture" set s = "recorded"
	quit $select($listfind($listbuild("auto", "open-meteo", "nws", "recorded"), s):s, 1:"auto")
}

/// Base URL of the service that replays the recorded forecast: WEATHER_RECORDED_URL, by default the
/// weather container of docker-compose.yml.
ClassMethod RecordedUrl() As %String
{
	set url = $zstrip($system.Util.GetEnviron("WEATHER_RECORDED_URL"), "<>W")
	quit $select(url '= "":url, 1:"http://weather:8080")
}

/// Embedded Python: the hourly forecast as JSON {source, fetchedAt, start, note, hours: [{t, rh, tc}],
/// attempts: [{source, ok, error}]}. Times are UTC, "YYYY-MM-DD HH:00:00". <var>recorded</var> is
/// the base URL of the service that replays the recorded forecast with Open-Meteo's API;
/// <var>asof</var> (YYYY-MM-DD) is the day whose evening the recording's window starts on.
ClassMethod Fetch(source As %String, latitude As %String, longitude As %String, recorded As %String, agent As %String, asof As %String = "") As %String [ Language = python ]
{
    import datetime
    import json
    import re
    import urllib.request

    def get(url, accept):
        request = urllib.request.Request(url, headers={"User-Agent": agent, "Accept": accept})
        with urllib.request.urlopen(request, timeout=12) as response:
            return json.loads(response.read().decode("utf-8"))

    def from_open_meteo(payload):
        hourly = payload["hourly"]
        temperatures = hourly.get("temperature_2m") or [None] * len(hourly["time"])
        hours = []
        for t, rh, tc in zip(hourly["time"], hourly["relative_humidity_2m"], temperatures):
            if rh is None:
                continue
            hours.append({"t": t.replace("T", " ")[:13] + ":00:00", "rh": float(rh),
                          "tc": None if tc is None else float(tc)})
        return hours

    def span_hours(text):
        match = re.match(r"^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?)?$", text or "")
        if not match:
            return 1
        days, hours, minutes = (int(x) if x else 0 for x in match.groups())
        return max(1, days * 24 + hours + (1 if minutes else 0))

    def expand(values):
        out = {}
        for item in values:
            start_text, _, span = item["validTime"].partition("/")
            start = datetime.datetime.fromisoformat(start_text).astimezone(datetime.timezone.utc).replace(tzinfo=None)
            for i in range(span_hours(span)):
                out[(start + datetime.timedelta(hours=i)).strftime("%Y-%m-%d %H:00:00")] = item["value"]
        return out

    def open_meteo(base):
        url = (base + "/v1/forecast?latitude=" + str(latitude) + "&longitude=" + str(longitude)
               + "&hourly=relative_humidity_2m,temperature_2m&forecast_days=4&timezone=UTC")
        return get(url, "application/json")

    def nws():
        point = get("https://api.weather.gov/points/%.4f,%.4f" % (float(latitude), float(longitude)), "application/geo+json")
        grid = get(point["properties"]["forecastGridData"], "application/geo+json")["properties"]
        humidity = expand(grid["relativeHumidity"]["values"])
        temperature = expand(grid.get("temperature", {}).get("values", []))
        return [{"t": t, "rh": float(humidity[t]),
                 "tc": None if temperature.get(t) is None else float(temperature[t])}
                for t in sorted(humidity) if humidity[t] is not None]

    now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
    fetched = now.strftime("%Y-%m-%d %H:%M:%S")
    plans = {"auto": ["open-meteo", "nws", "recorded"], "open-meteo": ["open-meteo", "recorded"],
             "nws": ["nws", "recorded"], "recorded": ["recorded"]}
    attempts = []
    for name in plans.get(str(source), plans["auto"]):
        try:
            note = ""
            begin = now.strftime("%Y-%m-%d %H:00:00")
            if name == "recorded":
                payload = open_meteo(str(recorded).rstrip("/"))
                recorded_at = payload["recordedAt"]
                hours = from_open_meteo(payload)
                base = str(payload.get("asOf") or recorded_at[:10])
                day = str(asof) if asof else base
                shift = datetime.date.fromisoformat(day) - datetime.date.fromisoformat(base)
                if shift:
                    for hour in hours:
                        moved = datetime.datetime.strptime(hour["t"], "%Y-%m-%d %H:%M:%S") + shift
                        hour["t"] = moved.strftime("%Y-%m-%d %H:%M:%S")
                begin = day + " 23:00:00"
                note = "recorded forecast of " + recorded_at[:10]
                if shift:
                    note += ", moved by %d days to the as-of date" % shift.days
            elif name == "open-meteo":
                hours = from_open_meteo(open_meteo("https://api.open-meteo.com"))
            else:
                hours = nws()
            first = datetime.datetime.strptime(begin, "%Y-%m-%d %H:%M:%S")
            low = (first - datetime.timedelta(hours=24)).strftime("%Y-%m-%d %H:%M:%S")
            high = (first + datetime.timedelta(hours=72)).strftime("%Y-%m-%d %H:%M:%S")
            hours = [h for h in hours if low <= h["t"] < high]
            if not hours:
                raise ValueError("no hourly values")
            attempts.append({"source": name, "ok": True})
            return json.dumps({"source": name, "fetchedAt": fetched, "start": begin, "note": note,
                               "hours": hours, "attempts": attempts})
        except Exception as error:
            attempts.append({"source": name, "ok": False, "error": (type(error).__name__ + ": " + str(error))[:200]})
    return json.dumps({"source": "", "fetchedAt": fetched, "start": "", "note": "no source answered",
                       "hours": [], "attempts": attempts})
}

/// Write the hours as SCO HumidityReading records (one per site, source and hour; a newer forecast
/// for the same hour replaces the older one). Returns the number of records written.
ClassMethod Store(data As %DynamicObject) As %Integer
{
	set source = data.source, start = data.start, n = 0
	if (source = "") || '$isobject(data.hours) quit 0
	set iter = data.hours.%GetIterator()
	while iter.%GetNext(.k, .h) {
		set t = h.t
		if t = "" continue
		set uid = "HR-"_..#LOCATION_"-"_source_"-"_$translate($extract(t, 1, 13), "- ", "")
		set forecast = ((t ] start) || (t = start))
		set id = ##class(HRCT.Util.SQL).Value("", "SELECT %ID FROM SC_Data.HumidityReading WHERE uid = ?", uid)
		if id = "" {
			do ##class(HRCT.Util.SQL).Run("INSERT INTO SC_Data.HumidityReading (uid, locationId, observedAt, relativeHumidity, temperatureC, source, isForecast) VALUES (?, ?, ?, ?, ?, ?, ?)", uid, ..#LOCATION, t, h.rh, h.tc, source, forecast)
		} else {
			do ##class(HRCT.Util.SQL).Run("UPDATE SC_Data.HumidityReading SET relativeHumidity = ?, temperatureC = ?, isForecast = ? WHERE %ID = ?", h.rh, h.tc, forecast, id)
		}
		set n = n + 1
	}
	quit n
}

/// Rebuild the humidity cube (compiled at container start, once the custom object exists).
ClassMethod BuildCube() As %Status
{
	if '##class(%Dictionary.CompiledClass).%ExistsId("HRCT.Cube.Humidity") quit $$$OK
	set sc = ##class(%DeepSee.Utils).%BuildCube(..#CUBE, 0, 0)
	try { do ##class(%DeepSee.Query.Engine).%ClearCache($zconvert(..#CUBE, "U")) } catch {}
	quit sc
}

/// The latest stored forecast for the next WINDOWHOURS hours: {available, locationId, source,
/// sourceLabel, fetchedAt, fetchedLabel, start, note, threshold, windowHours, minHours, hours:
/// [{t, local, rh, tc}], humidHours, maxRH, firstHumid, firstHumidLocal, alert, eventKey}.
/// firstHumid is the start of the damp spell: the first run of MINHOURS or more damp hours in a
/// row, or the first damp hour when there is no such run.
ClassMethod Summary() As %DynamicObject
{
	set last = {}
	try { set last = {}.%FromJSON($get(^HRCT.Weather("last"), "{}")) } catch {}
	set result = {
		"locationId":(..#LOCATION), "source":(last.source), "fetchedAt":(last.fetchedAt), "start":(last.start),
		"note":(last.note), "threshold":(..#THRESHOLD), "windowHours":(..#WINDOWHOURS), "minHours":(..#MINHOURS),
		"hours":[], "humidHours":0, "maxRH":"", "firstHumid":"", "firstHumidLocal":"", "eventKey":"",
		"sourceLabel":(..SourceLabel(last.source)), "fetchedLabel":""
	}
	if last.source = "recorded" {
		set result.sourceLabel = "Open-Meteo data recorded on "_$piece(last.note, " of ", 2)_", replayed by the weather container"
		set fallback = 0
		if $isobject(last.attempts) {
			set iter = last.attempts.%GetIterator()
			while iter.%GetNext(.k, .attempt) {
				if 'attempt.ok set fallback = 1
			}
		}
		if fallback set result.sourceLabel = result.sourceLabel_" (no weather service answered)"
	}
	do result.%Set("available", 0, "boolean"), result.%Set("alert", 0, "boolean")
	if (last.source = "") || (last.start = "") quit result
	set result.fetchedLabel = $select(last.source = "recorded":"", 1:"fetched "_$extract(last.fetchedAt, 1, 16)_" UTC")
	set from = ##class(HRCT.Util.SQL).Seconds(last.start), to = from + (..#WINDOWHOURS * 3600)
	set (humid, max, run) = 0, (first, spell, runStart) = ""
	set rs = ##class(HRCT.Util.SQL).Run("SELECT observedAt, relativeHumidity, temperatureC FROM SC_Data.HumidityReading WHERE locationId = ? AND source = ? ORDER BY observedAt", ..#LOCATION, last.source)
	while rs.%Next() {
		set t = $extract(rs.%Get("observedAt"), 1, 19), seconds = ##class(HRCT.Util.SQL).Seconds(t)
		if (seconds = "") || (seconds < from) || (seconds >= to) continue
		set rh = +rs.%Get("relativeHumidity"), tc = rs.%Get("temperatureC")
		set hour = {"t":(t), "local":(..Local(t)), "rh":(rh)}
		if tc = "" { do hour.%Set("tc", "", "null") } else { set hour.tc = +tc }
		do result.hours.%Push(hour)
		if rh > max set max = rh
		if rh >= ..#THRESHOLD {
			set humid = humid + 1
			if first = "" set first = t
			if run = 0 set runStart = t
			set run = run + 1
			if (run = ..#MINHOURS) && (spell = "") set spell = runStart
		} else {
			set run = 0
		}
	}
	if spell '= "" set first = spell
	set result.humidHours = humid, result.maxRH = max, result.firstHumid = first
	if first '= "" {
		set result.firstHumidLocal = ..Local(first, 1)
		set result.eventKey = $extract(..Local(first), 1, 10)
	}
	do result.%Set("available", result.hours.%Size() > 0, "boolean")
	do result.%Set("alert", humid >= ..#MINHOURS, "boolean")
	quit result
}

ClassMethod SourceLabel(source As %String) As %String [ CodeMode = expression ]
{
$case(source, "open-meteo":"Open-Meteo forecast", "nws":"US National Weather Service forecast", "recorded":"recorded Open-Meteo forecast", :"no forecast yet")
}

/// Open the damp-weather issue in SCO when the forecast calls for it (one issue per event, keyed by
/// the local date of the first damp hour), and close open ones that no longer apply.
ClassMethod SyncIssue(summary As %DynamicObject = "") As %Status
{
	if '$isobject(summary) set summary = ..Summary()
	set prefix = ##class(HRCT.Util.SCORest).Prefix(), current = ""
	if summary.alert {
		set current = "HRCT-HUMID-"_summary.eventKey
		set status = ##class(HRCT.Util.SQL).Value("", "SELECT status FROM SC_Data.Issue WHERE uid = ?", current)
		if ($zconvert(status, "L") = "closed") && ..ClosedByForecast(current) {
			// a forecast for another day closed it; this forecast shows the event again
			set sc = ##class(HRCT.Actions).Reopen(current)
			if $$$ISOK(sc) do ..ClosedByForecast(current, 0)
		}
		if status = "" {
			set text = "Relative humidity of "_..#THRESHOLD_" percent or more forecast for "_summary.humidHours_" h in the next "_..#WINDOWHOURS_" h at the distribution center"
			set body = {"uid":(current), "description":($extract(text, 1, 128)), "triggerType":"externalEvent", "triggerObjectId":(..#TRIGGER), "impactedObjectType":"Location", "impactedObjectId":(..#LOCATION), "severity":2, "status":"open"}
			set code = ##class(HRCT.Util.SCORest).Call("POST", prefix_"/scdata/v1/issues", body.%ToJSON(), .response, .error)
			if (code '= 200) && (code '= 201) quit $$$ERROR($$$GeneralError, "Creating the humidity issue: HTTP "_code_" "_error_" "_$extract(response, 1, 300))
		}
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, status FROM SC_Data.Issue WHERE triggerObjectId = ?", ..#TRIGGER)
	while rs.%Next() {
		set uid = rs.%Get("uid")
		if (uid = current) || ($zconvert(rs.%Get("status"), "L") = "closed") continue
		set comment = {"comment":"Closed automatically: the forecast no longer shows this damp spell (3 or more hours at 85 percent relative humidity or more in the next 72 hours)."}
		set code = ##class(HRCT.Util.SCORest).Call("POST", prefix_"/scbi/v1/closeissue/"_uid, comment.%ToJSON(), .response, .error)
		if code = 200 do ..ClosedByForecast(uid, 1)
	}
	quit $$$OK
}

/// Was this damp-weather issue closed by <method>SyncIssue</method> (and not by a person)? With
/// <var>mark</var> 1 or 0 the mark is written or removed. A later forecast that shows the same event
/// again opens such an issue again (<class>HRCT.Actions</class>).
ClassMethod ClosedByForecast(uid As %String, mark As %String = "") As %Boolean
{
	if uid = "" quit 0
	if mark = 1 set ^HRCT.Weather("closedByForecast", uid) = $zdatetime($horolog, 3)
	if mark = 0 kill ^HRCT.Weather("closedByForecast", uid)
	quit $data(^HRCT.Weather("closedByForecast", uid)) > 0
}

/// The event day (YYYY-MM-DD) of a damp-weather issue uid such as HRCT-HUMID-2026-12-01.
ClassMethod EventKeyOf(uid As %String) As %String [ CodeMode = expression ]
{
$extract(uid, $length(uid) - 9, *)
}

// ------------------------------------------------------------------ helpers for the cube

/// "Next72h", "Earlier", "Later" or "Older forecast" for a reading, relative to the latest fetch.
ClassMethod WindowOf(source As %String, observedAt As %String) As %String
{
	set last = {}
	try { set last = {}.%FromJSON($get(^HRCT.Weather("last"), "{}")) } catch {}
	if (last.source = "") || (source '= last.source) quit "Older forecast"
	set t = ##class(HRCT.Util.SQL).Seconds(..Odbc(observedAt)), from = ##class(HRCT.Util.SQL).Seconds(last.start)
	if (t = "") || (from = "") quit "Older forecast"
	quit $select(t < from:"Earlier", t < (from + (..#WINDOWHOURS * 3600)):"Next72h", 1:"Later")
}

/// Humidity band of a reading: Humid (85 or more), Damp (70 to 84), Dry.
ClassMethod Band(rh As %String) As %String
{
	if rh = "" quit "Unknown"
	quit $select(rh >= ..#THRESHOLD:"Humid", rh >= 70:"Damp", 1:"Dry")
}

/// Local hour of a reading, "YYYY-MM-DD HH:00", for the cube.
ClassMethod HourLabel(observedAt As %String) As %String
{
	set local = ..Local(..Odbc(observedAt))
	quit $select(local = "":"Unknown", 1:$extract(local, 1, 13)_":00")
}

/// A stored timestamp as ODBC text, whether it comes as text or as a %PosixTime logical value.
ClassMethod Odbc(value As %String) As %String
{
	if value ? 4N1"-"2N1"-"2N.E quit $extract(value, 1, 19)
	if value ? .1"-"1.N {
		set odbc = ""
		try { set odbc = ##class(%Library.PosixTime).LogicalToOdbc(value) } catch {}
		quit $extract(odbc, 1, 19)
	}
	quit ""
}

/// US Eastern time of a UTC timestamp: "YYYY-MM-DD HH:MM EST", or with <var>long</var>
/// "Tue Dec 1, 21:00 EST". Daylight time runs from the second Sunday of March to the first Sunday of
/// November (2:00 local).
ClassMethod Local(utc As %String, long As %Boolean = 0) As %String
{
	set seconds = ##class(HRCT.Util.SQL).Seconds(utc)
	if seconds = "" quit ""
	set year = +$extract(utc, 1, 4)
	set dstStart = (..NthSunday(year, 3, 2) * 86400) + (7 * 3600)
	set dstEnd = (..NthSunday(year, 11, 1) * 86400) + (6 * 3600)
	set daylight = (seconds >= dstStart) && (seconds < dstEnd)
	set local = seconds - ($select(daylight:4, 1:5) * 3600)
	set day = local \ 86400, time = local # 86400
	set zone = $select(daylight:"EDT", 1:"EST")
	if 'long quit $zdate(day, 3)_" "_$extract($ztime(time, 2), 1, 5)_" "_zone
	quit $piece("Sun,Mon,Tue,Wed,Thu,Fri,Sat", ",", ($zdate(day, 10) + 1))_" "_$piece($zdate(day, 5), ",", 1)_", "_$extract($ztime(time, 2), 1, 5)_" "_zone
}

/// $HOROLOG day of the n-th Sunday of a month.
ClassMethod NthSunday(year As %Integer, month As %Integer, n As %Integer) As %Integer [ Private ]
{
	set first = $zdateh(year_"-"_$translate($justify(month, 2), " ", "0")_"-01", 3)
	set weekday = $zdate(first, 10)
	set offset = (7 - weekday) # 7
	quit first + offset + ((n - 1) * 7)
}

}
