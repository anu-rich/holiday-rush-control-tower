Include %occInclude

/// Sam's "today" list. Every line is one SCO issue:
/// <ul>
/// <li>five issue KPIs (kpi/*.json) on small cubes whose facts are the subjects of an action: parts
/// that store orders wait for, the distribution center (store orders to pack and chase, stock to
/// clear), suppliers to call, and baskets whose orders exceed the demand plan. SCO's per-minute task
/// raises one issue per subject and closes it when the subject no longer qualifies;</li>
/// <li>one external-event issue for damp weather, raised by <class>HRCT.Weather.Forecast</class>.</li>
/// </ul>
/// The list starts with what stops today's shipping: (1) store orders that cannot be packed, (2) late
/// store orders that can go today, (3) suppliers to call, (4) damp air, (5) stock, (6) the demand
/// plan; inside a group the larger amount comes first, and every amount says what it is. Of the suppliers
/// those whose overdue truck stops the next ship day come before the others.
/// Closing a line closes its SCO issue with the note as the
/// closing comment and records it in <class>HRCT.Data.Ack</class>; the action cubes read that record,
/// so the line is not raised again for the same day.
/// <p>SCO 1.7.3 raises an issue KPI's issue only once per record: after that issue is closed (by hand
/// or as no longer valid), the record never gets a new one, even when it meets the condition again.
/// <method>EnsureIssues</method> fills that gap with follow-up issues of the same shape (trigger type
/// KPI), which SCO's task then keeps open or closes like its own; a line whose issue was closed by
/// hand in SCO itself counts as handled, with SCO's resolution note.</p>
Class HRCT.Actions
{

/// Issue KPI : cube of its subjects : SC_Data table of the subjects.
Parameter KPIS = "HRCTPartsBlocking:HRCTBasketPlan:Product,HRCTStockToClear:HRCTSiteRisk:Location,HRCTSuppliersToCall:HRCTSupplierRisk:Supplier,HRCTOrdersToChase:HRCTSiteRisk:Location,HRCTBasketsAbovePlan:HRCTBasketPlan:Product";

/// Trigger of the external-event issue for damp weather.
Parameter HUMIDITY = "HRCTHumidity72h";

/// Overdue shipments with a missing part that its line names after the first one; the rest is counted.
Parameter OVERDUENAMED = 4;

/// The issue KPI names as a $LIST.
ClassMethod KpiList() As %List
{
	set list = ""
	for i = 1:1:$length(..#KPIS, ",") { set list = list_$listbuild($piece($piece(..#KPIS, ",", i), ":", 1)) }
	quit list
}

/// Cube (part 2) or SC_Data table (part 3) of an issue KPI's subjects.
ClassMethod Part(kpi As %String, part As %Integer) As %String [ Private ]
{
	for i = 1:1:$length(..#KPIS, ",") {
		set item = $piece(..#KPIS, ",", i)
		if $piece(item, ":", 1) = kpi return $piece(item, ":", part)
	}
	quit ""
}

/// Is this trigger one of this application's (an issue KPI or the damp-weather event)?
ClassMethod IsOurs(trigger As %String) As %Boolean
{
	quit (trigger = ..#HUMIDITY) || ($listfind(..KpiList(), trigger) > 0)
}

/// State of a subject for an issue KPI's cube: Open (raise an issue), Handled (closed with a note
/// for the as-of date) or None (nothing to do).
ClassMethod State(kpi As %String, objectId As %String) As %String
{
	set asOf = ##class(HRCT.AsOf).Date()
	if '..Qualifies(kpi, objectId, asOf) quit "None"
	if ##class(HRCT.Data.Ack).Handled(kpi, objectId, asOf) quit "Handled"
	quit "Open"
}

/// Does the subject need the action on the as-of date?
ClassMethod Qualifies(kpi As %String, objectId As %String, asOf As %String = "") As %Boolean
{
	if objectId = "" quit 0
	if kpi = "HRCTPartsBlocking" quit +##class(HRCT.Metrics).PartFact(objectId, "blocking")
	if kpi = "HRCTSuppliersToCall" quit +##class(HRCT.Metrics).SupplierFact(objectId, "call")
	if kpi = "HRCTStockToClear" quit +##class(HRCT.Metrics).SiteFact(objectId, "clear")
	if kpi = "HRCTOrdersToChase" quit +##class(HRCT.Metrics).SiteFact(objectId, "chase")
	if kpi = "HRCTBasketsAbovePlan" quit +##class(HRCT.Metrics).BasketFact(objectId, "above")
	quit 0
}

/// The list: {asOf, generatedAt, headline, headlineDetail, packing: {..., options: [...]}, totalAtRisk,
/// lines: [...], handled: [...]}. Each line has rank, group (1 to 6, see the class description), kpi, objectType,
/// objectId, title, text, money, moneyLabel, units, how, and issue {uid, severity, status} (null
/// while SCO has not raised it yet).
ClassMethod Today(asOf As %String = "") As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf)
	do ##class(HRCT.Metrics).Forget()
	set candidates = ..Candidates(asOf)
	do ..OpenIssues(.issues)
	do ..EnsureIssues(candidates, asOf, .issues)
	set seq = 0, iter = candidates.%GetIterator()
	while iter.%GetNext(.k, .line) {
		set seq = seq + 1
		if $isobject(line.handled) {
			set handled(seq) = line
			continue
		}
		if $data(issues(line.kpi, line.objectId), info) {
			set line.issue = {"uid":($listget(info, 1)), "severity":(+$listget(info, 2)), "status":($listget(info, 3))}
		} else {
			set line.issue = ""
		}
		set ranked(+line.group, +line.sub, -line.money, seq) = line
	}
	set packing = ##class(HRCT.Metrics).Cached("Packing", asOf)
	set result = {"asOf":(asOf), "generatedAt":($zdatetime($horolog, 3)), "lines":[], "handled":[], "links":{"supplierCall":(##class(HRCT.Setup).StreamlitUrl())}}
	set result.headline = ..Headline(packing, .detail), result.headlineDetail = detail
	set result.packing = {"shipDay":(packing.shipDay), "shipDayName":(packing.shipDayName), "due":(packing.due), "packable":(packing.packable),
		"blocked":(packing.blocked), "blockedValue":(packing.blockedValue), "packableWithMissing":(packing.packableWithMissing), "options":(..Options(packing))}
	set (rank, total) = 0, group = ""
	for {
		set group = $order(ranked(group))
		quit:group=""
		set sub = ""
		for {
			set sub = $order(ranked(group, sub))
			quit:sub=""
			set m = ""
			for {
				set m = $order(ranked(group, sub, m))
				quit:m=""
				set seq = ""
				for {
					set seq = $order(ranked(group, sub, m, seq), 1, line)
					quit:seq=""
					set rank = rank + 1, line.rank = rank, total = total + line.money
					if line.issue = "" do line.%Set("issue", "", "null")
					do line.%Remove("sub")
					do result.lines.%Push(line)
				}
			}
		}
	}
	set seq = ""
	for {
		set seq = $order(handled(seq), 1, line)
		quit:seq=""
		do line.%Remove("sub")
		do result.handled.%Push(line)
	}
	set result.totalAtRisk = ##class(HRCT.Metrics).Money(total)
	quit result
}

/// The sentence above everything else on Sam's page: how many of the store orders due to ship by
/// the ship day cannot be packed and what is missing. <var>detail</var> returns the trucks that can
/// bring the part (the overdue one, then the next one promised by the ship day) and, as the last
/// resort, who can deliver instead.
ClassMethod Headline(packing As %DynamicObject, Output detail As %String) As %String
{
	set detail = ""
	if 'packing.due quit "No store orders are due to ship by "_packing.shipDayName_"."
	if 'packing.blocked quit "All "_..N(packing.due)_" store orders due to ship by "_packing.shipDayName_" can be packed."
	set head = ..N(packing.blocked)_" of the "_..N(packing.due)_" store orders due to ship by "_packing.shipDayName_" cannot be packed: "_..MissingParts(packing.parts)_" are missing."
	set part = packing.parts.%Get(0), trucks = 0
	do ..Trucks(part, .overdue, .next)
	if $isobject(overdue) {
		set trucks = trucks + 1
		set detail = "Shipment "_overdue.short_" from "_overdue.supplierName_" carries "_..N(overdue.units)_" and was promised for "_..When(overdue.promised, packing.asOf)_": call them first. "
	}
	if $isobject(next) {
		set trucks = trucks + 1
		set detail = detail_"Shipment "_next.short_" from "_next.supplierName_" carries "_..N(next.units)_" and is promised for "_..When(next.promised, packing.asOf)
		if next.eta '= "" set detail = detail_" (carrier's ETA "_..Short(next.eta)_")"
		set detail = detail_". "
	}
	set detail = detail_..LastResort(part, packing, trucks)
	quit head
}

/// "50 Candy Canes (12 ct)", "3 Ribbon and 1,200 Cocoa" or "3 Ribbon, 1,200 Cocoa and 1 more part" for
/// parts with a name and the units missing.
ClassMethod MissingParts(parts As %DynamicArray) As %String
{
	set n = parts.%Size(), text = ""
	for i = 0:1:$select(n > 2:1, 1:n - 1) {
		set part = parts.%Get(i)
		set text = text_$select(i = 0:"", n = 2:" and ", 1:", ")_..N(part.missing)_" "_part.name
	}
	if n > 2 set text = text_" and "_(n - 2)_" more "_..Plural(n - 2, "part")
	quit text
}

/// The ways out that the first sentence names, for the what-if below it: the shipments (the overdue one,
/// then the next one promised by the ship day) and the supplier that can still deliver by the ship day.
/// [{shipment, short, supplierId, supplierName, units}]; shipment is null for the supplier.
ClassMethod Options(packing As %DynamicObject) As %DynamicArray
{
	set list = [], part = packing.parts.%Get(0)
	if '$isobject(part) quit list
	do ..Trucks(part, .overdue, .next)
	for ship = overdue, next {
		if '$isobject(ship) continue
		do list.%Push({"shipment":(ship.uid), "short":(ship.short), "supplierId":(ship.supplierId), "supplierName":(ship.supplierName), "units":(ship.units)})
	}
	set b = part.backup
	if $isobject(b) && b.inTime do list.%Push({"shipment":null, "short":"", "supplierId":(b.supplierId), "supplierName":(b.name), "units":(b.covers)})
	quit list
}

/// The what-if below the first sentence: <method>HRCT.Metrics.WhatIf</method>, with a "sentence" for every
/// ship day and, in "next", the first later ship day on which orders wait although all of the first
/// day's can ship. nextShortage.sentence names the truck that brings the part missing then. "" when
/// <method>HRCT.Metrics.WhatIf</method> has no answer.
ClassMethod WhatIf(asOf As %String = "", packs As %Integer = 0, productId As %String = "", shipmentId As %String = "", days As %Integer = 5) As %DynamicObject
{
	set data = ##class(HRCT.Metrics).WhatIf(asOf, packs, productId, shipmentId, days)
	if '$isobject(data) quit ""
	set data.next = "", (clear, last) = "", iter = data.days.%GetIterator()
	while iter.%GetNext(.k, .day) {
		set day.sentence = ..WhatIfSentence(day, data.shipment), last = day.shipDayName
		if k = 0 set clear = (day.packs > 0) && 'day.stillBlocked
		if (k = 0) || 'clear || (data.next '= "") || 'day.stillBlocked continue
		set data.next = "Next shortage if nothing else arrives: by "_day.shipDayName_" "_..N(day.stillBlocked)_" "_..Plural(day.stillBlocked, "order")_" "_$select(day.stillBlocked = 1:"waits", 1:"wait")_" for "_..MissingParts(day.stillMissing)_"."
	}
	if clear && (data.next = "") && (data.days.%Size() > 1) set data.next = "Then no order due by "_last_" waits."
	if $isobject(data.nextShortage) && $isobject(data.nextShortage.shipment) set data.nextShortage.sentence = ..NextTruck(data.nextShortage, data.asOf)
	quit data
}

/// "The overdue truck from North Pole Confections with 310 is 3 km away: call them to make sure. 8 more shipments
/// with 1,520 are promised by Thursday." for the shipment that brings the part of the next shortage.
/// <var>next</var> is "nextShortage" of <method>HRCT.Metrics.WhatIf</method>.
ClassMethod NextTruck(next As %DynamicObject, asOf As %String) As %String
{
	set ship = next.shipment, others = ..OtherTrucks(next)
	set text = "The "_$select(ship.overdue:"overdue ", 1:"")_"truck from "_ship.supplierName_" with "_..N(ship.units)
	if 'ship.overdue set text = text_", promised for "_..When(ship.promised, asOf)_","
	quit text_$select(ship.km = "":" has not reported its position", 1:" is "_..N(ship.km)_" km away")_": call them"_$select(others = "":". No other shipment with the part is promised by "_next.shipDayName_".", 1:" to make sure. "_others)
}

/// The other shipments with the part that runs short next, in the words of <method>MoreTrucks</method>: "8 more
/// shipments with 1,520 are promised by Thursday." "" when there are none.
ClassMethod OtherTrucks(next As %DynamicObject) As %String
{
	set overdue = 0, iter = next.others.overdue.%GetIterator()
	while iter.%GetNext(.k, .ship) { set overdue = overdue + 1, overdue(overdue) = ship }
	quit ..MoreTrucks(next.others.shipments, next.others.units, .overdue, next.shipDayName)
}

/// The call about the next shortage, as a step of the call sheet: the shipment, and why the part it brings
/// matters although no order due by the next ship day waits for it. <var>next</var> is the answer of
/// <method>HRCT.Metrics.NextShortage</method>, <var>part</var> the name of today's missing part; <var>too</var>
/// when the sheet starts with another shipment of the supplier.
ClassMethod NextStep(next As %DynamicObject, part As %String, asOf As %String, too As %Boolean = 0) As %String
{
	set ship = next.shipment
	set text = $select(too:"Ask about shipment "_ship.short_" too: ", 1:"Call "_ship.supplierName_" now about shipment "_ship.short_": ")_..N(ship.units)_" "_next.name_", promised for "_..When(ship.promised, asOf)
	if ship.overdue {
		set text = text_", "_ship.daysOverdue_" "_..Plural(ship.daysOverdue, "day")_" overdue"
	} elseif ship.eta '= "" {
		set text = text_", carrier's ETA "_..Short(ship.eta)
	}
	if ship.km '= "" set text = text_", last position "_..N(ship.km)_" km ("_..N(ship.miles)_" miles) from the warehouse"
	quit text_". "_..NextWhy(next, part)
}

/// "With enough Candy Canes (12 ct) here, this part runs short next: if nothing else arrives, by Thursday 6 store
/// orders wait for 15. 8 more shipments with 1,520 are promised by Thursday; a call about this one makes sure."
ClassMethod NextWhy(next As %DynamicObject, part As %String) As %String
{
	set others = ..OtherTrucks(next)
	set text = "With enough "_part_" here, this part runs short next: if nothing else arrives, by "_next.shipDayName_" "_..N(next.orders)_" store "_..Plural(next.orders, "order")_" "_$select(next.orders = 1:"waits", 1:"wait")_" for "_..N(next.missing)_". "
	if others = "" quit text_"No other shipment with it is promised by "_next.shipDayName_"."
	quit text_$extract(others, 1, *-1)_"; a call about this one makes sure."
}

/// "10 of the 23 waiting orders ship by Monday, USD 545; 13 wait for 30 Candy Canes (12 ct)." for one ship
/// day of the what-if.
ClassMethod WhatIfSentence(day As %DynamicObject, shipment As %DynamicObject) As %String
{
	set by = "by "_day.shipDayName, ships = day.ships.%Size(), out = day.displaced.%Size(), still = day.stillBlocked
	if 'day.blocked quit "No order due "_by_" waits."
	if 'day.packs {
		set text = ..N(day.blocked)_" "_..Plural(day.blocked, "order")_" due "_by_" "_$select(day.blocked = 1:"waits", 1:"wait")_", USD "_$fnumber(day.blockedValue, ",", 0)
		if $isobject(shipment) set text = "Shipment "_shipment.short_" cannot be here before "_..Short(shipment.earliest)_"; "_text
		quit text_"."
	}
	if 'still quit $select(day.blocked = 1:"The waiting order ships ", 1:"All "_..N(day.blocked)_" waiting orders ship ")_by_", USD "_$fnumber(day.shipsValue, ",", 0)_"."
	if 'ships {
		set text = "None of the "_..N(day.blocked)_" waiting orders can ship "_by
	} else {
		set text = ..N(ships)_" of the "_..N(day.blocked)_" waiting orders "_$select(ships = 1:"ships ", 1:"ship ")_by_", USD "_$fnumber(day.shipsValue, ",", 0)
	}
	set text = text_"; "_..N(still)_" "_$select(still = 1:"waits", 1:"wait")_" for "_..MissingParts(day.stillMissing)
	if out set text = text_", "_..N(out)_" of them because "_$select(out = 1:"an order ahead of it now ships", 1:"orders ahead of them now ship")
	quit text_"."
}

