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
	do $$$AssertEquals(calls, 4, "four suppliers to call: two with a poor record, one with an overdue truck that store orders wait for, one whose truck brings the part that runs short next")
	set north = ..Find(data.suppliers, "SUP-0001")
	do $$$AssertTrue(north.call && 'north.callLate && 'north.blocking.%Size(), "North Pole Confections: for the next shortage only")
	do $$$AssertEquals(north.nextShortage.shipment.short, "c7ebaac4")
	do $$$AssertNotTrue($isobject(golden.nextShortage), "one truck, one supplier")
	do $$$AssertEquals(data.latePromised, 673, "673 arrived more than 8 h after the promised time")
	do $$$AssertEquals(data.promisedOnTimePct, 59.63)
	do $$$AssertEquals(data.onTimePct, 82.84)
	do $$$AssertEquals(golden.promisedOnTimePct, 56.51)
	do $$$AssertEquals(golden.onTimePct, 63.7)
	do $$$AssertTrue(golden.callLate, "Golden Oven Bakery is called for its record")
	do $$$AssertEquals(golden.blocking.%Size(), 0, "its truck with candy canes is promised for today, not overdue")
	set cocoa = ..Find(data.suppliers, "SUP-0003")
	do $$$AssertEquals(cocoa.latePct, 10.51, "Cocoa Ridge Chocolatiers is under the 20 percent threshold")
	do $$$AssertNotTrue(cocoa.callLate)
	do $$$AssertTrue(cocoa.call, "but its overdue shipment carries the part store orders wait for")
	do $$$AssertEquals(cocoa.blocking.%Size(), 1)
	do $$$AssertEquals(cocoa.blocking.%Get(0).short, "d9882c88")
	do $$$AssertEquals(cocoa.blockedOrders, 23)
}

