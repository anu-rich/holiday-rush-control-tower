Include %occInclude

/// REST API v1, under /hrct/api/v1. All answers are JSON; errors look like
/// {"error":{"status":400,"message":"..."}}.
/// <table>
/// <tr><td>GET /health</td><td>application, version, as-of date, dataset and startup state</td></tr>
/// <tr><td>GET /as-of</td><td>the as-of setting and the date in effect</td></tr>
/// <tr><td>PUT /as-of</td><td>change it: {"value":"2026-12-20"} or {"value":"today"}; dependent cubes are rebuilt</td></tr>
/// <tr><td>GET /dataset</td><td>rows per SC_Data table, expected (from the files) and present</td></tr>
/// <tr><td>GET /inventory/expiry[?asOf=YYYY-MM-DD]</td><td>lots and units by expiry status</td></tr>
/// <tr><td>GET /python[?asOf=YYYY-MM-DD]</td><td>Embedded Python facts and a shelf-life summary computed in Python</td></tr>
/// <tr><td>GET /today</td><td>Sam's action list, what stops today's shipping first; every line is one SCO issue</td></tr>
/// <tr><td>GET /packing[?asOf=YYYY-MM-DD]</td><td>the store orders due by the next ship day: which can be packed, which part stops the others, the shipments that carry it and who can deliver instead</td></tr>
/// <tr><td>GET /what-if?packs=N or ?shipment=UID[&amp;part=ID][&amp;days=1..5][&amp;asOf=YYYY-MM-DD]</td><td>which waiting store orders ship if N more units of the missing part, or those of a shipment, arrive by the next ship day; for that day and the ship days after it</td></tr>
/// <tr><td>POST /actions/{uid}/close</td><td>close a line's SCO issue with a note: {"note":"..."}</td></tr>
/// <tr><td>GET /tiles</td><td>the five tiles with exact figures</td></tr>
/// <tr><td>GET /kpis</td><td>this application's SCO Business KPI values, read through SCO's Analytics API</td></tr>
/// <tr><td>GET /items/{item}/next-lot[?asOf=YYYY-MM-DD]</td><td>the in-stock lot that expires next among lots that can still ship</td></tr>
/// <tr><td>GET /suppliers/{id}</td><td>the call sheet for one supplier: deliveries, orders due, backup suppliers, what to do</td></tr>
/// <tr><td>GET /weather</td><td>the stored humidity forecast for the next 72 hours</td></tr>
/// <tr><td>POST /weather/refresh[?source=auto|open-meteo|nws|recorded]</td><td>fetch the forecast now</td></tr>
/// </table>
Class HRCT.API.V1 Extends HRCT.API.Base
{

XData UrlMap [ XMLNamespace = "http://www.intersystems.com/urlmap" ]
{
<Routes>
<Route Url="/health" Method="GET" Call="Health"/>
<Route Url="/as-of" Method="GET" Call="GetAsOf"/>
<Route Url="/as-of" Method="PUT" Call="PutAsOf"/>
<Route Url="/dataset" Method="GET" Call="Dataset"/>
<Route Url="/inventory/expiry" Method="GET" Call="InventoryExpiry"/>
<Route Url="/python" Method="GET" Call="Python"/>
<Route Url="/today" Method="GET" Call="Today"/>
<Route Url="/packing" Method="GET" Call="Packing"/>
<Route Url="/what-if" Method="GET" Call="WhatIf"/>
<Route Url="/actions/:uid/close" Method="POST" Call="CloseAction"/>
<Route Url="/tiles" Method="GET" Call="Tiles"/>
<Route Url="/kpis" Method="GET" Call="Kpis"/>
<Route Url="/items/:item/next-lot" Method="GET" Call="NextLot"/>
<Route Url="/suppliers/:id" Method="GET" Call="Supplier"/>
<Route Url="/weather" Method="GET" Call="Weather"/>
<Route Url="/weather/refresh" Method="POST" Call="WeatherRefresh"/>
</Routes>
}

ClassMethod Health() As %Status
{
	set dataset = ..DatasetState()
	set ready = $get(^HRCT.State("ready"))
	set startup = {"finishedAt":(ready)}
	do startup.%Set("ready", ready '= "", "boolean")
	set reply = {
		"status":"ok",
		"application":(##class(HRCT.Setup).#APPNAME),
		"version":(##class(HRCT.Setup).#VERSION),
		"namespace":($namespace),
		"asOf":(##class(HRCT.AsOf).Date()),
		"dataset":(dataset),
		"ownDataset":(..DatasetState(, "capacity")),
		"startup":(startup),
		"ipm":(##class(HRCT.Setup).IPMState())
	}
	quit ..Reply(reply)
}

ClassMethod GetAsOf() As %Status
{
	quit ..Reply(..AsOfInfo())
}

ClassMethod PutAsOf() As %Status
{
	set body = ..Body()
	if '$isobject(body) || (body.value = "") quit ..Fail(..#HTTP400BADREQUEST, "Send {""value"":""YYYY-MM-DD""} or {""value"":""today""}")
	if ##class(HRCT.AsOf).Resolve(body.value) = "" quit ..Fail(..#HTTP400BADREQUEST, "Not a valid as-of date: "_body.value_". Use YYYY-MM-DD or today.")
	set sc = ##class(HRCT.AsOf).Set(body.value, .rebuilt)
	if $$$ISERR(sc) quit ..Fail(..#HTTP500INTERNALSERVERERROR, $system.Status.GetErrorText(sc))
	set info = ..AsOfInfo(), cubes = []
	for i = 1:1:$length(rebuilt, ",") {
		if $piece(rebuilt, ",", i) '= "" {
			do cubes.%Push($piece(rebuilt, ",", i))
		}
	}
	set info.rebuiltCubes = cubes
	// the action cubes changed: let SCO raise and close the issues now instead of within the minute
	set raised = ##class(HRCT.Actions).RaiseIssues()
	do info.%Set("issuesUpdated", $$$ISOK(raised), "boolean")
	// the recorded forecast belongs to the as-of date: replay it for the new one
	try {
		set last = {}.%FromJSON($get(^HRCT.Weather("last"), "{}"))
		if last.source = "recorded" do ##class(HRCT.Weather.Forecast).Refresh("recorded")
	} catch {}
	// SCO raises a KPI issue only once per record: the action list adds follow-ups where needed
	try { do ##class(HRCT.Actions).Today() } catch {}
	quit ..Reply(info)
}

ClassMethod Dataset() As %Status
{
	set state = ..DatasetState(.tables)
	set state.tables = tables
	set state.source = ##class(HRCT.Data.Loader).Source()
	set own = ..DatasetState(.ownTables, "capacity")
	set own.tables = ownTables
	set own.description = "Spare weekly capacity confirmed by the suppliers for the holiday rush: this application's own dataset (data/capacity), in SCO's object ProductionCapacity"
	set state.ownDataset = own
	quit ..Reply(state)
}

/// Lots and units by expiry status. The status is computed in SQL with HRCT.AsOfExpiryStatus,
/// the same function the IRIS BI cube uses, for the as-of date or a one-off ?asOf=.
ClassMethod InventoryExpiry() As %Status
{
	set override = ..Param("asOf")
	if (override '= "") && (##class(HRCT.AsOf).Resolve(override) = "") quit ..Fail(..#HTTP400BADREQUEST, "asOf must be YYYY-MM-DD or today")
	set asOf = ##class(HRCT.AsOf).Date(override)
	set statuses = $listbuild("Expired", "TooSoonToShip", "OkToShip", "NoExpiryDate")
	set lots = {}, units = {}, ptr = 0
	while $listnext(statuses, ptr, s) {
		do lots.%Set(s, 0, "number")
		do units.%Set(s, 0, "number")
	}
	set sql = "SELECT HRCT.AsOfExpiryStatus(expirationDate, ?) AS expiryStatus, quantity FROM SC_Data.ProductInventory WHERE quantity > 0"
	set rs = ##class(%SQL.Statement).%ExecDirect(, sql, asOf)
	if rs.%SQLCODE < 0 quit ..Fail(..#HTTP500INTERNALSERVERERROR, rs.%Message)
	while rs.%Next() {
		set s = rs.%Get("expiryStatus")
		do lots.%Set(s, lots.%Get(s) + 1, "number")
		do units.%Set(s, units.%Get(s) + rs.%Get("quantity"), "number")
	}
	quit ..Reply({"asOf":(asOf), "shipWindowDays":(##class(HRCT.AsOf).ShipWindowDays()), "lots":(lots), "units":(units)})
}

ClassMethod Python() As %Status
{
	set override = ..Param("asOf")
	if (override '= "") && (##class(HRCT.AsOf).Resolve(override) = "") quit ..Fail(..#HTTP400BADREQUEST, "asOf must be YYYY-MM-DD or today")
	quit ..Reply({}.%FromJSON(##class(HRCT.Py).Info(override)))
}

ClassMethod Today() As %Status
{
	quit ..Reply(##class(HRCT.Actions).Today())
}

/// The store orders due by the next ship day (<method>HRCT.Metrics.Packing</method>).
ClassMethod Packing() As %Status
{
	set override = ..Param("asOf")
	if (override '= "") && (##class(HRCT.AsOf).Resolve(override) = "") quit ..Fail(..#HTTP400BADREQUEST, "asOf must be YYYY-MM-DD or today")
	quit ..Reply(##class(HRCT.Metrics).Packing(override))
}

/// What ships if more units of the missing part arrive (<method>HRCT.Actions.WhatIf</method>).
ClassMethod WhatIf() As %Status
{
	set override = ..Param("asOf"), packs = ..Param("packs"), part = ..Param("part"), shipment = ..Param("shipment"), days = ..Param("days")
	if (override '= "") && (##class(HRCT.AsOf).Resolve(override) = "") quit ..Fail(..#HTTP400BADREQUEST, "asOf must be YYYY-MM-DD or today")
	if (packs '= "") && '$match(packs, "[0-9]{1,6}") quit ..Fail(..#HTTP400BADREQUEST, "packs must be a whole number, 0 to 999999")
	if (days '= "") && '$match(days, "[1-5]") quit ..Fail(..#HTTP400BADREQUEST, "days must be 1 to 5")
	set data = ##class(HRCT.Actions).WhatIf(override, +packs, part, shipment, $select(days = "":5, 1:+days))
	if '$isobject(data) quit ..Fail(..#HTTP404NOTFOUND, "No store order due by the next ship day waits for this part"_$select(shipment '= "":", or no shipment "_$extract(shipment, 1, 64)_" with it is on the way", 1:""))
	quit ..Reply(data)
}

ClassMethod CloseAction(uid As %String) As %Status
{
	if '$match(uid, "[A-Za-z0-9][A-Za-z0-9._-]{0,127}") quit ..Fail(..#HTTP404NOTFOUND, "Not an issue uid: "_uid)
	set body = ..Body()
	set note = $select($isobject(body):$zstrip(body.note, "<>W"), 1:"")
	if note = "" quit ..Fail(..#HTTP400BADREQUEST, "Send {""note"":""what was done""}")
	if $length(note) > 2000 quit ..Fail(..#HTTP400BADREQUEST, "The note is longer than 2000 characters")
	set result = ##class(HRCT.Actions).Close(uid, note, $username)
	if result.status '= 200 quit ..Fail(result.status_" "_$case(result.status, 400:"Bad Request", 404:"Not Found", 409:"Conflict", 502:"Bad Gateway", :"Internal Server Error"), result.message)
	quit ..Reply(result)
}

ClassMethod Tiles() As %Status
{
	quit ..Reply(##class(HRCT.Tiles).All())
}

ClassMethod Kpis() As %Status
{
	quit ..Reply(##class(HRCT.Tiles).KpiValues())
}

ClassMethod NextLot(item As %String) As %Status
{
	set override = ..Param("asOf")
	if (override '= "") && (##class(HRCT.AsOf).Resolve(override) = "") quit ..Fail(..#HTTP400BADREQUEST, "asOf must be YYYY-MM-DD or today")
	if '$match(item, "[A-Za-z0-9_.-]{1,64}") quit ..Fail(..#HTTP404NOTFOUND, "Unknown item")
	set site = ..Param("site")
	set result = ##class(HRCT.Metrics).NextLot(item, override, $select(site '= "":site, 1:"LOC-WARE-001"))
	if result.name = "" {
		set result.error = {"status":404, "message":("Unknown item "_item)}
		quit ..Reply(result, ..#HTTP404NOTFOUND)
	}
	if '$isobject(result.lot) {
		set result.error = {"status":404, "message":("No lot of "_item_" in stock with more than "_result.shipWindowDays_" days left")}
		quit ..Reply(result, ..#HTTP404NOTFOUND)
	}
	quit ..Reply(result)
}

/// Sam's call sheet for one supplier (<method>HRCT.Actions.CallSheet</method>).
ClassMethod Supplier(id As %String) As %Status
{
	if '$match(id, "[A-Za-z0-9_.-]{1,64}") quit ..Fail(..#HTTP404NOTFOUND, "Unknown supplier")
	set override = ..Param("asOf")
	if (override '= "") && (##class(HRCT.AsOf).Resolve(override) = "") quit ..Fail(..#HTTP400BADREQUEST, "asOf must be YYYY-MM-DD or today")
	set sheet = ##class(HRCT.Actions).CallSheet(id, override)
	if '$isobject(sheet) quit ..Fail(..#HTTP404NOTFOUND, "Unknown supplier "_id)
	quit ..Reply(sheet)
}

ClassMethod Weather() As %Status
{
	quit ..Reply(##class(HRCT.Weather.Forecast).Summary())
}

ClassMethod WeatherRefresh() As %Status
{
	set source = $zconvert(..Param("source"), "L")
	if (source '= "") && '$listfind($listbuild("auto", "open-meteo", "nws", "recorded", "fixture"), source) quit ..Fail(..#HTTP400BADREQUEST, "source must be auto, open-meteo, nws or recorded")
	quit ..Reply(##class(HRCT.Weather.Forecast).Refresh(source))
}

/// The as-of setting, the date in effect and the rules derived from it.
ClassMethod AsOfInfo() As %DynamicObject
{
	set window = ##class(HRCT.AsOf).ShipWindowDays()
	set info = {
		"setting":(##class(HRCT.AsOf).Setting()),
		"date":(##class(HRCT.AsOf).Date()),
		"default":(##class(HRCT.AsOf).#DEFAULT),
		"shipWindowDays":(window),
		"rules":{
			"Expired":"0 days left or fewer",
			"TooSoonToShip":("1 to "_window_" days left"),
			"OkToShip":("more than "_window_" days left")
		}
	}
	quit info
}

/// Expected rows (from the load report) and rows present, in total and per table, for the contest
/// dataset or (<var>key</var> "capacity") this application's own dataset.
ClassMethod DatasetState(Output tables As %DynamicArray, key As %String = "dataset") As %DynamicObject
{
	set tables = [], rows = 0, expected = 0, complete = 1, report = ""
	try { set report = {}.%FromJSON($get(^HRCT.Config(key), "{}")) } catch {}
	if $isobject(report) && $isobject(report.tables) {
		set iter = report.tables.%GetIterator()
		while iter.%GetNext(.k, .t) {
			set n = ##class(HRCT.Data.Loader).Count(t.table)
			set rows = rows + n, expected = expected + t.expected
			if n < t.expected set complete = 0
			do tables.%Push({"table":(t.table), "file":(t.file), "rows":(n), "expected":(t.expected)})
		}
	}
	set state = {"rows":(rows), "expected":(expected)}
	do state.%Set("loaded", complete && (expected > 0), "boolean")
	quit state
}

}