/// Every action that qualifies on the as-of date, with its text and money, handled or not.
ClassMethod Candidates(asOf As %String) As %DynamicArray
{
	set list = []
	set packing = ##class(HRCT.Metrics).Cached("Packing", asOf), iter = packing.parts.%GetIterator()
	while iter.%GetNext(.k, .part) {
		do list.%Push(..Mark(..BlockedLine(part, packing), asOf))
	}
	set stock = ##class(HRCT.Metrics).Cached("Stock", asOf), orders = ##class(HRCT.Metrics).Cached("StoreOrders", asOf)
	set iter = ##class(HRCT.Metrics).Cached("Sites", asOf).sites.%GetIterator()
	while iter.%GetNext(.k, .site) {
		if site.clear do list.%Push(..Mark(..StockLine(site, stock), asOf))
		if site.chase do list.%Push(..Mark(..OrdersLine(site, orders, packing), asOf))
	}
	set data = ##class(HRCT.Metrics).Cached("Suppliers", asOf), iter = data.suppliers.%GetIterator()
	while iter.%GetNext(.k, .supplier) {
		if supplier.call do list.%Push(..Mark(..SupplierLine(supplier, data), asOf))
	}
	set data = ##class(HRCT.Metrics).Cached("Baskets", asOf), iter = data.baskets.%GetIterator()
	while iter.%GetNext(.k, .basket) {
		if basket.above do list.%Push(..Mark(..PlanLine(basket, data), asOf))
	}
	set weather = ""
	try { set weather = ##class(HRCT.Weather.Forecast).Summary() } catch {}
	if $isobject(weather) && weather.alert {
		set line = ..HumidityLine(weather, stock)
		set info = ##class(HRCT.Data.Ack).Info(..#HUMIDITY, line.objectId, weather.eventKey)
		set line.handled = info
		do list.%Push(line)
	}
	quit list
}

/// Attach the "handled" note when the line was closed for the as-of date.
ClassMethod Mark(line As %DynamicObject, asOf As %String) As %DynamicObject [ Private ]
{
	set line.handled = ##class(HRCT.Data.Ack).Info(line.kpi, line.objectId, asOf)
	quit line
}

/// Open SCO issues of this application's triggers: issues(trigger, subject uid) = $lb(uid, severity, status).
ClassMethod OpenIssues(Output issues)
{
	kill issues
	set in = "", list = ..KpiList()_$listbuild(..#HUMIDITY), ptr = 0
	while $listnext(list, ptr, kpi) { set in = in_$select(in = "":"", 1:",")_"'"_kpi_"'" }
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, triggerObjectId, impactedObjectId, severity, status FROM SC_Data.Issue WHERE triggerObjectId IN ("_in_")")
	while rs.%Next() {
		if $zconvert(rs.%Get("status"), "L") = "closed" continue
		set trigger = rs.%Get("triggerObjectId"), subject = rs.%Get("impactedObjectId")
		if (trigger = "") || (subject = "") || $data(issues(trigger, subject)) continue
		set issues(trigger, subject) = $listbuild(rs.%Get("uid"), rs.%Get("severity"), rs.%Get("status"))
	}
}

/// Give every open line an open SCO issue (see the class description). <var>issues</var> is the
/// result of <method>OpenIssues</method> and is reloaded when something changed.
ClassMethod EnsureIssues(candidates As %DynamicArray, asOf As %String, ByRef issues)
{
	set changed = 0, asked = ""
	set iter = candidates.%GetIterator()
	while iter.%GetNext(.k, .line) {
		if $isobject(line.handled) || $data(issues(line.kpi, line.objectId)) continue
		try {
			if line.kpi = ..#HUMIDITY {
				if ..EnsureHumidityIssue(line) set changed = 1
			} else {
				set closed = ..ClosedByHand(line.kpi, line.objectId, .note)
				if closed '= "" {
					do ##class(HRCT.Data.Ack).Record(line.kpi, line.objectId, asOf, $select(note '= "":note, 1:"Closed in SCO"), closed, "SCO")
					set line.handled = ##class(HRCT.Data.Ack).Info(line.kpi, line.objectId, asOf)
					do ..RefreshSubject(line.kpi, line.objectId)
				} else {
					set found = 0
					if '$listfind(asked, line.kpi) {
						set asked = asked_$listbuild(line.kpi)
						do ..RaiseIssues(0, line.kpi)
						kill issues
						do ..OpenIssues(.issues)
						set found = $data(issues(line.kpi, line.objectId))
					}
					if 'found {
						set sc = ..FollowUp(line, asOf)
						set changed = 1
					}
				}
			}
		} catch {
		}
	}
	if changed {
		kill issues
		do ..OpenIssues(.issues)
	}
}

