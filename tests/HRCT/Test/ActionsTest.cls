/// Sam's ranked list: which lines appear, in which order, and the states of the action cubes.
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
	do $$$AssertEquals($get(seen("HRCTStockToClear", "LOC-WARE-001")), 369161.5, "stock to clear, USD 369,161.50")
	do $$$AssertEquals($get(seen("HRCTSuppliersToCall", "SUP-0002")), 56785, "call Golden Oven Bakery")
	do $$$AssertEquals($get(seen("HRCTSuppliersToCall", "SUP-0005")), 54180, "call Prairie Crunch Snacks")
	do $$$AssertEquals($get(seen("HRCTOrdersToChase", "LOC-WARE-001")), 9643.11, "chase 89 store orders")
	do $$$AssertEquals($get(seen("HRCTBasketsAbovePlan", "PROD006")), 629.79, "raise the plan for Fireside Snack Box")
	do $$$AssertNotTrue($data(seen("HRCTSuppliersToCall", "SUP-0001")), "North Pole Confections is on time")
}

Method TestTodayIsRankedByMoney()
{
	set today = ##class(HRCT.Actions).Today()
	do $$$AssertTrue(today.lines.%Size() >= 5, "at least five lines")
	set previous = "", ordered = 1, iter = today.lines.%GetIterator()
	while iter.%GetNext(.k, .line) {
		if (previous '= "") && (line.money > previous) set ordered = 0
		set previous = line.money
		do $$$AssertNotEquals(line.title, "", "line "_line.rank_" has a title")
	}
	do $$$AssertTrue(ordered, "lines are ranked by money at risk")
	do $$$AssertEquals(today.lines.%Get(0).kpi, "HRCTStockToClear", "stock to clear comes first")
}

Method TestStatesOfTheActionCubes()
{
	do $$$AssertEquals(##class(HRCT.Actions).State("HRCTSuppliersToCall", "SUP-0006"), "None")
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
