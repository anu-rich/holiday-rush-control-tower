/// Sam's list: which lines appear, in which order, and the states of the action cubes.
Class HRCT.Test.ActionsTest Extends %UnitTest.TestCase
{

Method TestCandidates()
{
	set list = ##class(HRCT.Actions).Candidates("2026-12-11")
	set iter = list.%GetIterator()
	while iter.%GetNext(.k, .line) {
		if line.kind = "humidity" continue
		set seen(line.kpi, line.objectId) = line.money
	}
	do $$$AssertEquals($get(seen("HRCTPartsBlocking", "PART001")), 1974.58, "23 store orders wait for candy canes, USD 1,974.58")
	do $$$AssertEquals($get(seen("HRCTSuppliersToCall", "SUP-0003")), 39985, "call Cocoa Ridge Chocolatiers: its overdue truck carries them")
	do $$$AssertEquals($get(seen("HRCTStockToClear", "LOC-WARE-001")), 19700.5, "stock that must ship today, USD 19,700.50")
	do $$$AssertEquals($get(seen("HRCTSuppliersToCall", "SUP-0002")), 56785, "call Golden Oven Bakery")
	do $$$AssertEquals($get(seen("HRCTSuppliersToCall", "SUP-0005")), 54180, "call Prairie Crunch Snacks")
	do $$$AssertEquals($get(seen("HRCTOrdersToChase", "LOC-WARE-001")), 9643.11, "chase 89 store orders")
	do $$$AssertEquals($get(seen("HRCTBasketsAbovePlan", "PROD006")), 629.79, "raise the plan for Fireside Snack Box")
	do $$$AssertEquals($get(seen("HRCTSuppliersToCall", "SUP-0001")), 36542.5, "call North Pole Confections: on time, but its overdue truck brings the part that runs short next")
	do $$$AssertNotTrue($data(seen("HRCTSuppliersToCall", "SUP-0006")), "Ribbon & Box Packaging is on time")
}

Method TestTodayStartsWithWhatStopsShipping()
{
	set today = ##class(HRCT.Actions).Today()
	do $$$AssertTrue(today.lines.%Size() >= 7, "at least seven lines")
	set (previous, money) = "", ordered = 1, iter = today.lines.%GetIterator()
	while iter.%GetNext(.k, .line) {
		if line.group < previous set ordered = 0
		if (line.group = previous) && (line.kind '= "supplier") && (line.money > money) set ordered = 0
		set previous = line.group, money = line.money
		do $$$AssertNotEquals(line.title, "", "line "_line.rank_" has a title")
		do $$$AssertNotEquals(line.moneyLabel, "", "line "_line.rank_" says what its amount is")
	}
	do $$$AssertTrue(ordered, "lines are in the order of the groups, the larger amount first inside a group")
	do $$$AssertEquals(today.lines.%Get(0).kpi, "HRCTPartsBlocking", "store orders that cannot be packed come first")
	do $$$AssertEquals(today.lines.%Get(0).title, "23 store orders wait for 50 Candy Canes (12 ct)")
	do $$$AssertEquals(today.lines.%Get(1).kpi, "HRCTOrdersToChase", "then the late store orders")
	do $$$AssertEquals(today.lines.%Get(2).objectId, "SUP-0003", "then the calls, the supplier with the overdue truck first")
	do $$$AssertEquals(today.lines.%Get(3).objectId_" "_today.lines.%Get(4).objectId_" "_today.lines.%Get(5).objectId, "SUP-0002 SUP-0005 SUP-0001", "then the larger amount first")
	do $$$AssertEquals(today.headline, "23 of the 140 store orders due to ship by Monday cannot be packed: 50 Candy Canes (12 ct) are missing.")
	do $$$AssertEquals(today.headlineDetail, "Shipment d9882c88 from Cocoa Ridge Chocolatiers carries 440 and was promised for Dec 9: call them first. Shipment a4d7b9fc from Golden Oven Bakery carries 430 and is promised for today (carrier's ETA Dec 13). Last resort, if neither will be here by Monday: North Pole Confections can deliver 50 in 2 days for USD 132; order by Saturday.")
}

Method TestHeadline()
{
	set packing = {"shipDayName":"Monday", "due":12, "blocked":0, "packable":12, "packableWithMissing":12, "parts":[]}
	do $$$AssertEquals(##class(HRCT.Actions).Headline(packing, .detail), "All 12 store orders due to ship by Monday can be packed.")
	do $$$AssertEquals(detail, "")
	set packing = {"shipDayName":"Tuesday", "due":0, "blocked":0, "parts":[]}
	do $$$AssertEquals(##class(HRCT.Actions).Headline(packing), "No store orders are due to ship by Tuesday.")
	set packing = {"shipDayName":"Monday", "due":9, "blocked":4, "packable":5, "packableWithMissing":8, "parts":[
		{"name":"Ribbon", "missing":3, "shipments":[], "backup":null}, {"name":"Cocoa", "missing":1200, "shipments":[], "backup":null},
		{"name":"Tins", "missing":2, "shipments":[], "backup":null}]}
	do $$$AssertEquals(##class(HRCT.Actions).Headline(packing, .detail), "4 of the 9 store orders due to ship by Monday cannot be packed: 3 Ribbon, 1,200 Cocoa and 1 more part are missing.")
	do $$$AssertEquals(detail, "No other supplier with spare capacity can deliver Ribbon within 7 days.")
	// nobody can deliver by the ship day: the earliest supplier, and that it is too late
	set part = {"name":"Ribbon", "missing":62, "shipments":[], "backup":{"name":"North Pole Confections", "covers":62, "leadTimeDays":2, "cost":163.68, "inTime":false, "arrives":"2026-12-16", "arrivesName":"Wednesday"}}
	set packing = {"shipDayName":"Tuesday", "due":151, "blocked":28, "packable":123, "parts":[(part)]}
	do $$$AssertEquals(##class(HRCT.Actions).LastResort(part, packing), "No other supplier can deliver by Tuesday. The earliest is North Pole Confections: 62 on Wednesday, Dec 16, for USD 163.68.")
	do $$$AssertEquals(##class(HRCT.Actions).When("2026-12-11", "2026-12-11"), "today")
	do $$$AssertEquals(##class(HRCT.Actions).When("2026-12-09", "2026-12-11"), "Dec 9")
	do $$$AssertEquals(##class(HRCT.Actions).Usd(132), "132")
	do $$$AssertEquals(##class(HRCT.Actions).Usd(1974.58), "1,974.58")
}

/// The sentences of the what-if under the first sentence.
Method TestWhatIfSentences()
{
	set data = ##class(HRCT.Actions).WhatIf("2026-12-11", 20), day = data.days.%Get(0)
	do $$$AssertEquals(day.sentence, "10 of the 23 waiting orders ship by Monday, USD 545; 13 wait for 30 Candy Canes (12 ct).")
	do $$$AssertEquals(data.next, "", "the sentence itself says what is missing")
	set data = ##class(HRCT.Actions).WhatIf("2026-12-11", 50)
	do $$$AssertEquals(data.days.%Get(0).sentence, "All 23 waiting orders ship by Monday, USD 1,975.")
	do $$$AssertEquals(data.next, "Next shortage if nothing else arrives: by Tuesday 5 orders wait for 12 Candy Canes (12 ct).")
	set data = ##class(HRCT.Actions).WhatIf("2026-12-11", , , "d9882c88")
	do $$$AssertEquals(data.next, "Next shortage if nothing else arrives: by Thursday 6 orders wait for 15 Gingerbread Cookies (10 ct).")
	do $$$AssertEquals(data.nextShortage.sentence, "The overdue truck from North Pole Confections with 310 is 3 km away: call them to make sure. 8 more shipments with 1,520 are promised by Thursday.")
	// no other shipment, one, and others that are overdue too
	set ship = {"supplierName":"Golden Oven Bakery", "units":1120, "overdue":false, "promised":"2026-12-15", "km":98, "miles":61, "short":"a4d7b9fc", "eta":"2026-12-16"}
	set next = {"name":"Ribbon", "shipDayName":"Friday", "orders":1, "missing":4, "shipment":(ship), "others":{"shipments":0, "units":0, "overdue":[]}}
	do $$$AssertEquals(##class(HRCT.Actions).NextTruck(next, "2026-12-11"), "The truck from Golden Oven Bakery with 1,120, promised for Dec 15, is 98 km away: call them. No other shipment with the part is promised by Friday.")
	do $$$AssertEquals(##class(HRCT.Actions).NextStep(next, "Cocoa", "2026-12-11"), "Call Golden Oven Bakery now about shipment a4d7b9fc: 1,120 Ribbon, promised for Dec 15, carrier's ETA Dec 16, last position 98 km (61 miles) from the warehouse. With enough Cocoa here, this part runs short next: if nothing else arrives, by Friday 1 store order waits for 4. No other shipment with it is promised by Friday.")
	set ship.km = "", ship.overdue = 1, next.others = {"shipments":1, "units":30, "overdue":[]}
	do $$$AssertEquals(##class(HRCT.Actions).NextTruck(next, "2026-12-11"), "The overdue truck from Golden Oven Bakery with 1,120 has not reported its position: call them to make sure. 1 more shipment with 30 is promised by Friday.")
	set ship.overdue = 0, next.others = {"shipments":3, "units":90, "overdue":[{"short":"c79670cf", "supplierName":"Harvest Hollow Nut Co.", "units":50}]}
	do $$$AssertEquals(##class(HRCT.Actions).NextWhy(next, "Cocoa"), "With enough Cocoa here, this part runs short next: if nothing else arrives, by Friday 1 store order waits for 4. 3 more shipments with 90: 1 of them overdue (c79670cf from Harvest Hollow Nut Co. with 50), 2 promised by Friday; a call about this one makes sure.")
	do $$$AssertTrue($extract(##class(HRCT.Actions).NextStep(next, "Cocoa", "2026-12-11", 1), 1, 60) = "Ask about shipment a4d7b9fc too: 1,120 Ribbon, promised for ", "after another shipment of the supplier")
	do $$$AssertEquals(data.days.%Get(4).sentence, "41 of the 51 waiting orders ship by Friday, USD 3,899; 12 wait for 28 Gingerbread Cookies (10 ct), 2 of them because orders ahead of them now ship.")
	do $$$AssertEquals(##class(HRCT.Actions).WhatIf("2026-12-11").days.%Get(0).sentence, "23 orders due by Monday wait, USD 1,975.")
	do $$$AssertEquals(##class(HRCT.Actions).WhatIf("2026-12-11", , , "cbe56f78").days.%Get(0).sentence, "Shipment cbe56f78 cannot be here before Dec 16; 23 orders due by Monday wait, USD 1,975.")
	// one order, no order, nothing that fits
	set day = {"shipDayName":"Monday", "blocked":1, "blockedValue":40, "packs":3, "ships":[{}], "shipsValue":40, "displaced":[], "stillBlocked":0, "stillMissing":[]}
	do $$$AssertEquals(##class(HRCT.Actions).WhatIfSentence(day, ""), "The waiting order ships by Monday, USD 40.")
	set day = {"shipDayName":"Monday", "blocked":2, "blockedValue":80, "packs":1, "ships":[], "shipsValue":0, "displaced":[], "stillBlocked":2, "stillMissing":[{"name":"Ribbon", "missing":4}, {"name":"Tins", "missing":1}]}
	do $$$AssertEquals(##class(HRCT.Actions).WhatIfSentence(day, ""), "None of the 2 waiting orders can ship by Monday; 2 wait for 4 Ribbon and 1 Tins.")
	set day = {"shipDayName":"Monday", "blocked":0, "packs":5, "ships":[], "displaced":[], "stillBlocked":0, "stillMissing":[]}
	do $$$AssertEquals(##class(HRCT.Actions).WhatIfSentence(day, ""), "No order due by Monday waits.")
}

/// Who waits until the ship day orders too late: the last resort names the last day to order, the ship
/// day minus the lead time. Today is called today, and no day is named when it is too late.
Method TestLastDayToOrder()
{
	set friday = $zdateh("2026-12-11", 3), monday = friday + 3
	do $$$AssertEquals(##class(HRCT.Metrics).OrderDay(monday, 1, friday), friday + 2, "1 day: order by Sunday")
	do $$$AssertEquals(##class(HRCT.Metrics).OrderDay(monday, 2, friday), friday + 1, "2 days: order by Saturday")
	do $$$AssertEquals(##class(HRCT.Metrics).OrderDay(monday, 3, friday), friday, "3 days: order today")
	do $$$AssertEquals(##class(HRCT.Metrics).OrderDay(monday, 4, friday), "", "4 days: too late for Monday")
	set packing = {"asOf":"2026-12-11", "shipDayName":"Monday"}
	set part = {"name":"Ribbon", "missing":3, "shipments":[], "backup":{"name":"Other", "covers":3, "leadTimeDays":3, "cost":9, "inTime":true, "orderBy":"2026-12-11", "orderByName":"Friday"}}
	do $$$AssertEquals(##class(HRCT.Actions).LastResort(part, packing, 0), "No shipment with it is promised by Monday: Other can deliver 3 in 3 days for USD 9; order today.")
	set part.backup = {"name":"Other", "covers":2, "leadTimeDays":1, "cost":6.5, "inTime":true, "orderBy":"2026-12-13", "orderByName":"Sunday"}
	do $$$AssertEquals(##class(HRCT.Actions).LastResort(part, packing, 1), "Last resort, if it will not be here by Monday: Other can deliver 2 of the 3 in 1 day for USD 6.50; order by Sunday.")
	// the dataset on other days: the same supplier needs 2 days
	for pair = "2026-12-11:by Saturday.", "2026-12-12:today.", "2026-12-14:", "2026-12-18:by Saturday.", "2026-12-19:today." {
		set packing = ##class(HRCT.Metrics).Packing($piece(pair, ":", 1)), text = ##class(HRCT.Actions).LastResort(packing.parts.%Get(0), packing, 2)
		do $$$AssertEquals($piece(text, "; order ", 2), $piece(pair, ":", 2), $piece(pair, ":", 1)_": "_text)
	}
}

/// A shipment that is overdue is not counted among the promised ones: line 1 says which of the others are
/// overdue. On Friday, Dec 11 none of them is, on Monday, Dec 14 four of the five are.
Method TestOverdueAmongTheOtherShipments()
{
	do $$$AssertTrue(..FirstLine("blocked", "2026-12-11").text [ " away. 4 more shipments with 747 are promised by Monday.", "none of the others is overdue")
	set text = ..FirstLine("blocked", "2026-12-14").text
	do $$$AssertTrue(text [ "Next: shipment 313fe7b5 from Cocoa Ridge Chocolatiers with 160, promised for today", text)
	do $$$AssertEquals($piece(text, " miles) away. ", 2), "5 more shipments with 1,168: 4 of them overdue (a4d7b9fc from Golden Oven Bakery with 430, cbe56f78 from Harvest Hollow Nut Co. with 210, 81b8b7b9 from Prairie Crunch Snacks with 260, a91f55ee from Prairie Crunch Snacks with 117), 1 promised by Tuesday.")
	// the other forms of the sentence
	do $$$AssertEquals(##class(HRCT.Actions).MoreTrucks(0, 0, , "Monday"), "")
	do $$$AssertEquals(##class(HRCT.Actions).MoreTrucks(1, 1200, , "Monday"), "1 more shipment with 1,200 is promised by Monday.")
	set ships = 1, ships(1) = {"short":"aaaaaaa1", "supplierName":"A", "units":10}
	do $$$AssertEquals(##class(HRCT.Actions).MoreTrucks(1, 10, .ships, "Monday"), "1 more shipment with 10: overdue (aaaaaaa1 from A with 10).")
	for i = 2:1:6 { set ships = i, ships(i) = {"short":("aaaaaaa"_i), "supplierName":"A", "units":10} }
	do $$$AssertEquals(##class(HRCT.Actions).MoreTrucks(6, 60, .ships, "Monday"), "6 more shipments with 60: all overdue (aaaaaaa1 from A with 10, aaaaaaa2 from A with 10, aaaaaaa3 from A with 10, aaaaaaa4 from A with 10 and 2 more).")
}

/// A shipment covers the missing units only when it can be here by the ship day: Harvest Hollow's is promised
/// for today, but 3,443 km away.
Method TestOnlyATruckThatCanBeHereCovers()
{
	set steps = ##class(HRCT.Actions).CallSheet("SUP-0004", "2026-12-11").decision.steps
	do $$$AssertEquals(steps.%Get(1), "On the way, shipment cbe56f78: 210 Candy Canes (12 ct), promised for today, carrier's ETA Dec 8, 3,443 km (2,139 miles) from the warehouse. 23 store orders due to ship by Monday wait for 50 Candy Canes (12 ct); at 800 km of road a day this shipment cannot be here before Dec 16.")
	set ship = {"units":50, "missing":50, "earliest":"2026-12-14", "eta":"2026-12-14", "shipDay":"2026-12-14"}
	do $$$AssertEquals(##class(HRCT.Actions).Cover(ship), "; this shipment would cover them.", "here on the ship day")
	set ship.earliest = "", ship.eta = ""
	do $$$AssertEquals(##class(HRCT.Actions).Cover(ship), "; this shipment would cover them.", "position and ETA not known")
	set ship.eta = "2026-12-15"
	do $$$AssertEquals(##class(HRCT.Actions).Cover(ship), ".", "the carrier expects it after the ship day")
	set ship.earliest = "2026-12-15", ship.eta = "2026-12-12"
	do $$$AssertEquals(##class(HRCT.Actions).Cover(ship), "; at 800 km of road a day this shipment cannot be here before Dec 15.", "too far away, whatever the ETA")
	set ship.earliest = "2026-12-11", ship.units = 49
	do $$$AssertEquals(##class(HRCT.Actions).Cover(ship), ".", "one unit short")
}

/// The ship-first lots that can wait have a last day each, not "this week": on Friday, Dec 11 the two last
/// days are Monday and Tuesday.
Method TestLastDaysInTheStockLine()
{
	set line = ..FirstLine("stock", "2026-12-11")
	do $$$AssertEquals(line.title, "Ship 3 lots today and 2 more by Tuesday; pull 8 expired lots")
	do $$$AssertTrue(line.text [ "93. Ship 2 more by Tuesday, before they leave the 21-day window: Mixed Holiday Nuts (16 oz) 810 by Monday; Honey Roasted Cashews (8 oz) 190 by Tuesday. 8 lots", line.text)
	// Monday, Dec 14: twelve lots have their last days on Friday or on the weekend after it, so on Friday
	set line = ..FirstLine("stock", "2026-12-14")
	do $$$AssertEquals(line.title, "Ship 1 lot today and 13 more by Friday; pull 14 expired lots")
	do $$$AssertTrue(line.text [ "Ship 13 more by Friday, before they leave the 21-day window: Honey Roasted Cashews (8 oz) 190 by Tuesday; Gingerbread House Kit 210, Mixed", line.text)
	do $$$AssertTrue(line.text [ "Chocolate Covered Pretzels (8 oz) 1,650 by Friday. 14 lots", line.text)
	// Wednesday, Dec 16: no lot has its last day today
	set line = ..FirstLine("stock", "2026-12-16")
	do $$$AssertEquals(line.title, "Ship 13 lots by Monday; pull 20 expired lots")
	do $$$AssertEquals($piece(line.text, ": ", 1), "Ship 13 lots by Monday, before they leave the 21-day window")
	do $$$AssertTrue(line.text [ "Chocolate Covered Pretzels (8 oz) 1,650 by Friday; Caramel Popcorn Tin 910 by Monday. 20 lots", line.text)
	// Thursday, Jan 7: one last day for both lots
	set line = ..FirstLine("stock", "2027-01-07")
	do $$$AssertEquals(line.title, "Ship 3 lots today and 2 more by Friday; pull 67 expired lots")
	do $$$AssertTrue(line.text [ "Ship 2 more by Friday, before they leave the 21-day window: Chocolate Covered Pretzels (8 oz) 810, Cranberry Granola Bars (6 ct) 1,010. 67 lots", line.text)
}

/// The first line of a kind on Sam's list for another day.
ClassMethod FirstLine(kind As %String, asOf As %String) As %DynamicObject
{
	set iter = ##class(HRCT.Actions).Candidates(asOf).%GetIterator()
	while iter.%GetNext(.k, .line) {
		if line.kind = kind return line
	}
	quit {}
}

Method TestStatesOfTheActionCubes()
{
	do $$$AssertEquals(##class(HRCT.Actions).State("HRCTSuppliersToCall", "SUP-0006"), "None")
	do $$$AssertEquals(##class(HRCT.Actions).State("HRCTPartsBlocking", "PART002"), "None", "nothing waits for this part")
	do $$$AssertNotEquals(##class(HRCT.Actions).State("HRCTPartsBlocking", "PART001"), "None", "store orders wait for candy canes")
	do $$$AssertEquals(##class(HRCT.Actions).State("HRCTStockToClear", "LOC-CUST-1"), "None", "a store holds no stock")
	set sc = $$$OK
	set rs = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT FROM [HRCTSupplierRisk] WHERE [LateShare].[H1].[Band].&[20 percent or more]", , .sc)
	do $$$AssertStatusOK(sc, "MDX on the supplier cube")
	do $$$AssertEquals($select($isobject(rs):+rs.%GetOrdinalValue(), 1:""), 2, "two suppliers late on 20 percent or more of deliveries")
}

Method TestRange()
{
	do $$$AssertEquals(##class(HRCT.Actions).Range("2026-12-12", "2026-12-18"), "Dec 12-18")
	do $$$AssertEquals(##class(HRCT.Actions).Range("2026-12-12", "2027-01-08"), "Dec 12-Jan 8")
}

}