/// The damp-weather issue of the current forecast event: created by the forecast service, opened
/// again if a drier forecast closed it earlier the same day, handled if someone closed it in SCO.
ClassMethod EnsureHumidityIssue(line As %DynamicObject) As %Boolean [ Private ]
{
	set uid = "HRCT-HUMID-"_line.facts.eventKey
	set rs = ##class(HRCT.Util.SQL).Run("SELECT status, resolutionType, resolutionNote FROM SC_Data.Issue WHERE uid = ?", uid)
	if 'rs.%Next() {
		do ##class(HRCT.Weather.Forecast).SyncIssue()
		quit 1
	}
	if $zconvert(rs.%Get("status"), "L") '= "closed" quit 0
	if ##class(HRCT.Weather.Forecast).ClosedByForecast(uid) {
		// a forecast for another day closed it; this forecast shows the event again
		set sc = ..Reopen(uid)
		if $$$ISOK(sc) do ##class(HRCT.Weather.Forecast).ClosedByForecast(uid, 0)
		quit $$$ISOK(sc)
	}
	if ($zconvert(rs.%Get("resolutionType"), "L") = "manual") && '##class(HRCT.Data.Ack).Recorded(uid) {
		set note = rs.%Get("resolutionNote")
		do ##class(HRCT.Data.Ack).Record(line.kpi, line.objectId, line.facts.eventKey, $select(note '= "":note, 1:"Closed in SCO"), uid, "SCO")
		set line.handled = ##class(HRCT.Data.Ack).Info(line.kpi, line.objectId, line.facts.eventKey)
		quit 0
	}
	quit $$$ISOK(..Reopen(uid))
}

/// uid of the newest issue of this KPI and subject that was closed by hand in SCO without going
/// through this application, or "". <var>note</var> returns its resolution note.
ClassMethod ClosedByHand(kpi As %String, objectId As %String, Output note As %String) As %String
{
	set note = ""
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, status, resolutionType, resolutionNote FROM SC_Data.Issue WHERE triggerObjectId = ? AND impactedObjectId = ? ORDER BY %ID DESC", kpi, objectId)
	while rs.%Next() {
		if $zconvert(rs.%Get("status"), "L") '= "closed" continue
		if $zconvert(rs.%Get("resolutionType"), "L") '= "manual" continue
		if ##class(HRCT.Data.Ack).Recorded(rs.%Get("uid")) continue
		set note = rs.%Get("resolutionNote")
		return rs.%Get("uid")
	}
	quit ""
}

