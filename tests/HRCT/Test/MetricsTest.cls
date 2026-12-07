/// The figures behind the tiles and the action list, on the dataset's snapshot date, checked against
/// values worked out from the contest CSV files (tests/py/oracle.py computes the same independently).
Class HRCT.Test.MetricsTest Extends %UnitTest.TestCase
{

Parameter ASOF = "2026-12-11";

Method TestSuppliers()
{
	set data = ##class(HRCT.Metrics).Suppliers(..#ASOF)
	do $$$AssertEquals(data.delivered, 1667, "1,667 delivered supply shipments")
	do $$$AssertEquals(data.late, 286, "286 arrived more than 8 h after the requested time")
	do $$$AssertEquals(data.dueFrom, "2026-12-12")
	do $$$AssertEquals(data.dueTo, "2026-12-18")
	set golden = ..Find(data.suppliers, "SUP-0002")
	do $$$AssertEquals(golden.name, "Golden Oven Bakery")
	do $$$AssertEquals(golden.delivered, 292)
	do $$$AssertEquals(golden.late, 106)
	do $$$AssertEquals(golden.latePct, 36.3)
	do $$$AssertEquals(golden.dueOrders, 18, "18 purchase orders not closed, requested Dec 12-18")
	do $$$AssertEquals(golden.dueValue, 56785)
	do $$$AssertEquals(golden.items.%Get(0).productId, "PART004")
	do $$$AssertEquals(golden.items.%Get(0).units, 1200, "1,200 Gingerbread Cookies")
	do $$$AssertEquals(golden.items.%Get(1).productId, "PART005")
	do $$$AssertEquals(golden.items.%Get(1).units, 940, "940 Gingerbread House Kits")
	do $$$AssertTrue(golden.call, "Golden Oven Bakery gets a call")
	set prairie = ..Find(data.suppliers, "SUP-0005")
	do $$$AssertEquals(prairie.late, 108)
	do $$$AssertEquals(prairie.dueOrders, 17)
	do $$$AssertEquals(prairie.dueValue, 54180)
	set calls = 0, iter = data.suppliers.%GetIterator()
	while iter.%GetNext(.k, .s) { set calls = calls + s.call }
	do $$$AssertEquals(calls, 2, "two suppliers to call")
}

Method TestStock()
{
	set data = ##class(HRCT.Metrics).Stock(..#ASOF), b = data.bands
	do $$$AssertEquals(data.totalUnits, 122783)
	do $$$AssertEquals(b.expired.lots, 8)
	do $$$AssertEquals(b.expired.units, 5091)
	do $$$AssertEquals(b.expired.value, 24600.5)
	do $$$AssertEquals(b.window.lots, 54)
	do $$$AssertEquals(b.window.units, 64569)
	do $$$AssertEquals(b.window.value, 344561)
	do $$$AssertEquals(b.shipFirst.lots, 5)
	do $$$AssertEquals(b.shipFirst.units, 4457)
	do $$$AssertEquals(data.windowPct, 52.59)
	do $$$AssertEquals(data.expiredLots.%Size(), 8)
	do $$$AssertEquals(data.shipFirstLots.%Size(), 5)
	do $$$AssertEquals(data.sensitive.units, 29382, "shippable cookies, candy and snacks")
	do $$$AssertEquals(data.sensitive.value, 152221.25)
}

Method TestStoreOrders()
{
	set data = ##class(HRCT.Metrics).StoreOrders(..#ASOF)
	do $$$AssertEquals(data.orders, 89, "89 store orders past the committed delivery date")
	do $$$AssertEquals(data.value, 9643.11)
	do $$$AssertEquals(data.notShipped.orders, 2)
	do $$$AssertEquals(data.inTransit.orders, 87)
	do $$$AssertEquals(data.byCarrier.%Get(0).name, "UPS")
	do $$$AssertEquals(data.byCarrier.%Get(0).orders, 36)
	do $$$AssertEquals(##class(HRCT.Metrics).StoreOrders("2026-12-20").orders, 270, "on Dec 20")
}

Method TestBaskets()
{
	set data = ##class(HRCT.Metrics).Baskets(..#ASOF)
	do $$$AssertEquals(data.revenue, 361968.39)
	do $$$AssertEquals(data.bookedUnits, 638)
	set above = 0, iter = data.baskets.%GetIterator()
	while iter.%GetNext(.k, .b) {
		if 'b.above continue
		set above = above + 1
		do $$$AssertEquals(b.id, "PROD006", "Fireside Snack Box")
		do $$$AssertEquals(b.booked, 63)
		do $$$AssertEquals(b.planned, 42)
		do $$$AssertEquals(b.atRisk, 629.79)
	}
	do $$$AssertEquals(above, 1, "one basket above plan")
}

Method TestNextLot()
{
	set lot = ##class(HRCT.Metrics).NextLot("PART003", ..#ASOF).lot
	do $$$AssertEquals($extract(lot.uid, 1, 8), "111f92ef")
	do $$$AssertEquals(lot.daysLeft, 31)
	do $$$AssertEquals(##class(HRCT.Metrics).NextLot("PART013", "2027-01-10").lot, "", "no lot can ship")
	do $$$AssertEquals($extract(##class(HRCT.Metrics).NextLot("PART001", "2027-01-10").lot.uid, 1, 8), "179458b8")
}

Method TestOrderRisk()
{
	do $$$AssertEquals(##class(HRCT.Metrics).OrderRisk("Closed", "2026-12-01 00:00:00"), "Closed")
	set today = ##class(HRCT.AsOf).Horolog()
	do $$$AssertEquals(##class(HRCT.Metrics).OrderRisk("Open", $zdate(today - 1, 3)_" 00:00:00"), "PastCommitted")
	do $$$AssertEquals(##class(HRCT.Metrics).OrderRisk("FullShip", $zdate(today, 3)_" 00:00:00"), "DueToday")
	do $$$AssertEquals(##class(HRCT.Metrics).OrderRisk("Open", $zdate(today + 7, 3)_" 00:00:00"), "DueThisWeek")
	do $$$AssertEquals(##class(HRCT.Metrics).OrderRisk("Open", $zdate(today + 8, 3)_" 00:00:00"), "Later")
}

ClassMethod Find(list As %DynamicArray, id As %String) As %DynamicObject
{
	set iter = list.%GetIterator()
	while iter.%GetNext(.k, .item) {
		if item.id = id return item
	}
	quit {}
}

}
