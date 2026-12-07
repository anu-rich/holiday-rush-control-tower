Include %occInclude

/// The five tiles of Sam's page, one per question: are suppliers on time, how much stock expires,
/// which store orders are late, what do the baskets earn against the plan, and is damp air coming.
/// Each tile carries its exact figures (from <class>HRCT.Metrics</class>), a small series to draw,
/// a status (ok, watch, act), the SCO Business KPI that measures the same thing, and a link to the
/// explanation of how it is computed.
Class HRCT.Tiles
{

/// {asOf, tiles: [suppliers, stock, orders, baskets, humidity]}.
ClassMethod All(asOf As %String = "") As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf)
	do ##class(HRCT.Metrics).Forget()
	set result = {"asOf":(asOf), "tiles":[]}
	do result.tiles.%Push(..Suppliers(asOf))
	do result.tiles.%Push(..Stock(asOf))
	do result.tiles.%Push(..Orders(asOf))
	do result.tiles.%Push(..Baskets(asOf))
	do result.tiles.%Push(..Humidity())
	quit result
}

ClassMethod Suppliers(asOf As %String) As %DynamicObject
{
	set data = ##class(HRCT.Metrics).Cached("Suppliers", asOf)
	set bars = [], worst = "", worstPct = -1
	set iter = data.suppliers.%GetIterator()
	while iter.%GetNext(.k, .s) {
		set bar = {"label":(s.name), "value":(s.latePct), "note":(s.late_" of "_s.delivered_" late")}
		do bar.%Set("flag", s.call, "boolean")
		do bars.%Push(bar)
		set share = $select(s.delivered:(s.late * 100) / s.delivered, 1:0)
		if share > worstPct set worstPct = share, worst = s.name
	}
	quit {
		"id":"suppliers", "title":"Supplier on-time vs requested",
		"value":(data.onTimePct), "unit":"%", "label":"of deliveries on time or early",
		"detail":(..N(data.late)_" of "_..N(data.delivered)_" deliveries arrived more than "_data.lateHours_" h after the requested time. Worst: "_worst_" ("_$fnumber(worstPct, ",", 1)_" percent late)."),
		"status":($select(data.latePct >= 20:"act", data.latePct >= 10:"watch", 1:"ok")),
		"barsLabel":"Late deliveries by supplier (percent)", "barsUnit":"%", "bars":(bars),
		"figures":{"delivered":(data.delivered), "late":(data.late), "early":(data.early), "onTime":(data.onTime), "latePct":(data.latePct), "onTimePct":(data.onTimePct)},
		"kpi":"HRCTSupplierLatePct", "how":"how.html#suppliers"
	}
}

ClassMethod Stock(asOf As %String) As %DynamicObject
{
	set data = ##class(HRCT.Metrics).Cached("Stock", asOf), b = data.bands
	set bars = [
		{"label":"Expired", "value":(b.expired.units), "note":(b.expired.lots_" lots")},
		{"label":("1 to "_data.shipWindowDays_" days"), "value":(b.window.units), "note":(b.window.lots_" lots")},
		{"label":((data.shipWindowDays + 1)_" to "_(data.shipWindowDays + data.shipFirstDays)_" days"), "value":(b.shipFirst.units), "note":(b.shipFirst.lots_" lots")},
		{"label":("More than "_(data.shipWindowDays + data.shipFirstDays)_" days"), "value":(b.later.units), "note":(b.later.lots_" lots")}
	]
	do bars.%Get(0).%Set("flag", 1, "boolean"), bars.%Get(1).%Set("flag", 1, "boolean")
	quit {
		"id":"stock", "title":"Stock that expires within 21 days",
		"value":(data.windowPct), "unit":"%", "label":"of units in stock",
		"detail":(..N(b.window.units)_" of "_..N(data.totalUnits)_" units in "_b.window.lots_" lots are too close to expiry to ship to stores; "_..N(b.expired.units)_" units ("_$fnumber($select(data.totalUnits:(b.expired.units * 100) / data.totalUnits, 1:0), ",", 1)_" percent) have already expired."),
		"status":($select(data.windowPct >= 40:"act", data.windowPct >= 20:"watch", 1:"ok")),
		"barsLabel":"Units by days left", "barsUnit":"units", "bars":(bars),
		"figures":{"totalUnits":(data.totalUnits), "totalValue":(data.totalValue), "windowUnits":(b.window.units), "windowLots":(b.window.lots), "windowValue":(b.window.value), "windowPct":(data.windowPct), "expiredUnits":(b.expired.units), "expiredLots":(b.expired.lots), "expiredValue":(b.expired.value), "expiredPct":(data.expiredPct), "shipFirstUnits":(b.shipFirst.units), "shipFirstLots":(b.shipFirst.lots)},
		"kpi":"HRCTExpiringUnitsPct", "how":"how.html#stock"
	}
}