/// Raise the follow-up issue of a line for the as-of date (uid HRCT-kpi-subject-date) through SCO's
/// Data API, with the fields SCO's own issue task uses; open it again when an as-of change closed it.
ClassMethod FollowUp(line As %DynamicObject, asOf As %String) As %Status
{
	set uid = "HRCT-"_line.kpi_"-"_line.objectId_"-"_asOf
	set status = ##class(HRCT.Util.SQL).Value("", "SELECT status FROM SC_Data.Issue WHERE uid = ?", uid)
	if status '= "" {
		if $zconvert(status, "L") '= "closed" quit $$$OK
		quit ..Reopen(uid)
	}
	set def = ..Definition(line.kpi)
	set body = {
		"uid":(uid), "description":($extract(def.description, 1, 128)), "triggerType":"KPI",
		"triggerObjectId":(line.kpi), "impactedObjectType":(def.baseObject), "impactedObjectId":(line.objectId),
		"severity":(+def.defaultIssueSeverity), "status":"open"
	}
	set code = ##class(HRCT.Util.SCORest).Call("POST", ##class(HRCT.Util.SCORest).Prefix()_"/scdata/v1/issues", body.%ToJSON(), .response, .error)
	if (code = 200) || (code = 201) quit $$$OK
	quit $$$ERROR($$$GeneralError, "Follow-up issue "_uid_": HTTP "_code_" "_error_" "_$extract(response, 1, 300))
}

/// Open a closed issue again through SCO's Data API (and clear its old resolution type when SCO
/// accepts that).
ClassMethod Reopen(uid As %String) As %Status
{
	set path = ##class(HRCT.Util.SCORest).Prefix()_"/scdata/v1/issues/"_uid
	set code = ##class(HRCT.Util.SCORest).Call("PATCH", path, {"status":"open", "resolutionType":""}.%ToJSON(), .response, .error)
	if (code = 200) || (code = 204) quit $$$OK
	set code = ##class(HRCT.Util.SCORest).Call("PATCH", path, {"status":"open"}.%ToJSON(), .response, .error)
	if (code = 200) || (code = 204) quit $$$OK
	quit $$$ERROR($$$GeneralError, "Reopening issue "_uid_": HTTP "_code_" "_error_" "_$extract(response, 1, 300))
}