/// Which store orders due to ship by Monday, Dec 14 can be packed, and what stops the others. The values are
/// worked out from the contest files (tests/py/oracle.py computes them independently).
Method TestPacking()
{
	set data = ##class(HRCT.Metrics).Packing(..#ASOF)
	do $$$AssertEquals(data.shipDay, "2026-12-14", "the next working day after Friday, Dec 11")
	do $$$AssertEquals(data.shipDayName, "Monday")
	do $$$AssertEquals(data.due, 140, "140 store orders due")
	do $$$AssertEquals(data.packable, 117)
	do $$$AssertEquals(data.packableValue, 7258.56)
	do $$$AssertEquals(data.blocked, 23)
	do $$$AssertEquals(data.blockedValue, 1974.58)
	do $$$AssertEquals(data.packableWithMissing, 140, "with the missing units every order can go")
	do $$$AssertEquals(data.late.orders, 82, "82 are past their committed ship date")
	do $$$AssertEquals(data.late.value, 4909.04)
	do $$$AssertEquals(data.late.packable, 82, "and stock covers all of them")
	do $$$AssertEquals(data.stores, 9)
	do $$$AssertEquals(data.blockedFrom, "2026-12-11")
	do $$$AssertEquals(data.blockedTo, "2026-12-14")
	do $$$AssertEquals(data.blockedOrders.%Size(), 23)
	do $$$AssertEquals(data.parts.%Size(), 1, "one part stops them")
	set part = data.parts.%Get(0)
	do $$$AssertEquals(part.productId, "PART001")
	do $$$AssertEquals(part.name, "Candy Canes (12 ct)")
	do $$$AssertEquals(part.usable, 70)
	do $$$AssertEquals(part.needed, 120)
	do $$$AssertEquals(part.missing, 50)
	do $$$AssertEquals(part.orders, 23)
	do $$$AssertEquals(part.shipments.%Size(), 10, "ten shipments with candy canes are on the way")
	set first = part.shipments.%Get(0)
	do $$$AssertEquals(first.short, "d9882c88", "the overdue one comes first")
	do $$$AssertTrue(first.overdue)
	do $$$AssertEquals(first.supplierId, "SUP-0003")
	do $$$AssertEquals(first.units, 440)
	do $$$AssertEquals(first.promised, "2026-12-09")
	do $$$AssertEquals(first.daysOverdue, 2)
	do $$$AssertEquals(first.km, 55)
	do $$$AssertEquals(first.miles, 34)
	do $$$AssertNotTrue(part.shipments.%Get(1).overdue, "the others are not overdue")
	do $$$AssertEquals(part.shipments.%Get(1).short, "a4d7b9fc", "next: Golden Oven Bakery's shipment, promised for today, the nearer of the two")
	do $$$AssertEquals(part.shipments.%Get(1).units, 430)
	do $$$AssertEquals(part.shipments.%Get(1).eta, "2026-12-13")
	do $$$AssertEquals(part.shipments.%Get(1).km, 98)
	do $$$AssertEquals(part.shipments.%Get(1).earliest, "2026-12-11", "98 km away: it can be here today")
	do $$$AssertEquals(part.shipments.%Get(2).short, "cbe56f78", "Harvest Hollow's shipment, promised for today too")
	do $$$AssertEquals(part.shipments.%Get(2).km, 3443)
	do $$$AssertEquals(part.shipments.%Get(2).earliest, "2026-12-16", "3,443 km away: more than 5 days at 800 km of road a day")
	do $$$AssertTrue(part.shipments.%Get(1).byShipDay)
	do $$$AssertNotTrue(part.shipments.%Get(9).byShipDay, "the last one is promised after Monday")
	do $$$AssertTrue(part.backup.inTime, "2 days from Friday is before Monday")
	do $$$AssertEquals(part.backup.arrives, "2026-12-13")
	do $$$AssertEquals(part.backup.orderBy, "2026-12-12", "the last day to order: 2 days before Monday")
	do $$$AssertEquals(part.backup.orderByName, "Saturday")
	set monday = ##class(HRCT.Metrics).Packing("2026-12-14").parts.%Get(0)
	do $$$AssertEquals(monday.missing, 62, "on Monday, Dec 14")
	do $$$AssertNotTrue(monday.backup.inTime, "nobody delivers by Tuesday")
	do $$$AssertEquals(monday.backup.supplierId, "SUP-0001", "the earliest within 7 days")
	do $$$AssertEquals(monday.backup.arrives, "2026-12-16")
	do $$$AssertEquals(monday.backup.orderBy, "", "too late for Tuesday: no last day to order")
	do $$$AssertEquals(monday.backup.cost, 163.68)
	do $$$AssertEquals(part.backup.supplierId, "SUP-0001", "North Pole Confections can deliver before Monday")
	do $$$AssertEquals(part.backup.covers, 50)
	do $$$AssertEquals(part.backup.leadTimeDays, 2)
	do $$$AssertEquals(part.backup.cost, 132)
	do $$$AssertEquals(##class(HRCT.Metrics).PartFact("PART001", "blocking"), 1)
	do $$$AssertEquals(##class(HRCT.Metrics).PartFact("PART001", "missing"), 50)
	do $$$AssertEquals(##class(HRCT.Metrics).PartFact("PART002", "blocking"), 0)
	do $$$AssertEquals(##class(HRCT.Metrics).Packing("2026-12-09").blocked, 0, "two days earlier nothing was short")
	do $$$AssertEquals(##class(HRCT.Metrics).ShipDay($zdateh("2026-12-12", 3)), $zdateh("2026-12-14", 3), "Saturday: Monday")
	do $$$AssertEquals(##class(HRCT.Metrics).ShipDay($zdateh("2026-12-14", 3)), $zdateh("2026-12-15", 3), "Monday: Tuesday")
	for day = "2026-12-18", "2026-12-19", "2026-12-20" {
		do $$$AssertEquals($zdate(##class(HRCT.Metrics).WorkingDay($zdateh(day, 3)), 3), "2026-12-18", day_": the last working day is Friday, Dec 18")
	}
	do $$$AssertEquals($zdate(##class(HRCT.Metrics).WorkingDay($zdateh("2026-12-21", 3)), 3), "2026-12-21", "a Monday is a working day")
	do $$$AssertEquals($normalize(##class(HRCT.Metrics).Km("40.264070, -76.795410", "40.68280972232968,-76.4391533676685"), 1), 55.5)
	do $$$AssertEquals(##class(HRCT.Metrics).Km("", "40.2,-76.7"), "")
}

/// The what-if has no rule of its own: without units it is Packing, with the missing units every order that
/// waits ships. The figures are worked out from the contest files (tests/py/oracle.py computes them too).
Method TestWhatIf()
{
	set packing = ##class(HRCT.Metrics).Packing(..#ASOF)
	set none = ##class(HRCT.Metrics).WhatIf(..#ASOF), day = none.days.%Get(0)
	do $$$AssertEquals(none.productId, "PART001", "the part that stops the most money")
	do $$$AssertEquals(none.name, "Candy Canes (12 ct)")
	do $$$AssertEquals(..Days(none, "shipDay"), "2026-12-14,2026-12-15,2026-12-16,2026-12-17,2026-12-18", "the next five ship days")
	do $$$AssertEquals(..Days(none, "due"), "140,151,160,173,181")
	do $$$AssertEquals(..Days(none, "blocked"), "23,28,32,45,51", "orders that wait if nothing arrives")
	do $$$AssertEquals(..Days(none, "missing"), "50,62,67,89,104")
	do $$$AssertEquals(day.blockedValue, packing.blockedValue, "the first day is Packing")
	do $$$AssertEquals(day.ships.%Size() + day.displaced.%Size(), 0, "no units, no change")
	set all = ##class(HRCT.Metrics).WhatIf(..#ASOF, 50), day = all.days.%Get(0)
	do $$$AssertEquals(..Days(all, "stillBlocked"), "0,5,9,22,28", "50 units are enough for Monday only")
	do $$$AssertEquals(day.ships.%Size(), 23)
	do $$$AssertEquals(day.shipsValue, 1974.58)
	do $$$AssertEquals(day.ships.%Get(0).orderId, packing.blockedOrders.%Get(0).orderId, "the first to ship is the first that waits")
	set truck = ##class(HRCT.Metrics).WhatIf(..#ASOF, , , "d9882c88")
	do $$$AssertEquals(truck.packs, 440, "the units of the overdue shipment")
	do $$$AssertEquals(..Days(truck, "stillBlocked"), "0,0,0,6,12", "with the truck another part runs short on Thursday")
	set day = truck.days.%Get(4)
	do $$$AssertEquals(day.stillMissing.%Size(), 1)
	do $$$AssertEquals(day.stillMissing.%Get(0).productId, "PART004", "Gingerbread Cookies")
	do $$$AssertEquals(day.stillMissing.%Get(0).missing, 28)
	do $$$AssertEquals(day.displaced.%Size(), 2, "two orders wait because orders ahead of them now ship")
	do $$$AssertEquals(day.displacedValue, 279.95)
	// the next shortage, and the truck that brings the part
	set next = truck.nextShortage
	do $$$AssertEquals(next.shipDayName_" "_next.orders_" "_next.productId_" "_next.missing, "Thursday 6 PART004 15")
	do $$$AssertEquals(next.shipment.short_" "_next.shipment.supplierId_" "_next.shipment.units_" "_next.shipment.promised_" "_next.shipment.km, "c7ebaac4 SUP-0001 310 2026-12-08 3", "overdue, so it comes first")
	do $$$AssertEquals(next.others.shipments_" "_next.others.units_" "_next.others.overdue.%Size(), "8 1520 0", "the other shipments with it promised by Thursday")
	do $$$AssertEquals(..Days(truck, "stillBlockedWithNext"), "0,0,0,0,0", "with both trucks no order due by Friday waits")
	do $$$AssertEquals(##class(HRCT.Metrics).NextShortage("2026-12-15").others.overdue.%Size(), 5, "on Tuesday five of them are overdue too")
	do $$$AssertEquals(##class(HRCT.Metrics).NextShortage(..#ASOF).shipment.uid, next.shipment.uid, "the same once there is enough of today's part")
	do $$$AssertEquals(all.nextShortage.shipDayName_" "_all.nextShortage.productId, "Tuesday PART001", "50 units: the same part again")
	do $$$AssertNotTrue($isobject(all.nextShortage.shipment) || $isobject(all.nextShortage.others), "its trucks are in Packing")
	do $$$AssertEquals(..Days(all, "stillBlockedWithNext"), ",,,,")
	do $$$AssertNotTrue($isobject(none.nextShortage), "orders wait on the first day")
	do $$$AssertEquals(##class(HRCT.Metrics).NextShortage("2026-12-09"), "", "no order waits on this date")
	set ten = ##class(HRCT.Metrics).WhatIf(..#ASOF, 10)
	do $$$AssertEquals(..Days(ten, "stillBlocked"), "19,24,28,41,47")
	do $$$AssertEquals(ten.days.%Get(0).ships.%Size(), 5)
	do $$$AssertEquals(ten.days.%Get(0).displaced.%Size(), 1)
	set far = ##class(HRCT.Metrics).WhatIf(..#ASOF, , , "cbe56f78")
	do $$$AssertEquals(..Days(far, "packs"), "0,0,210,210,210", "3,443 km away: it does not count before Wednesday, Dec 16")
	do $$$AssertEquals(..Days(far, "stillBlocked"), "23,28,0,6,12")
	do $$$AssertEquals(##class(HRCT.Metrics).WhatIf(..#ASOF, , , "no-such"), "", "no such shipment with the part")
	do $$$AssertEquals(##class(HRCT.Metrics).WhatIf(..#ASOF, 5, "PART002"), "", "no order waits for this part")
	do $$$AssertEquals(##class(HRCT.Metrics).WhatIf("2026-12-09", 5), "", "no order waits on this date")
	do $$$AssertEquals(##class(HRCT.Metrics).WhatIf(..#ASOF, 5, , , 1).days.%Size(), 1, "one ship day when asked for one")
}

/// One field of every ship day of a what-if, separated by commas.
ClassMethod Days(data As %DynamicObject, field As %String) As %String
{
	set list = "", iter = data.days.%GetIterator()
	while iter.%GetNext(.k, .day) { set list = list_$select(k:",", 1:"")_day.%Get(field) }
	quit list
}

/// Backups come from the own dataset (spare capacity in SCO's ProductionCapacity object); the values
/// below are worked out from the dataset files (tests/py/oracle.py computes them independently).
Method TestBackups()
{
	set data = ##class(HRCT.Metrics).Suppliers(..#ASOF)
	do $$$AssertEquals(data.backupLeadDays, 7)
	set golden = ..Find(data.suppliers, "SUP-0002")
	set first = golden.items.%Get(0)
	do $$$AssertEquals(first.productId, "PART004", "Gingerbread Cookies first")
	do $$$AssertEquals(first.backup.supplierId, "SUP-0006", "Ribbon & Box Packaging covers the most of them")
	do $$$AssertEquals(first.backup.covers, 950)
	do $$$AssertEquals(first.backup.leadTimeDays, 2)
	do $$$AssertEquals(first.backup.unitCost, 4.92)
	set calls = golden.backupCalls
	do $$$AssertEquals(calls.%Size(), 4, "four backup suppliers for Golden Oven Bakery's parts")
	do $$$AssertEquals(calls.%Get(0).supplierId, "SUP-0001", "North Pole Confections covers the most units")
	do $$$AssertEquals(calls.%Get(0).units, 3220)
	do $$$AssertEquals(calls.%Get(0).parts, 5)
	do $$$AssertEquals(calls.%Get(1).supplierId, "SUP-0006")
	do $$$AssertEquals(calls.%Get(1).units, 3110)
	do $$$AssertEquals(golden.noBackup.%Size(), 0, "every part due has a backup")
	set iter = calls.%GetIterator()
	while iter.%GetNext(.k, .call) {
		do $$$AssertNotEquals(call.supplierId, "SUP-0005", "a supplier that is late itself is never a backup")
	}
	set prairie = ..Find(data.suppliers, "SUP-0005")
	do $$$AssertEquals(prairie.backupCalls.%Get(0).supplierId, "SUP-0001")
	do $$$AssertEquals(prairie.backupCalls.%Get(0).units, 3730)
	set text = ##class(HRCT.Actions).BackupText(golden)
	do $$$AssertEquals(text, "If they cannot confirm: North Pole Confections can cover 3,220 units of 5 parts within 2 days, Ribbon & Box Packaging 3,110 units of 5 parts.")
}

Method TestCallSheet()
{
	set sheet = ##class(HRCT.Actions).CallSheet("SUP-0002", ..#ASOF)
	do $$$AssertTrue(sheet.decision.call, "Golden Oven Bakery gets a call")
	do $$$AssertEquals(sheet.decision.steps.%Size(), 6, "call Golden Oven, ask about its truck with the missing part, then four backups")
	do $$$AssertTrue(sheet.decision.steps.%Get(0) [ "confirm the 18 open purchase orders due Dec 12-18", sheet.decision.steps.%Get(0))
	do $$$AssertTrue(sheet.decision.steps.%Get(1) [ "Ask about shipment a4d7b9fc too: 430 Candy Canes (12 ct), promised for today", sheet.decision.steps.%Get(1))
	do $$$AssertTrue(sheet.decision.steps.%Get(2) [ "call North Pole Confections", sheet.decision.steps.%Get(2))
	set cocoa = ##class(HRCT.Actions).CallSheet("SUP-0003", ..#ASOF)
	do $$$AssertTrue(cocoa.decision.call, "Cocoa Ridge Chocolatiers gets a call for its overdue truck")
	do $$$AssertEquals(cocoa.decision.headline, "Call Cocoa Ridge Chocolatiers today")
	do $$$AssertEquals(cocoa.decision.steps.%Size(), 4, "the overdue truck, its next truck, the last resort, the other orders due")
	do $$$AssertTrue(cocoa.decision.steps.%Get(0) [ "about shipment d9882c88: 440 Candy Canes (12 ct), promised for Dec 9, 2 days overdue", cocoa.decision.steps.%Get(0))
	do $$$AssertTrue(cocoa.decision.steps.%Get(1) [ "Ask about shipment 313fe7b5 too", cocoa.decision.steps.%Get(1))
	do $$$AssertTrue(cocoa.decision.steps.%Get(2) [ "call North Pole Confections", cocoa.decision.steps.%Get(2))
	do $$$AssertTrue(cocoa.decision.steps.%Get(2) [ "it can deliver 50 in 2 days for USD 132; order by Saturday.", cocoa.decision.steps.%Get(2))
	set quiet = ##class(HRCT.Actions).CallSheet("SUP-0006", ..#ASOF)
	do $$$AssertNotTrue(quiet.decision.call, "Ribbon & Box Packaging is on time")
	do $$$AssertEquals(quiet.decision.headline, "No call needed")
	do $$$AssertTrue(quiet.decision.steps.%Get(0) [ "none of its overdue shipments holds up a store order due by Monday.", quiet.decision.steps.%Get(0))
	set north = ##class(HRCT.Actions).CallSheet("SUP-0001", ..#ASOF)
	do $$$AssertEquals(north.decision.headline, "Call North Pole Confections today", "the second call of the day")
	do $$$AssertEquals(north.decision.steps.%Size(), 2, "the truck, then the orders due")
	do $$$AssertTrue(north.decision.steps.%Get(0) [ "now about shipment c7ebaac4: 310 Gingerbread Cookies (10 ct), promised for Dec 8, 3 days overdue, last position 3 km (2 miles) from the warehouse.", north.decision.steps.%Get(0))
	do $$$AssertEquals(##class(HRCT.Actions).CallSheet("NO-SUCH", ..#ASOF), "", "unknown supplier")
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
	do $$$AssertEquals(data.shipToday.lots, 3, "three of them have their last day today: on Monday no store takes them")
	do $$$AssertEquals(data.shipToday.units, 3457)
	do $$$AssertEquals(data.shipToday.value, 19700.5)
	do $$$AssertTrue(data.shipFirstLots.%Get(0).today)
	do $$$AssertNotTrue(data.shipFirstLots.%Get(4).today)
	do $$$AssertEquals(..LastDays(data.shipFirstLots), "Friday,Friday,Friday,Monday,Tuesday", "the last day of each lot: Dec 11, 14 and 15")
	do $$$AssertEquals(data.shipFirstLots.%Get(4).lastDay, "2026-12-15")
	// on Monday, Dec 14 the last days of twelve lots fall on Friday, Dec 18 or on the weekend after it
	set monday = ##class(HRCT.Metrics).Stock("2026-12-14").shipFirstLots
	do $$$AssertEquals(..LastDays(monday), "Monday,Tuesday,Friday,Friday,Friday,Friday,Friday,Friday,Friday,Friday,Friday,Friday,Friday,Friday")
	do $$$AssertEquals(monday.%Get(13).lastDay, "2026-12-18")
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

/// The names of the lots' last days, separated by commas.
ClassMethod LastDays(lots As %DynamicArray) As %String
{
	set names = "", iter = lots.%GetIterator()
	while iter.%GetNext(.k, .lot) { set names = names_$select(k:",", 1:"")_lot.lastDayName }
	quit names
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