ClassMethod Orders(asOf As %String) As %DynamicObject
{
	set data = ##class(HRCT.Metrics).Cached("StoreOrders", asOf)
	set bars = [], iter = data.byCarrier.%GetIterator()
	while iter.%GetNext(.k, .c) { do bars.%Push({"label":(c.name), "value":(c.orders), "note":("USD "_$fnumber(c.value, ",", 2))}) }
	if data.notShipped.orders do bars.%Push({"label":"Not shipped", "value":(data.notShipped.orders), "note":("USD "_$fnumber(data.notShipped.value, ",", 2)), "flag":true})
	quit {
		"id":"orders", "title":"Store orders past the committed date",
		"value":(data.orders), "unit":"", "label":"store orders not delivered on time",
		"detail":("USD "_$fnumber(data.value, ",", 2)_" of orders; "_data.inTransit.orders_" in transit, "_data.notShipped.orders_" not shipped. "_data.dueThisWeek.orders_" more are due in the next 7 days."),
		"status":($select(data.orders >= 50:"act", data.orders >= 1:"watch", 1:"ok")),
		"barsLabel":"Late store orders by carrier", "barsUnit":"orders", "bars":(bars),
		"figures":{"orders":(data.orders), "value":(data.value), "inTransit":(data.inTransit.orders), "notShipped":(data.notShipped.orders), "etaPassed":(data.etaPassed), "dueThisWeek":(data.dueThisWeek.orders), "oldestCommitted":(data.oldestCommitted)},
		"kpi":"HRCTLateStoreOrders", "how":"how.html#orders"
	}
}

ClassMethod Baskets(asOf As %String) As %DynamicObject
{
	set data = ##class(HRCT.Metrics).Cached("Baskets", asOf)
	set bars = [], above = "", iter = data.baskets.%GetIterator()
	while iter.%GetNext(.k, .b) {
		set bar = {"label":(b.name), "value":(b.revenue), "note":(..N(b.booked)_" booked / "_$fnumber(b.planned, ",", 0)_" planned, next 28 days")}
		do bar.%Set("flag", b.above, "boolean")
		do bars.%Push(bar)
		if b.above set above = above_$select(above = "":"", 1:", ")_b.name
	}
	set detail = "Next 28 days: "_..N(data.bookedUnits)_" of "_$fnumber(data.plannedUnits, ",", 0)_" planned units booked ("_$fnumber(data.coveragePct, ",", 1)_" percent)."
	if above '= "" set detail = detail_" Orders above plan: "_above_"."
	quit {
		"id":"baskets", "title":"Revenue by basket vs demand plan",
		"value":(data.revenue), "unit":"USD", "label":"revenue of store orders to date",
		"detail":(detail),
		"status":($select(above '= "":"watch", 1:"ok")),
		"barsLabel":"Revenue by basket (USD)", "barsUnit":"USD", "bars":(bars),
		"figures":{"revenue":(data.revenue), "plannedUnits":(data.plannedUnits), "bookedUnits":(data.bookedUnits), "plannedValue":(data.plannedValue), "bookedValue":(data.bookedValue), "coveragePct":(data.coveragePct), "planFrom":(data.planFrom), "planTo":(data.planTo)},
		"kpi":"HRCTBasketRevenue", "how":"how.html#plan"
	}
}

ClassMethod Humidity() As %DynamicObject
{
	set data = ""
	try { set data = ##class(HRCT.Weather.Forecast).Summary() } catch {}
	if '$isobject(data) || 'data.available {
		quit {"id":"humidity", "title":"Damp air in the next 48 h", "value":"", "unit":"h", "label":"no forecast stored yet",
			"detail":"The forecast service has not stored readings yet.", "status":"watch", "series":[], "kpi":"HRCTHumidHours48h", "how":"how.html#humidity"}
	}
	set series = [], iter = data.hours.%GetIterator()
	while iter.%GetNext(.k, .h) { do series.%Push({"t":(h.local), "value":(h.rh)}) }
	set detail = "Peak "_data.maxRH_" percent"_$select(data.firstHumidLocal '= "":", damp from "_data.firstHumidLocal, 1:"")_". Source: "_data.sourceLabel_$select(data.fetchedLabel '= "":", "_data.fetchedLabel, 1:"")_"."
	quit {
		"id":"humidity", "title":"Damp air in the next 48 h",
		"value":(data.humidHours), "unit":"h", "label":("of the next "_data.windowHours_" h at "_data.threshold_" percent relative humidity or more"),
		"detail":(detail),
		"status":($select(data.humidHours >= data.minHours:"act", data.humidHours >= 1:"watch", 1:"ok")),
		"seriesLabel":"Relative humidity by hour (percent, US Eastern time)", "series":(series), "threshold":(data.threshold),
		"figures":{"humidHours":(data.humidHours), "maxRH":(data.maxRH), "source":(data.source), "fetchedAt":(data.fetchedAt), "start":(data.start), "hours":(data.hours.%Size())},
		"kpi":"HRCTHumidHours48h", "how":"how.html#humidity"
	}
}

/// SCO Business KPI values of this application, read through SCO's Analytics API:
/// {kpis: [{name, label, status, value, details}]}.
ClassMethod KpiValues() As %DynamicObject
{
	set result = {"kpis":[]}
	set dir = ##class(HRCT.Setup).Home()_"kpi/"
	set files = ##class(%ResultSet).%New("%File:FileSet")
	do files.Execute(dir, "*.json", "Name", 0)
	while files.Next() {
		set name = $piece(##class(%File).GetFilename(files.Get("Name")), ".json", 1)
		set entry = {"name":(name)}
		set code = ##class(HRCT.Util.SCORest).Call("GET", ##class(HRCT.Util.SCORest).Prefix()_"/scbi/v1/kpi/values/"_name, , .body, .error)
		set entry.httpStatus = +code
		try {
			set answer = {}.%FromJSON(body)
			if $isobject(answer.values) && answer.values.%Size() {
				set first = answer.values.%Get(0)
				set entry.value = first.value, entry.details = first.details
			}
			set entry.answer = answer
		} catch {
			set entry.error = $extract(body, 1, 300)_" "_error
		}
		do result.kpis.%Push(entry)
	}
	quit result
}

ClassMethod N(value As %Numeric) As %String [ CodeMode = expression ]
{
$fnumber(+value, ",")
}

}