/// The KPI definition (kpi/name.json) as a dynamic object.
ClassMethod Definition(kpi As %String) As %DynamicObject
{
	set def = {}
	try {
		set stream = ##class(%Stream.FileCharacter).%New()
		set stream.TranslateTable = "UTF8"
		$$$ThrowOnError(stream.LinkToFile(##class(HRCT.Setup).Home()_"kpi/"_kpi_".json"))
		set def = {}.%FromJSON(stream)
	} catch {
	}
	quit def
}

/// Ask SCO to update the issues of every issue KPI (or of one), as its per-minute task does.
ClassMethod RaiseIssues(verbose As %Boolean = 0, only As %String = "") As %Status
{
	set sc = $$$OK, list = $select(only '= "":$listbuild(only), 1:..KpiList()), ptr = 0
	set path = ##class(HRCT.Util.SCORest).Prefix()_"/scbi/v1/kpiissues"
	while $listnext(list, ptr, kpi) {
		set code = ##class(HRCT.Util.SCORest).Call("POST", path, {"kpi":(kpi)}.%ToJSON(), .response, .error)
		if verbose write "  issues for ", kpi, ": HTTP ", code, " ", $extract(response, 1, 200), !
		if (code '= 200) && (code '= 201) {
			set sc = $$$ADDSC(sc, $$$ERROR($$$GeneralError, kpi_": HTTP "_code_" "_error_" "_$extract(response, 1, 300)))
		}
	}
	quit sc
}

/// Close a line: close its SCO issue with the note as the comment, record the note and update the
/// subject's fact in the action cube. Returns {status, message, ...} with an HTTP-like status.
ClassMethod Close(uid As %String, note As %String, user As %String = "") As %DynamicObject
{
	set rs = ##class(HRCT.Util.SQL).Run("SELECT triggerObjectId, impactedObjectId, status FROM SC_Data.Issue WHERE uid = ?", uid)
	if 'rs.%Next() quit {"status":404, "message":("No SCO issue with uid "_uid)}
	set kpi = rs.%Get("triggerObjectId"), objectId = rs.%Get("impactedObjectId"), status = rs.%Get("status")
	if '..IsOurs(kpi) quit {"status":400, "message":("Issue "_uid_" was not raised by this application")}
	if $zconvert(status, "L") = "closed" quit {"status":409, "message":("Issue "_uid_" is already closed")}
	set path = ##class(HRCT.Util.SCORest).Prefix()_"/scbi/v1/closeissue/"_uid
	set code = ##class(HRCT.Util.SCORest).Call("POST", path, {"comment":(note)}.%ToJSON(), .response, .error)
	if code '= 200 quit {"status":502, "message":("SCO did not close the issue: HTTP "_code_" "_error_" "_$extract(response, 1, 300))}
	// read the issue back: only a stored "closed" status counts
	set after = ##class(HRCT.Util.SQL).Value("", "SELECT status FROM SC_Data.Issue WHERE uid = ?", uid)
	if $zconvert(after, "L") '= "closed" quit {"status":502, "message":("SCO answered "_code_" but issue "_uid_" is still "_after)}
	if kpi = ..#HUMIDITY {
		set day = ##class(HRCT.Weather.Forecast).EventKeyOf(uid)
	} else {
		set day = ##class(HRCT.AsOf).Date()
	}
	set sc = ##class(HRCT.Data.Ack).Record(kpi, objectId, day, note, uid, user)
	if $$$ISERR(sc) quit {"status":500, "message":("Issue closed in SCO, but the note was not stored: "_$system.Status.GetErrorText(sc))}
	do ..RefreshSubject(kpi, objectId)
	quit {"status":200, "uid":(uid), "kpi":(kpi), "objectId":(objectId), "day":(day), "note":(note), "sco":(response)}
}

/// Update one subject's fact in its action cube (after a close), so SCO sees the new state.
ClassMethod RefreshSubject(kpi As %String, objectId As %String)
{
	do ##class(HRCT.Metrics).Forget()
	set cube = ..Part(kpi, 2), table = ..Part(kpi, 3)
	if (cube = "") || (table = "") quit
	try {
		set id = ##class(HRCT.Util.SQL).Value("", "SELECT %ID FROM SC_Data."_table_" WHERE uid = ?", objectId)
		set sc = $$$ERROR($$$GeneralError, "no fact")
		if id '= "" {
			try { set sc = ##class(%DeepSee.Utils).%ProcessFact(cube, id) } catch ex { set sc = ex.AsStatus() }
		}
		if $$$ISERR(sc) set sc = ##class(%DeepSee.Utils).%BuildCube(cube, 0, 0)
		// SCO's KPI values and the Streamlit pages are answered from IRIS BI's result cache, kept under the cube's name in upper case
		do ##class(%DeepSee.Query.Engine).%ClearCache($zconvert(cube, "U"))
	} catch {
	}
}

// ------------------------------------------------------------------ line texts

/// The shipments on the way that are named for a part store orders wait for (they come sorted from
/// <method>HRCT.Metrics.Packing</method>: overdue ones first, then by promised date, the nearer one
/// first). <var>overdue</var>: the first overdue one. <var>next</var>: the first one that is not
/// overdue and is promised by the ship day. <var>more</var> and <var>moreUnits</var>: the other
/// shipments promised by the ship day, overdue or not. <var>later</var>: those promised after it.
/// <var>overdueToo</var>(1..n): the overdue ones among the others (see <method>MoreTrucks</method>).
ClassMethod Trucks(part As %DynamicObject, Output overdue, Output next, Output more, Output moreUnits, Output later, Output overdueToo)
{
	kill overdueToo
	set (overdue, next) = "", (more, moreUnits, later, overdueToo) = 0
	if '$isobject(part.shipments) quit
	set iter = part.shipments.%GetIterator()
	while iter.%GetNext(.k, .ship) {
		if ship.overdue && '$isobject(overdue) {
			set overdue = ship
		} elseif ('ship.overdue) && ship.byShipDay && '$isobject(next) {
			set next = ship
		} elseif ship.overdue || ship.byShipDay {
			set more = more + 1, moreUnits = moreUnits + ship.units
			if ship.overdue set overdueToo = overdueToo + 1, overdueToo(overdueToo) = ship
		} else {
			set later = later + 1
		}
	}
}

/// The other shipments promised by the ship day, from the answer of <method>Trucks</method>: "4 more
/// shipments with 747 are promised by Monday." An overdue one is not promised any more, it is named: "5 more
/// shipments with 1,168: 4 of them overdue (a4d7b9fc from Golden Oven Bakery with 430, ...), 1 promised by
/// Tuesday."
ClassMethod MoreTrucks(more As %Integer, units As %Numeric, ByRef overdueToo, shipDayName As %String) As %String
{
	if 'more quit ""
	set text = ..N(more)_" more "_..Plural(more, "shipment")_" with "_..N(units), late = +$get(overdueToo)
	if 'late quit text_" "_$select(more = 1:"is", 1:"are")_" promised by "_shipDayName_"."
	set names = "", named = $select(late > ..#OVERDUENAMED:..#OVERDUENAMED, 1:late)
	for i = 1:1:named {
		set ship = overdueToo(i)
		set names = names_$select(i = 1:"", 1:", ")_ship.short_" from "_ship.supplierName_" with "_..N(ship.units)
	}
	if late > named set names = names_" and "_..N(late - named)_" more"
	set text = text_": "_$select(late < more:..N(late)_" of them overdue", more = 1:"overdue", 1:"all overdue")_" ("_names_")"
	if late < more set text = text_", "_..N(more - late)_" promised by "_shipDayName
	quit text_"."
}

/// "shipment a4d7b9fc from Golden Oven Bakery with 430, promised for today, carrier's ETA Dec 13,
/// 98 km (61 miles) away" (<var>from</var> 0 leaves the supplier out).
ClassMethod Truck(ship As %DynamicObject, asOf As %String = "", from As %Boolean = 1) As %String
{
	set text = "shipment "_ship.short_$select(from:" from "_ship.supplierName, 1:"")_" with "_..N(ship.units)_", promised for "_..When(ship.promised, asOf)
	if ship.eta '= "" set text = text_", carrier's ETA "_..Short(ship.eta)
	if ship.km '= "" set text = text_", "_..N(ship.km)_" km ("_..N(ship.miles)_" miles) away"
	quit text
}

/// "today" for the as-of date, else "Dec 9".
ClassMethod When(date As %String, asOf As %String = "") As %String [ CodeMode = expression ]
{
$select((date '= "") && (date = asOf):"today", 1:..Short(date))
}

/// What to do when no truck brings the part: the supplier that can deliver the missing units, and the
/// last day to order them. <var>trucks</var> is the number of trucks named before it (0, 1 or 2).
ClassMethod LastResort(part As %DynamicObject, packing As %DynamicObject, trucks As %Integer = 0) As %String
{
	set b = part.backup
	if '$isobject(b) quit "No other supplier with spare capacity can deliver "_part.name_" within "_##class(HRCT.Metrics).#BACKUPLEADDAYS_" days."
	set amount = $select(b.covers < part.missing:..N(b.covers)_" of the "_..N(part.missing), 1:..N(b.covers))
	if 'b.inTime {
		quit "No other supplier can deliver by "_packing.shipDayName_". The earliest is "_b.name_": "_amount_" on "_b.arrivesName_", "_..Short(b.arrives)_", for USD "_..Usd(b.cost)_"."
	}
	set lead = $select(trucks = 2:"Last resort, if neither will be here by "_packing.shipDayName, trucks = 1:"Last resort, if it will not be here by "_packing.shipDayName, 1:"No shipment with it is promised by "_packing.shipDayName)
	quit lead_": "_b.name_" can deliver "_amount_" in "_b.leadTimeDays_" "_..Plural(b.leadTimeDays, "day")_" for USD "_..Usd(b.cost)_..OrderBy(b, packing.asOf)_"."
}

/// "; order by Saturday", or "; order today" when that is the as-of date: the last day on which an order
/// to the backup supplier still arrives by the ship day. "" when it is too late for that.
ClassMethod OrderBy(backup As %DynamicObject, asOf As %String) As %String [ CodeMode = expression ]
{
$select(backup.orderBy = "":"", backup.orderBy = asOf:"; order today", 1:"; order by "_backup.orderByName)
}

/// Group 1: store orders that cannot be packed because a part is short, one line per part.
ClassMethod BlockedLine(part As %DynamicObject, packing As %DynamicObject) As %DynamicObject [ Private ]
{
	set day = packing.shipDayName_", "_..Short(packing.shipDay)
	set text = ..N(packing.due)_" store "_..Plural(packing.due, "order")_" "_$select(packing.due = 1:"is", 1:"are")_" due to ship by "_day_"; stock covers "_..N(packing.packable)_". "
	set text = text_..N(part.orders)_" cannot be packed: the orders due need "_..N(part.needed)_" "_part.name_", "_..N(part.usable)_" can ship, "_..N(part.missing)_" are missing. "
	do ..Trucks(part, .overdue, .next, .more, .moreUnits, .later, .overdueToo)
	set supplier = "", trucks = 0
	if $isobject(overdue) {
		set supplier = overdue.supplierId, trucks = trucks + 1
		set text = text_"Overdue: "_..Truck(overdue, packing.asOf)_": call them first. "
	}
	if $isobject(next) {
		set trucks = trucks + 1
		if supplier = "" set supplier = next.supplierId
		set text = text_$select($isobject(overdue):"Next: ", 1:"On the way: ")_..Truck(next, packing.asOf)_". "
	}
	if more set text = text_..MoreTrucks(more, moreUnits, .overdueToo, packing.shipDayName)_" "
	if 'trucks && 'more set text = text_$select(later:"No shipment with this part is promised by "_packing.shipDayName_". ", 1:"No shipment with this part is on the way. ")
	set line = {
		"kpi":"HRCTPartsBlocking", "kind":"blocked", "group":1, "objectType":"Product", "objectId":(part.productId),
		"title":(..N(part.orders)_" store "_..Plural(part.orders, "order")_" "_$select(part.orders = 1:"waits", 1:"wait")_" for "_..N(part.missing)_" "_part.name),
		"text":($zstrip(text, ">W")), "backup":(..LastResort(part, packing, trucks)), "callSupplier":(supplier),
		"money":(part.value), "moneyLabel":"baskets still to ship in the store orders that wait",
		"units":(part.missing), "how":"how.html#packing",
		"facts":{"shipDay":(packing.shipDay), "due":(packing.due), "packable":(packing.packable), "blocked":(part.orders),
			"usable":(part.usable), "needed":(part.needed), "missing":(part.missing), "shipments":(part.shipments)}
	}
	if $isobject(part.backup) { set line.facts.backup = part.backup } else { do line.facts.%Set("backup", "", "null") }
	quit line
}

/// Group 5: stock. What must leave today comes first, then the other ship-first lots with the last day
/// of each ("X 810 by Monday; Y 190 by Tuesday"), then what can no longer go to stores.
ClassMethod StockLine(site As %DynamicObject, stock As %DynamicObject) As %DynamicObject [ Private ]
{
	set (now, soon, lastDay, dayName) = "", (nowLots, soonLots, days) = 0, iter = stock.shipFirstLots.%GetIterator()
	while iter.%GetNext(.k, .lot) {
		set what = lot.name_" "_..N(lot.units)
		if lot.today {
			set nowLots = nowLots + 1, now = now_$select(now = "":"", 1:", ")_what
		} else {
			// the lots come in the order of their expiration dates: those with the same last day are together
			set soonLots = soonLots + 1, soon = soon_$select(soon = "":"", lot.lastDay = lastDay:", ", 1:" by "_dayName_"; ")_what
			if lot.lastDay '= lastDay set days = days + 1, lastDay = lot.lastDay, dayName = lot.lastDayName
		}
	}
	// the last of these days stands in front of the list already; with more than one, each lot gets its own
	if days > 1 set soon = soon_" by "_dayName
	set text = ""
	if nowLots {
		set text = "Ship "_$select(nowLots = 1:"this lot", 1:"these "_nowLots_" lots")_" today; on "_stock.shipDayName_" no store takes "_$select(nowLots = 1:"it", 1:"them")_" (USD "_$fnumber(stock.shipToday.value, ",", 0)_" at purchase value): "_now_". "
	}
	if soonLots {
		set text = text_"Ship "_soonLots_" "_$select(nowLots:"more", 1:..Plural(soonLots, "lot"))_" by "_dayName_", before "_$select(soonLots = 1:"it leaves", 1:"they leave")_" the "_stock.shipWindowDays_"-day window: "_soon_". "
	}
	if site.expiredLots {
		set text = text_..N(site.expiredLots)_" "_..Plural(site.expiredLots, "lot")_" ("_..N(site.expiredUnits)_" units) have expired: pull them from the pick faces. "
	}
	if site.windowLots {
		set share = $select(stock.totalUnits:(site.windowUnits * 100) / stock.totalUnits, 1:0)
		set text = text_..N(site.windowLots)_" "_..Plural(site.windowLots, "lot")_" ("_..N(site.windowUnits)_" units, "_$fnumber(share, ",", 1)_" percent of stock) expire within "_stock.shipWindowDays_" days and can no longer go to stores. "
	}
	set text = text_"USD "_$fnumber(site.clearValue, ",", 0)_" of stock, at purchase value, can no longer go to stores."
	set title = ""
	if nowLots set title = "Ship "_nowLots_" "_..Plural(nowLots, "lot")_" today"
	if soonLots set title = title_$select(title = "":"Ship "_soonLots_" "_..Plural(soonLots, "lot"), 1:" and "_soonLots_" more")_" by "_dayName
	if site.expiredLots set title = title_$select(title = "":"Pull ", 1:"; pull ")_..N(site.expiredLots)_" expired "_..Plural(site.expiredLots, "lot")
	if title = "" set title = ..N(site.windowLots)_" "_..Plural(site.windowLots, "lot")_" can no longer go to stores"
	set line = {
		"kpi":"HRCTStockToClear", "kind":"stock", "group":5, "objectType":"Location", "objectId":(site.id),
		"title":(title), "text":(text),
		"money":(site.clearValue), "moneyLabel":"can no longer go to stores: expired lots and lots too close to expiry, at purchase value",
		"units":(site.expiredUnits + site.windowUnits), "how":"how.html#stock",
		"facts":{"expiredLots":(site.expiredLots), "expiredUnits":(site.expiredUnits), "expiredValue":(site.expiredValue),
			"windowLots":(site.windowLots), "windowUnits":(site.windowUnits), "windowValue":(site.windowValue),
			"windowPct":(stock.windowPct), "shipFirstLots":(stock.shipFirstLots), "shipToday":(stock.shipToday)}
	}
	if nowLots set line.money = stock.shipToday.value, line.moneyLabel = "at stake today: stock that must ship today, at purchase value"
	quit line
}

/// Group 2: late store orders. The ones that can be packed go today; the ones on trucks are chased.
ClassMethod OrdersLine(site As %DynamicObject, orders As %DynamicObject, packing As %DynamicObject) As %DynamicObject [ Private ]
{
	set carriers = "", iter = orders.byCarrier.%GetIterator()
	while iter.%GetNext(.k, .c) { set carriers = carriers_$select(carriers = "":"", 1:", ")_c.name_" "_c.orders }
	set late = packing.late, text = ""
	if late.orders {
		set text = ..N(late.orders)_" store "_..Plural(late.orders, "order")_" "_$select(late.orders = 1:"is", 1:"are")_" past the committed ship date with goods still to pack (USD "_$fnumber(late.value, ",", 0)_"); "
		set text = text_$select(late.packable = late.orders:"stock covers "_$select(late.orders = 1:"it", 1:"all "_..N(late.orders)), 1:"stock covers "_..N(late.packable)_" of them")_$select(late.packable:": pack "_$select(late.packable = 1:"it", 1:"them")_" today. ", 1:". ")
	}
	if orders.inTransit.orders {
		set text = text_..N(orders.inTransit.orders)_" "_..Plural(orders.inTransit.orders, "order")_" past the committed delivery date "_$select(orders.inTransit.orders = 1:"is", 1:"are")_" with carriers ("_carriers_")"
		if orders.etaPassed set text = text_", "_..N(orders.etaPassed)_" of them already past the carrier's ETA"
		set text = text_": chase them. "
	}
	if orders.notShipped.orders {
		set text = text_..N(orders.notShipped.orders)_" "_$select(orders.notShipped.orders = 1:"has", 1:"have")_" no shipment yet. "
	}
	if orders.oldestCommitted '= "" set text = text_"The oldest was due "_..Short(orders.oldestCommitted)_"."
	if late.packable && orders.inTransit.orders {
		set title = "Pack the "_..N(late.packable)_" late store "_..Plural(late.packable, "order")_" today; chase "_..N(orders.inTransit.orders)_" that are on trucks"
	} elseif late.packable {
		set title = "Pack the "_..N(late.packable)_" late store "_..Plural(late.packable, "order")_" today"
	} else {
		set title = "Chase "_..N(orders.orders)_" store "_..Plural(orders.orders, "order")_" past the committed delivery date"
	}
	quit {
		"kpi":"HRCTOrdersToChase", "kind":"orders", "group":2, "objectType":"Location", "objectId":(site.id),
		"title":(title), "text":($zstrip(text, ">W")),
		"money":(orders.value), "moneyLabel":"store orders past the committed delivery date",
		"units":(orders.orders), "how":"how.html#orders",
		"facts":{"orders":(orders.orders), "inTransit":(orders.inTransit), "notShipped":(orders.notShipped),
			"byCarrier":(orders.byCarrier), "etaPassed":(orders.etaPassed), "oldestCommitted":(orders.oldestCommitted),
			"lateToShip":(late)}
	}
}

/// Group 3: a supplier to call. One whose overdue shipment holds up store orders comes first.
ClassMethod SupplierLine(supplier As %DynamicObject, data As %DynamicObject) As %DynamicObject [ Private ]
{
	set items = "", n = 0, iter = supplier.items.%GetIterator()
	while iter.%GetNext(.k, .item) {
		set n = n + 1
		quit:n>2
		set items = items_$select(items = "":"", 1:" and ")_..N(item.units)_" "_item.name
	}
	set period = ..Range(data.dueFrom, data.dueTo), text = "", held = supplier.blocking.%Size(), next = supplier.nextShortage
	if held {
		set h = supplier.blocking.%Get(0)
		set text = "Shipment "_h.short_" with "_..N(h.units)_" "_h.name_" was promised for "_..Short(h.promised)_" and has not arrived; "_..N(h.orders)_" store "_..Plural(h.orders, "order")_" "_$select(h.orders = 1:"waits", 1:"wait")_" for the part. "
	}
	if supplier.carrying.%Size() {
		set h = supplier.carrying.%Get(0)
		if held {
			set text = text_"Its shipment "_h.short_" with "_..N(h.units)_" more is promised for "_..When(h.promised, data.asOf)_". "
		} else {
			set text = text_"Its shipment "_h.short_" with "_..N(h.units)_" "_h.name_" is promised for "_..When(h.promised, data.asOf)_$select(h.eta '= "":" (carrier's ETA "_..Short(h.eta)_")", 1:"")_"; "_..N(h.orders)_" store "_..Plural(h.orders, "order")_" "_$select(h.orders = 1:"waits", 1:"wait")_" for the part: ask about it. "
		}
	}
	if $isobject(next) {
		set ship = next.shipment
		set text = text_$select(held:"Its shipment ", 1:"Shipment ")_ship.short_" with "_..N(ship.units)_" "_next.name_$select(ship.overdue:" was promised for "_..Short(ship.promised)_" and has not arrived", 1:" is promised for "_..When(ship.promised, data.asOf))
		if ship.km '= "" set text = text_"; it is "_..N(ship.km)_" km away"
		set text = text_". "_..NextWhy(next, ##class(HRCT.Metrics).Cached("Packing", data.asOf).parts.%Get(0).name)_" "
	}
	set share = $select(supplier.delivered:(supplier.late * 100) / supplier.delivered, 1:0)
	set text = text_..N(supplier.late)_" of "_..N(supplier.delivered)_" deliveries arrived more than "_data.lateHours_" h after the requested time ("_$fnumber(share, ",", 1)_" percent)."
	if supplier.dueOrders {
		set text = text_" "_..N(supplier.dueOrders)_" open purchase "_..Plural(supplier.dueOrders, "order")_" "_$select(supplier.dueOrders = 1:"is", 1:"are")_" due "_period
		if items '= "" set text = text_", including "_items
		set text = text_"."
	}
	quit {
		"kpi":"HRCTSuppliersToCall", "kind":"supplier", "group":3, "sub":($select(held:0, 1:1)), "objectType":"Supplier", "objectId":(supplier.id),
		"title":("Call "_supplier.name), "text":(text), "backup":(..BackupText(supplier)), "callSupplier":(supplier.id),
		"money":(supplier.dueValue), "moneyLabel":("open purchase orders due "_period),
		"units":(supplier.dueUnits), "how":"how.html#suppliers",
		"facts":{"delivered":(supplier.delivered), "late":(supplier.late), "latePct":(supplier.latePct),
			"onTimePct":(supplier.onTimePct), "promisedOnTimePct":(supplier.promisedOnTimePct),
			"dueOrders":(supplier.dueOrders), "dueValue":(supplier.dueValue), "dueUnits":(supplier.dueUnits),
			"dueFrom":(data.dueFrom), "dueTo":(data.dueTo), "items":(supplier.items),
			"backupCalls":(supplier.backupCalls), "noBackup":(supplier.noBackup), "blocking":(supplier.blocking), "carrying":(supplier.carrying)}
	}
}

/// "If they cannot confirm: ..." with the two backup suppliers that can cover the most units.
ClassMethod BackupText(supplier As %DynamicObject) As %String
{
	set calls = supplier.backupCalls
	if '$isobject(supplier.items) || 'supplier.items.%Size() quit ""
	if '$isobject(calls) || 'calls.%Size() quit "No other supplier has spare capacity for these parts within "_##class(HRCT.Metrics).#BACKUPLEADDAYS_" days: ask "_supplier.name_" for firm delivery dates."
	set first = calls.%Get(0)
	set text = "If they cannot confirm: "_first.name_" can cover "_..N(first.units)_" units of "_..N(first.parts)_" "_..Plural(first.parts, "part")_" within "_first.leadTimeDays_" "_..Plural(first.leadTimeDays, "day")
	if calls.%Size() > 1 {
		set second = calls.%Get(1)
		set text = text_", "_second.name_" "_..N(second.units)_" units of "_..N(second.parts)_" "_..Plural(second.parts, "part")
	}
	quit text_"."
}

/// Sam's call sheet for one supplier: its delivery record against the requested and the promised
/// date, its overdue shipments that store orders wait for, its truck with the part that runs short next, the
/// purchase orders due, the backup suppliers and what to do, with the SCO issue of its "Today" line when it has one.
/// {asOf, dueFrom, dueTo, lateHours, callShare, backupLeadDays, supplier: {...}, decision: {call,
/// headline, steps: [...]}, line: {kpi, issue, handled} or null}, or "" for an unknown supplier.
ClassMethod CallSheet(supplierId As %String, asOf As %String = "") As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf)
	set data = ##class(HRCT.Metrics).Cached("Suppliers", asOf), supplier = ""
	set iter = data.suppliers.%GetIterator()
	while iter.%GetNext(.k, .s) {
		if s.id = supplierId set supplier = s
	}
	if '$isobject(supplier) quit ""
	set period = ..Range(data.dueFrom, data.dueTo), steps = [], name = supplier.name, packing = ##class(HRCT.Metrics).Cached("Packing", asOf)
	set share = $select(supplier.delivered:(supplier.late * 100) / supplier.delivered, 1:0)
	set record = ..N(supplier.late)_" of "_..N(supplier.delivered)_" deliveries arrived more than "_data.lateHours_" h after the requested time ("_$fnumber(share, ",", 1)_" percent)."
	set due = ..N(supplier.dueOrders)_" open purchase "_..Plural(supplier.dueOrders, "order")_" due "_period_" (USD "_$fnumber(supplier.dueValue, ",", 0)_", "_..N(supplier.dueUnits)_" units)"
	set held = supplier.blocking.%Size(), next = supplier.nextShortage
	// an overdue shipment that store orders wait for: the first thing to ask about
	set iter = supplier.blocking.%GetIterator()
	while iter.%GetNext(.k, .h) {
		set step = "Call "_name_" now about shipment "_h.short_": "_..N(h.units)_" "_h.name_", promised for "_..Short(h.promised)_", "_h.daysOverdue_" "_..Plural(h.daysOverdue, "day")_" overdue"
		if h.km '= "" set step = step_", last position "_..N(h.km)_" km ("_..N(h.miles)_" miles) from the warehouse"
		set step = step_". "_..N(h.orders)_" store "_..Plural(h.orders, "order")_" due to ship by "_h.shipDayName_" "_$select(h.orders = 1:"waits", 1:"wait")_" for "_..N(h.missing)_" "_h.name_"."
		do steps.%Push(step)
		if $data(seen(h.productId)) continue
		set seen(h.productId) = ""
		set b = h.backup
		if $isobject(b) && b.inTime {
			set amount = $select(b.covers < h.missing:..N(b.covers)_" of the "_..N(h.missing), 1:..N(b.covers))
			do steps.%Push("Last resort, if no shipment with "_h.name_" will be here by "_h.shipDayName_", call "_b.name_" ("_..Record(b)_"): it can deliver "_amount_" in "_b.leadTimeDays_" "_..Plural(b.leadTimeDays, "day")_" for USD "_..Usd(b.cost)_..OrderBy(b, asOf)_".")
		} elseif $isobject(b) {
			set amount = $select(b.covers < h.missing:..N(b.covers)_" of the "_..N(h.missing), 1:..N(b.covers))
			do steps.%Push("No other supplier can deliver "_h.name_" by "_h.shipDayName_": ask "_name_" for a firm arrival time. The earliest other supplier is "_b.name_" ("_..Record(b)_"): "_amount_" on "_b.arrivesName_", "_..Short(b.arrives)_", for USD "_..Usd(b.cost)_".")
		} else {
			do steps.%Push("No other supplier with spare capacity can deliver "_h.name_" within "_data.backupLeadDays_" days: ask "_name_" for a firm arrival time.")
		}
	}
	// its truck brings the part that runs short next
	if $isobject(next) do steps.%Push(..NextStep(next, packing.parts.%Get(0).name, asOf, held > 0))
	set named = held || $isobject(next)
	if supplier.callLate {
		do steps.%Push($select(named:"Also confirm the ", 1:"Call "_name_" now: confirm the ")_due_". "_record)
		set iter = supplier.backupCalls.%GetIterator()
		while iter.%GetNext(.k, .call) {
			set first = call.items.%Get(0)
			do steps.%Push("If "_name_" cannot confirm, call "_call.name_" ("_..Record(call)_"): it can cover "_..N(call.units)_" units of "_..N(call.parts)_" "_..Plural(call.parts, "part")_" within "_call.leadTimeDays_" "_..Plural(call.leadTimeDays, "day")_", starting with "_..N(first.covers)_" "_first.name_".")
		}
		if supplier.noBackup.%Size() {
			set names = "", units = 0, iter = supplier.noBackup.%GetIterator()
			while iter.%GetNext(.k, .item) { set names = names_$select(names = "":"", 1:", ")_item.name, units = units + item.units }
			do steps.%Push("No other supplier can deliver "_names_" ("_..N(units)_" units) within "_data.backupLeadDays_" days: ask "_name_" for firm dates.")
		}
	} elseif named && supplier.dueOrders {
		do steps.%Push("Also confirm the "_due_". "_record)
	} elseif named {
		do steps.%Push("Nothing else is due from "_name_" "_period_". "_record)
	} elseif supplier.dueOrders {
		do steps.%Push("No call needed: "_$fnumber(share, ",", 1)_" percent of its deliveries were late, under the "_(data.callShare * 100)_" percent threshold, and none of its overdue shipments holds up a store order due by "_packing.shipDayName_". "_..N(supplier.dueOrders)_" "_..Plural(supplier.dueOrders, "order")_" "_$select(supplier.dueOrders = 1:"is", 1:"are")_" due "_period_" (USD "_$fnumber(supplier.dueValue, ",", 0)_").")
	} else {
		do steps.%Push("Nothing is due from "_name_" "_period_". "_record)
	}
	// a shipment that is not overdue and can still bring a part store orders wait for: the second
	// thing to ask in a call, a note for a supplier that gets none
	if supplier.carrying.%Size() {
		set all = [], iter = steps.%GetIterator()
		while iter.%GetNext(.k, .step) {
			do all.%Push(step)
			if k > 0 continue
			set ships = supplier.carrying.%GetIterator()
			while ships.%GetNext(.j, .h) {
				quit:j>1
				set step = $select(supplier.call:"Ask about shipment "_h.short_" too: ", 1:"On the way, shipment "_h.short_": ")_..N(h.units)_" "_h.name_", promised for "_..When(h.promised, asOf)
				if h.eta '= "" set step = step_", carrier's ETA "_..Short(h.eta)
				if h.km '= "" set step = step_", "_..N(h.km)_" km ("_..N(h.miles)_" miles) from the warehouse"
				set step = step_". "_..N(h.orders)_" store "_..Plural(h.orders, "order")_" due to ship by "_h.shipDayName_" "_$select(h.orders = 1:"waits", 1:"wait")_" for "_..N(h.missing)_" "_h.name
				do all.%Push(step_..Cover(h))
			}
		}
		set steps = all
	}
	set headline = $select(supplier.call:"Call "_name_" today", supplier.dueOrders:"No call needed", 1:"Nothing due")
	set decision = {"headline":(headline), "steps":(steps)}
	do decision.%Set("call", supplier.call, "boolean")
	set sheet = {"asOf":(asOf), "dueFrom":(data.dueFrom), "dueTo":(data.dueTo), "period":(period), "lateHours":(data.lateHours), "callShare":(data.callShare), "backupLeadDays":(data.backupLeadDays), "supplier":(supplier), "decision":(decision)}
	// the line's SCO issue, open or handled today
	do ..OpenIssues(.issues)
	set handled = ##class(HRCT.Data.Ack).Info("HRCTSuppliersToCall", supplierId, asOf)
	if $data(issues("HRCTSuppliersToCall", supplierId), info) || $isobject(handled) {
		set line = {"kpi":"HRCTSuppliersToCall", "issue":null, "handled":null}
		if $data(info) set line.issue = {"uid":($listget(info, 1)), "severity":(+$listget(info, 2)), "status":($listget(info, 3))}
		if $isobject(handled) set line.handled = handled
		set sheet.line = line
	} else {
		do sheet.%Set("line", "", "null")
	}
	quit sheet
}

/// The end of the call sheet's step about a shipment on the way: "; this shipment would cover them." when it
/// carries enough units and can be here by the ship day. One that is too far away for that covers nothing:
/// "; at 800 km of road a day this shipment cannot be here before Dec 16." Nothing is said of one that
/// carries too few, or that the carrier itself expects after the ship day.
ClassMethod Cover(ship As %DynamicObject) As %String
{
	if ship.earliest ] ship.shipDay quit "; at "_##class(HRCT.Metrics).#TRUCKDAYKM_" km of road a day this shipment cannot be here before "_..Short(ship.earliest)_"."
	if (ship.units < ship.missing) || (ship.eta ] ship.shipDay) quit "."
	quit "; this shipment would cover them."
}

ClassMethod PlanLine(basket As %DynamicObject, data As %DynamicObject) As %DynamicObject [ Private ]
{
	set period = ..Range(data.planFrom, data.planTo)
	set text = ..N(basket.booked)_" units are already booked to ship "_period_", but the demand plan has "_$fnumber(basket.planned, ",", 0)_". "
	set text = text_"Tell the planner: parts bought to plan will run short."
	quit {
		"kpi":"HRCTBasketsAbovePlan", "kind":"plan", "group":6, "objectType":"Product", "objectId":(basket.id),
		"title":("Raise the demand plan for "_basket.name), "text":(text),
		"money":(basket.atRisk), "moneyLabel":"orders booked above the plan, at the basket price",
		"units":(basket.booked - basket.planned), "how":"how.html#plan",
		"facts":{"booked":(basket.booked), "planned":(basket.planned), "price":(basket.price), "planFrom":(data.planFrom), "planTo":(data.planTo)}
	}
}

ClassMethod HumidityLine(weather As %DynamicObject, stock As %DynamicObject) As %DynamicObject [ Private ]
{
	set text = "Relative humidity of "_weather.threshold_" percent or more is forecast for "_weather.humidHours_" of the next "_weather.windowHours_" hours"
	set text = text_" (peak "_weather.maxRH_" percent"_$select(weather.firstHumidLocal '= "":", damp from "_weather.firstHumidLocal, 1:"")_"). "
	set text = text_..N(stock.sensitive.units)_" units of cookies, candy and snacks that can still ship are exposed; move them away from the dock doors. "
	set text = text_"Source: "_weather.sourceLabel_$select(weather.fetchedLabel '= "":", "_weather.fetchedLabel, 1:"")_"."
	quit {
		"kpi":(..#HUMIDITY), "kind":"humidity", "group":4, "objectType":"Location", "objectId":(weather.locationId),
		"title":("Damp air for "_weather.humidHours_" h: move soft goods away from the dock doors"), "text":(text),
		"money":(stock.sensitive.value), "moneyLabel":"cookies, candy and snacks in the building that can still ship, at purchase value",
		"units":(stock.sensitive.units), "how":"how.html#humidity",
		"facts":{"humidHours":(weather.humidHours), "maxRH":(weather.maxRH), "source":(weather.source), "eventKey":(weather.eventKey)}
	}
}

/// An amount for a sentence: "132" or "1,974.58".
ClassMethod Usd(value As %Numeric) As %String [ CodeMode = expression ]
{
$select(+value = (+value \ 1):$fnumber(+value, ","), 1:$fnumber(+value, ",", 2))
}

/// "on time for 94 percent of the dates asked, 56 percent of its own promises" for a supplier entry
/// with onTimePct and promisedOnTimePct.
ClassMethod Record(supplier As %DynamicObject) As %String [ CodeMode = expression ]
{
"on time for "_$fnumber(supplier.onTimePct, ",", 0)_" percent of the dates asked, "_$fnumber(supplier.promisedOnTimePct, ",", 0)_" percent of its own promises"
}

/// Number with thousands separators.
ClassMethod N(value As %Numeric) As %String [ CodeMode = expression ]
{
$fnumber(+value, ",")
}

ClassMethod Plural(count As %Numeric, word As %String) As %String [ CodeMode = expression ]
{
$select(+count = 1:word, 1:word_"s")
}

/// "Dec 12" for 2026-12-12.
ClassMethod Short(date As %String) As %String
{
	set h = ##class(HRCT.Util.SQL).Day(date)
	if h = "" quit date
	quit $piece($zdate(h, 5), ",", 1)
}

/// "Dec 12-18" or "Dec 12-Jan 8".
ClassMethod Range(from As %String, to As %String) As %String
{
	set a = ..Short(from), b = ..Short(to)
	if $piece(a, " ", 1) = $piece(b, " ", 1) quit a_"-"_$piece(b, " ", 2)
	quit a_"-"_b
}

}
