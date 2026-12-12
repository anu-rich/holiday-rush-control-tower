Include %occInclude

/// The five tiles of Sam's page, one per question: do suppliers keep their dates, how much stock
/// expires, can the store orders due be packed, what do the baskets earn against the plan, and is
/// damp air coming.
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
	// what each tile's SCO Business KPI measures, in words
	set iter = result.tiles.%GetIterator()
	while iter.%GetNext(.k, .tile) {
		set label = ##class(HRCT.Actions).Definition(tile.kpi).label
		set tile.kpiLabel = $select(label '= "":label, 1:tile.kpi)
	}
	quit result
}

/// Deliveries against the date the supplier promised (the big number) and against the date that was
/// asked for (the bars): all six suppliers miss their own promise about equally often, so the
/// promise does not tell them apart; the date asked does.
ClassMethod Suppliers(asOf As %String) As %DynamicObject
{
	set data = ##class(HRCT.Metrics).Cached("Suppliers", asOf)
	set bars = [], iter = data.suppliers.%GetIterator()
	while iter.%GetNext(.k, .s) {
		// the unrounded share, so that the bar and the sentences round the same number
		set share = $select(s.delivered:(s.late * 100) / s.delivered, 1:0)
		set bar = {"label":(s.name), "value":(+$normalize(share, 4)), "note":(s.late_" of "_s.delivered_" late for the date asked; "_s.latePromised_" for the date promised")}
		do bar.%Set("flag", s.callLate, "boolean")
		do bars.%Push(bar)
		if share >= (data.callShare * 100) set out(-share, s.name) = $fnumber(share, ",", 1)
	}
	set names = "", count = 0, k = ""
	for {
		set k = $order(out(k))
		quit:k=""
		set name = ""
		for {
			set name = $order(out(k, name), 1, text)
			quit:name=""
			set count = count + 1, names = names_$select(names = "":"", 1:" and ")_name_" ("_text_" percent late)"
		}
	}
	set detail = $fnumber(data.onTimePct, ",", 1)_" percent arrived by the date we asked for"
	if count set detail = detail_"; there "_names_" "_$select(count = 1:"stands", 1:"stand")_" out"
	set detail = detail_"."
	quit {
		"id":"suppliers", "title":"Supplier deliveries on time",
		"value":(data.promisedOnTimePct), "unit":"%", "label":("kept the promised date ("_..N(data.delivered - data.latePromised)_" of "_..N(data.delivered)_" deliveries)"),
		"detail":(detail),
		"status":($select(data.latePct >= 20:"act", data.latePct >= 10:"watch", 1:"ok")),
		"barsLabel":"Late for the date asked, by supplier (percent)", "barsUnit":"%", "bars":(bars),
		"figures":{"delivered":(data.delivered), "late":(data.late), "early":(data.early), "onTime":(data.onTime), "latePct":(data.latePct), "onTimePct":(data.onTimePct),
			"latePromised":(data.latePromised), "latePromisedPct":(data.latePromisedPct), "promisedOnTimePct":(data.promisedOnTimePct)},
		"kpi":"HRCTSupplierLatePromisedPct", "how":"how.html#suppliers"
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

/// The store orders due by the next ship day: how many cannot be packed, and for which part.
ClassMethod Orders(asOf As %String) As %DynamicObject
{
	set data = ##class(HRCT.Metrics).Cached("StoreOrders", asOf), packing = ##class(HRCT.Metrics).Cached("Packing", asOf)
	set bars = [
		{"label":"Can be packed", "value":(packing.packable), "note":("USD "_$fnumber(packing.packableValue, ",", 2))},
		{"label":"Waiting for a part", "value":(packing.blocked), "note":("USD "_$fnumber(packing.blockedValue, ",", 2)), "flag":true}
	]
	set parts = "", missing = 0, iter = packing.parts.%GetIterator()
	while iter.%GetNext(.k, .part) {
		set missing = missing + part.missing
		if k < 2 set parts = parts_$select(parts = "":"", 1:" and ")_..N(part.missing)_" "_part.name
	}
	if packing.parts.%Size() > 2 set parts = parts_" and "_(packing.parts.%Size() - 2)_" more"
	if packing.blocked {
		set detail = "Missing: "_parts_"; USD "_$fnumber(packing.blockedValue, ",", 0)_" of baskets still to ship wait. "
	} else {
		set detail = "Stock covers every order due. "
	}
	set detail = detail_..N(data.orders)_" store "_$select(data.orders = 1:"order is", 1:"orders are")_" past the committed delivery date: "_..N(data.inTransit.orders)_" with carriers, "_..N(data.notShipped.orders)_" not shipped."
	quit {
		"id":"orders", "title":("Store orders due to ship by "_packing.shipDayName),
		"value":(packing.blocked), "unit":"", "label":("of "_..N(packing.due)_" cannot be packed"),
		"detail":(detail),
		"status":($select(packing.blocked >= 1:"act", data.orders >= 1:"watch", 1:"ok")),
		"barsLabel":("Store orders due to ship by "_packing.shipDayName_", "_##class(HRCT.Actions).Short(packing.shipDay)), "barsUnit":"orders", "bars":(bars),
		"figures":{"due":(packing.due), "packable":(packing.packable), "blocked":(packing.blocked), "blockedValue":(packing.blockedValue),
			"packableValue":(packing.packableValue), "missingUnits":(missing), "shipDay":(packing.shipDay), "lateToShip":(packing.late.orders),
			"orders":(data.orders), "value":(data.value), "inTransit":(data.inTransit.orders), "notShipped":(data.notShipped.orders), "etaPassed":(data.etaPassed), "dueThisWeek":(data.dueThisWeek.orders), "oldestCommitted":(data.oldestCommitted)},
		"kpi":"HRCTPartsBlocking", "how":"how.html#packing"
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
		quit {"id":"humidity", "title":"Damp air, next 72 hours", "value":"", "unit":"h", "label":"no forecast stored yet",
			"detail":"The forecast service has not stored readings yet.", "status":"watch", "series":[], "kpi":"HRCTHumidHours72h", "how":"how.html#humidity"}
	}
	set series = [], iter = data.hours.%GetIterator()
	while iter.%GetNext(.k, .h) { do series.%Push({"t":(h.local), "value":(h.rh)}) }
	set detail = data.windowHours_" h from "_##class(HRCT.Weather.Forecast).Local(data.start, 1)_". Peak "_data.maxRH_" percent"_$select(data.firstHumidLocal '= "":", damp from "_data.firstHumidLocal, 1:"")_". Source: "_data.sourceLabel_$select(data.fetchedLabel '= "":", "_data.fetchedLabel, 1:"")_"."
	quit {
		"id":"humidity", "title":"Damp air, next 72 hours",
		"value":(data.humidHours), "unit":"h", "label":("of "_data.windowHours_" h at "_data.threshold_" percent relative humidity or more"),
		"detail":(detail),
		"status":($select(data.humidHours >= data.minHours:"act", data.humidHours >= 1:"watch", 1:"ok")),
		"seriesLabel":"Relative humidity by hour (percent, US Eastern time)", "series":(series), "threshold":(data.threshold),
		"figures":{"humidHours":(data.humidHours), "maxRH":(data.maxRH), "source":(data.source), "fetchedAt":(data.fetchedAt), "start":(data.start), "hours":(data.hours.%Size())},
		"kpi":"HRCTHumidHours72h", "how":"how.html#humidity"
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
