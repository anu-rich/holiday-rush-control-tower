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
	do $$$AssertNotTrue($data(seen("HRCTSuppliersToCall", "SUP-0001")), "North Pole Confections is on time")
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
	do $$$AssertEquals(today.headline, "23 of the 140 store orders due to ship by Monday cannot be packed: 50 Candy Canes (12 ct) are missing.")
	do $$$AssertEquals(today.headlineDetail, "Shipment d9882c88 from Cocoa Ridge Chocolatiers carries 440 and was promised for Dec 9: call them first. Shipment a4d7b9fc from Golden Oven Bakery carries 430 and is promised for today (carrier's ETA Dec 13). Last resort, if neither arrives by Monday: North Pole Confections can deliver 50 in 2 days for USD 132.")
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
