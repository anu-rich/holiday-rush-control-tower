Include %occInclude

/// The numbers behind the five tiles and the action list, computed with SQL from SCO's SC_Data
/// tables for the as-of date (<class>HRCT.AsOf</class>). Days are calendar days; times are compared
/// as stored (the contest data has no time zones). Money is valued at the dataset's own prices:
/// the purchase price of a part (purchase order line value / quantity) and the selling price of a
/// basket (sales order line value / quantity).
/// <p>The summary methods return dynamic objects; the cubes call the small "Fact" and "Lookup"
/// methods once per fact, which read the summaries through a short per-process cache.</p>
Class HRCT.Metrics
{

/// A delivery is late when it arrives more than this many hours after the requested time, early when
/// more than this many hours before (the rule of SCO's SupplyShipmentCube).
Parameter LATEHOURS = 8;

/// A supplier gets a call when this share of its deliveries or more was late and orders are due
/// (or when one of its overdue shipments carries a part that store orders wait for).
Parameter CALLSHARE = 0.2;

/// Purchase orders count as due when their requested delivery date is 1 to DUEDAYS days after the as-of date.
Parameter DUEDAYS = 7;

/// Days of demand plan that are compared with booked store orders.
Parameter PLANDAYS = 28;

/// Lots with 22 to 21 + SHIPFIRSTDAYS days left leave the ship window within that many days.
Parameter SHIPFIRSTDAYS = 7;

/// Product categories that suffer in damp air (cookies go soft, candy canes get sticky, popcorn goes stale).
Parameter SENSITIVE = "Candy,Cookies,Snacks";

/// A backup supplier must deliver within this many days, the window of the purchase orders due.
Parameter BACKUPLEADDAYS = 7;

/// Km of road a truck covers in a day, and km of road for every km of the straight line: the rule of the
/// lead times in this application's own dataset (tools/generate_capacity.py).
Parameter TRUCKDAYKM = 800;

Parameter ROADFACTOR = 1.2;

/// Seconds that a summary is reused within one process.
Parameter MEMOSECONDS = 5;

// ------------------------------------------------------------------ shared lookups

/// Product facts: info(uid) = $lb(name, type, category), cost(uid) = unit purchase price,
/// price(uid) = unit selling price.
ClassMethod Products(Output info, Output cost, Output price)
{
	kill info, cost, price
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, name, ""type"" AS ptype, productCategory FROM SC_Data.Product")
	while rs.%Next() {
		set info(rs.%Get("uid")) = $listbuild(rs.%Get("name"), rs.%Get("ptype"), rs.%Get("productCategory"))
	}
	for table = "PurchaseOrderLine", "SalesOrderLine" {
		kill v, q
		set rs = ##class(HRCT.Util.SQL).Run("SELECT productId, quantity, ""value"" AS amount FROM SC_Data."_table)
		while rs.%Next() {
			set p = rs.%Get("productId")
			if p = "" continue
			set v(p) = $get(v(p)) + rs.%Get("amount"), q(p) = $get(q(p)) + rs.%Get("quantity")
		}
		set p = ""
		for {
			set p = $order(q(p), 1, n)
			quit:p=""
			if 'n continue
			if table = "PurchaseOrderLine" {
				set cost(p) = v(p) / n
			} else {
				set price(p) = v(p) / n
			}
		}
	}
}

/// One value from a small lookup table that the cubes use per fact: "productName", "category",
/// "cost" (unit purchase price), "customerName", "carrierName", "orderCarrier" (carrier name of an
/// order's first shipment), "supplierName", "siteSupplier" (supplier uid of a supplier's site),
/// "orderSupplier" (supplier uid of a purchase order) and "orderDue" ($lb(status, requested
/// delivery day as $HOROLOG) of a purchase order). Each table is loaded once a minute per process.
ClassMethod Lookup(map As %String, key As %String) As %String
{
	if key = "" quit ""
	set now = $zhorolog, loaded = $get(^||HRCT.Map(map))
	if (loaded = "") || (now < loaded) || ((now - loaded) > 60) {
		kill ^||HRCT.Map(map)
		do ..LoadMap(map)
		set ^||HRCT.Map(map) = now
	}
	quit $get(^||HRCT.Map(map, key))
}

ClassMethod LoadMap(map As %String) [ Private ]
{
	if (map = "productName") || (map = "category") || (map = "cost") {
		do ..Products(.info, .cost)
		set p = ""
		for {
			set p = $order(info(p), 1, row)
			quit:p=""
			set ^||HRCT.Map("productName", p) = $listget(row, 1)
			set ^||HRCT.Map("category", p) = $listget(row, 3)
			set ^||HRCT.Map("cost", p) = $get(cost(p), 0)
		}
		set now = $zhorolog
		for m = "productName", "category", "cost" { set ^||HRCT.Map(m) = now }
		quit
	}
	if (map = "customerName") || (map = "carrierName") || (map = "supplierName") {
		set table = $case(map, "customerName":"Customer", "carrierName":"Carrier", :"Supplier")
		set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, name FROM SC_Data."_table)
		while rs.%Next() { set ^||HRCT.Map(map, rs.%Get("uid")) = rs.%Get("name") }
		quit
	}
	if map = "siteSupplier" {
		set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, primaryLocationId FROM SC_Data.Supplier")
		while rs.%Next() {
			if rs.%Get("primaryLocationId") '= "" set ^||HRCT.Map(map, rs.%Get("primaryLocationId")) = rs.%Get("uid")
		}
		quit
	}
	if (map = "orderSupplier") || (map = "orderDue") {
		set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, supplierId, orderStatus, requestedDeliveryDate FROM SC_Data.PurchaseOrder")
		while rs.%Next() {
			set po = rs.%Get("uid")
			if po = "" continue
			set ^||HRCT.Map("orderSupplier", po) = rs.%Get("supplierId")
			set ^||HRCT.Map("orderDue", po) = $listbuild(rs.%Get("orderStatus"), ##class(HRCT.Util.SQL).Day(rs.%Get("requestedDeliveryDate")))
		}
		set now = $zhorolog
		for m = "orderSupplier", "orderDue" { set ^||HRCT.Map(m) = now }
		quit
	}
	if map = "orderCarrier" {
		set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, carrierId FROM SC_Data.SalesShipment")
		while rs.%Next() { set carrierOf(rs.%Get("uid")) = rs.%Get("carrierId") }
		set rs = ##class(HRCT.Util.SQL).Run("SELECT salesOrderId, salesShipmentId FROM SC_Data.SalesShipmentLine")
		while rs.%Next() {
			set o = rs.%Get("salesOrderId"), s = rs.%Get("salesShipmentId")
			if (o '= "") && (s '= "") set first(o, s) = ""
		}
		set o = ""
		for {
			set o = $order(first(o))
			quit:o=""
			set s = $order(first(o, ""))
			set c = $get(carrierOf(s))
			set ^||HRCT.Map(map, o) = $select(c = "":"Unknown", 1:..Lookup("carrierName", c))
		}
		quit
	}
}

/// A summary method's result (Suppliers, Stock, StoreOrders, Baskets, Sites, Packing), reused for a few
/// seconds within one process so that a cube build does not repeat the same queries per fact.
ClassMethod Cached(method As %String, asOf As %String = "") As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf), key = method_" "_asOf, now = $zhorolog
	if $data(^||HRCT.Memo(key), entry) {
		set age = now - $listget(entry, 1)
		if (age >= 0) && (age < ..#MEMOSECONDS) quit {}.%FromJSON($listget(entry, 2))
	}
	set result = $classmethod("HRCT.Metrics", method, asOf)
	set ^||HRCT.Memo(key) = $listbuild(now, result.%ToJSON())
	quit result
}

/// Forget cached summaries in this process (after data or the as-of date changed).
ClassMethod Forget()
{
	kill ^||HRCT.Memo, ^||HRCT.Map
}

/// Money rounded to cents, as a number.
ClassMethod Money(value As %Numeric) As %Numeric [ CodeMode = expression ]
{
+$normalize(+value, 2)
}

/// A share as a percentage with two decimals, as a number.
ClassMethod Pct(part As %Numeric, whole As %Numeric) As %Numeric [ CodeMode = expression ]
{
$select(+whole = 0:0, 1:+$normalize((part * 100) / whole, 2))
}

// ------------------------------------------------------------------ tile 1: suppliers

/// Delivery performance of every supplier (deliveries up to the as-of date) against the date that was
/// requested and against the date the supplier promised, its purchase orders due in the next DUEDAYS
/// days and, for each part due, the supplier to call if it cannot confirm them
/// (<method>Backup</method>, from the spare capacity in this application's own dataset), and its
/// overdue shipments that carry a part store orders wait for (<method>Packing</method>):
/// {asOf, lateHours, callShare, backupLeadDays, dueFrom, dueTo, delivered, late, early, onTime,
/// latePct, onTimePct, latePromised, latePromisedPct, promisedOnTimePct, suppliers: [{id, name,
/// delivered, late, early, onTime, latePct, onTimePct, latePromised, latePromisedPct,
/// promisedOnTimePct, band, dueOrders, dueValue, dueUnits, items: [{productId, name, units, backup}],
/// backupCalls: [{supplierId, name, units, parts, leadTimeDays, latePct, onTimePct,
/// promisedOnTimePct, items}], noBackup: [{productId, name, units}], blocking: [{uid, short,
/// productId, name, units, promised, daysOverdue, km, miles, orders, missing, value, eta, earliest,
/// shipDay, shipDayName, backup}], blockedOrders, carrying: [the same for its shipments with such a part
/// that are not overdue and promised by the ship day], nextShortage: <method>NextShortage</method> when the
/// truck it names is this supplier's, else null, callLate, call}]}. A supplier gets a call (call) when it was
/// late against the requested date on CALLSHARE of its deliveries or more and has orders due (callLate), when it
/// has such an overdue shipment, or when its truck brings the part that runs short next (nextShortage).
ClassMethod Suppliers(asOf As %String = "") As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf), today = $zdateh(asOf, 3)
	set from = today + 1, to = today + ..#DUEDAYS, limit = ..#LATEHOURS
	do ..Products(.info, .cost)
	set rs = ##class(HRCT.Util.SQL).Run("SELECT supplierId, actualTimeOfArrival, requestedTimeOfArrival FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival IS NOT NULL")
	while rs.%Next() {
		set id = rs.%Get("supplierId"), arrived = rs.%Get("actualTimeOfArrival")
		set day = ##class(HRCT.Util.SQL).Day(arrived)
		if (id = "") || (day = "") || (day > today) continue
		set hours = ##class(HRCT.Util.SQL).Hours(rs.%Get("requestedTimeOfArrival"), arrived)
		set bucket = $select(hours = "":"onTime", hours > limit:"late", hours < (-limit):"early", 1:"onTime")
		set s(id, "delivered") = $get(s(id, "delivered")) + 1
		set s(id, bucket) = $get(s(id, bucket)) + 1
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, supplierId, requestedDeliveryDate FROM SC_Data.PurchaseOrder WHERE orderStatus <> 'Closed'")
	while rs.%Next() {
		set day = ##class(HRCT.Util.SQL).Day(rs.%Get("requestedDeliveryDate"))
		if (day = "") || (day < from) || (day > to) continue
		set id = rs.%Get("supplierId"), po = rs.%Get("uid")
		if (id = "") || (po = "") continue
		set due(po) = id
		set s(id, "dueOrders") = $get(s(id, "dueOrders")) + 1
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT purchaseOrderId, productId, quantity, ""value"" AS amount FROM SC_Data.PurchaseOrderLine")
	while rs.%Next() {
		set po = rs.%Get("purchaseOrderId")
		if (po = "") || '$data(due(po), id) continue
		set p = rs.%Get("productId"), units = +rs.%Get("quantity")
		set s(id, "dueValue") = $get(s(id, "dueValue")) + rs.%Get("amount")
		set s(id, "dueUnits") = $get(s(id, "dueUnits")) + units
		if p '= "" set qty(id, p) = $get(qty(id, p)) + units
	}
	set result = {"asOf":(asOf), "lateHours":(limit), "callShare":(..#CALLSHARE + 0), "backupLeadDays":(..#BACKUPLEADDAYS), "dueFrom":($zdate(from, 3)), "dueTo":($zdate(to, 3)), "suppliers":[]}
	// every supplier's late share first: backups are chosen among all of them
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, name FROM SC_Data.Supplier")
	while rs.%Next() {
		set id = rs.%Get("uid")
		if id = "" continue
		set delivered = +$get(s(id, "delivered"))
		set names(id) = rs.%Get("name"), share(id) = $select(delivered:$get(s(id, "late")) / delivered, 1:0)
	}
	do ..Capacity(.offers)
	// deliveries against the date the supplier promised
	do ..LateShares(today, , , .kept, .latePromised)
	// overdue shipments that carry a part store orders wait for
	set packing = ..Cached("Packing", asOf), iter = packing.parts.%GetIterator()
	while iter.%GetNext(.k, .part) {
		set ships = part.shipments.%GetIterator()
		while ships.%GetNext(.j, .ship) {
			if ship.supplierId = "" continue
			if ('ship.overdue) && ('ship.byShipDay) continue
			set hold = {"uid":(ship.uid), "short":(ship.short), "productId":(part.productId), "name":(part.name), "units":(ship.units),
				"promised":(ship.promised), "daysOverdue":(ship.daysOverdue), "km":(ship.km), "miles":(ship.miles),
				"orders":(part.orders), "missing":(part.missing), "value":(part.value),
				"eta":(ship.eta), "earliest":(ship.earliest), "shipDay":(packing.shipDay), "shipDayName":(packing.shipDayName), "backup":(part.backup)}
			if ship.km = "" do hold.%Set("km", "", "null"), hold.%Set("miles", "", "null")
			if '$isobject(part.backup) do hold.%Set("backup", "", "null")
			set supplier = ship.supplierId
			if 'ship.overdue {
				// not overdue, promised by the ship day: it can still bring the part in time
				set coming(supplier, $increment(coming(supplier))) = hold
				continue
			}
			set held(supplier, $increment(held(supplier))) = hold, named(ship.uid, part.productId) = ""
			if part.orders > $get(heldOrders(supplier)) set heldOrders(supplier) = part.orders
		}
	}
	// the truck that brings the part which runs short once there is enough of today's missing part; not again when
	// orders wait for that part today already and the truck is overdue: then it is among those above
	set next = ..NextShortage(asOf), nextSupplier = ""
	if $isobject(next) && $isobject(next.shipment) && '$data(named(next.shipment.uid, next.productId)) set nextSupplier = next.shipment.supplierId
	set (tDelivered, tLate, tEarly, tOnTime, tLatePromised) = 0, id = ""
	for {
		set id = $order(names(id))
		quit:id=""
		set delivered = +$get(s(id, "delivered")), late = +$get(s(id, "late"))
		set early = +$get(s(id, "early")), onTime = +$get(s(id, "onTime"))
		set dueOrders = +$get(s(id, "dueOrders"))
		kill order, calls
		set p = ""
		for {
			set p = $order(qty(id, p), 1, units)
			quit:p=""
			set order(-units, p) = units
		}
		set list = [], none = [], k = ""
		for {
			set k = $order(order(k))
			quit:k=""
			set p = ""
			for {
				set p = $order(order(k, p), 1, units)
				quit:p=""
				set item = {"productId":(p), "name":($listget($get(info(p)), 1)), "units":(+units)}
				set backup = ..Backup(p, units, id, .offers, .share, .names, $get(cost(p)))
				if $isobject(backup) {
					set item.backup = backup, b = backup.supplierId
					set calls(b) = $get(calls(b)) + backup.covers, calls(b, "parts") = $get(calls(b, "parts")) + 1
					if backup.leadTimeDays > $get(calls(b, "lead")) set calls(b, "lead") = backup.leadTimeDays
					set calls(b, "items", $increment(calls(b, "items"))) = {"productId":(p), "name":(item.name), "covers":(backup.covers), "units":(+units)}
				} else {
					do item.%Set("backup", "", "null")
					do none.%Push({"productId":(p), "name":(item.name), "units":(+units)})
				}
				do list.%Push(item)
			}
		}
		set entry = {
			"id":(id), "name":(names(id)),
			"delivered":(delivered), "late":(late), "early":(early), "onTime":(onTime),
			"latePct":(..Pct(late, delivered)),
			"band":(..Band(share(id))),
			"dueOrders":(dueOrders), "dueValue":(..Money($get(s(id, "dueValue")))), "dueUnits":(+$get(s(id, "dueUnits"))),
			"items":(list), "backupCalls":(..Calls(.calls, .names, .share, .kept)), "noBackup":(none)
		}
		set promisedLate = +$get(latePromised(id))
		set entry.onTimePct = ..Pct(delivered - late, delivered)
		set entry.latePromised = promisedLate, entry.latePromisedPct = ..Pct(promisedLate, delivered)
		set entry.promisedOnTimePct = ..Pct(delivered - promisedLate, delivered)
		set blocking = [], n = ""
		for {
			set n = $order(held(id, n), 1, hold)
			quit:n=""
			do blocking.%Push(hold)
		}
		set carrying = [], n = ""
		for {
			set n = $order(coming(id, n), 1, hold)
			quit:n=""
			if (id = nextSupplier) && (hold.uid = next.shipment.uid) && (hold.productId = next.productId) continue
			do carrying.%Push(hold)
		}
		set entry.blocking = blocking, entry.blockedOrders = +$get(heldOrders(id)), entry.carrying = carrying
		do entry.%Set("nextShortage", "", "null")
		if id = nextSupplier set entry.nextShortage = next
		set callLate = ((share(id) >= ..#CALLSHARE) && (dueOrders > 0))
		do entry.%Set("callLate", callLate, "boolean")
		do entry.%Set("call", (callLate || (blocking.%Size() > 0) || (id = nextSupplier)), "boolean")
		do result.suppliers.%Push(entry)
		set tDelivered = tDelivered + delivered, tLate = tLate + late, tEarly = tEarly + early, tOnTime = tOnTime + onTime
		set tLatePromised = tLatePromised + promisedLate
	}
	set result.delivered = tDelivered, result.late = tLate, result.early = tEarly, result.onTime = tOnTime
	set result.latePct = ..Pct(tLate, tDelivered)
	set result.onTimePct = ..Pct(tDelivered - tLate, tDelivered)
	set result.latePromised = tLatePromised, result.latePromisedPct = ..Pct(tLatePromised, tDelivered)
	set result.promisedOnTimePct = ..Pct(tDelivered - tLatePromised, tDelivered)
	quit result
}

/// One field of one supplier from <method>Suppliers</method>, for the supplier cube.
ClassMethod SupplierFact(supplierId As %String, field As %String) As %String
{
	set iter = ..Cached("Suppliers").suppliers.%GetIterator()
	while iter.%GetNext(.k, .s) {
		if s.id = supplierId return s.%Get(field)
	}
	quit ""
}

/// Band of a late share (0 to 1): "20 percent or more", "10 to 20 percent" or "Under 10 percent".
ClassMethod Band(share As %Numeric) As %String [ CodeMode = expression ]
{
$select(share >= ..#CALLSHARE:"20 percent or more", share >= 0.1:"10 to 20 percent", 1:"Under 10 percent")
}

// ------------------------------------------------------------------ backups (own dataset)

/// The spare weekly capacity of the suppliers for the holiday rush: this application's
/// own, made-up dataset (data/capacity), loaded into SCO's ProductionCapacity object, whose facility is the
/// supplier's site. offers(productId, supplierId) = $lb(spare units per week, lead time in days,
/// unit price, uid).
ClassMethod Capacity(Output offers)
{
	kill offers
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, primaryLocationId FROM SC_Data.Supplier")
	while rs.%Next() {
		if rs.%Get("primaryLocationId") '= "" set site(rs.%Get("primaryLocationId")) = rs.%Get("uid")
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, facilityId, productId, bandwidth, leadTime, unitCost FROM SC_Data.ProductionCapacity")
	while rs.%Next() {
		set supplier = $get(site(rs.%Get("facilityId"))), p = rs.%Get("productId")
		if (supplier = "") || (p = "") || (+rs.%Get("bandwidth") <= 0) continue
		set offers(p, supplier) = $listbuild(+rs.%Get("bandwidth"), +rs.%Get("leadTime"), +rs.%Get("unitCost"), rs.%Get("uid"))
	}
}

/// The supplier to call for <var>units</var> of part <var>p</var> if <var>supplier</var> cannot
/// confirm them: another supplier that has spare capacity for the part, delivers within
/// <var>maxLead</var> days (BACKUPLEADDAYS when not given) and was late on less than CALLSHARE of its
/// own deliveries; among them the one that covers most of the units, then the one late least often,
/// then the shortest lead time, the lowest price and the lowest id. Suppliers that are subscripts of
/// <var>excluded</var> are left out too. With <var>earliest</var> the shortest lead time comes first,
/// then the units covered. Returns {supplierId, name, covers, spareUnits,
/// leadTimeDays, unitCost, premiumPct, latePct, capacityUid} or "" when no supplier qualifies.
ClassMethod Backup(p As %String, units As %Numeric, supplier As %String, ByRef offers, ByRef share, ByRef names, price As %Numeric = 0, maxLead As %String = "", ByRef excluded, earliest As %Boolean = 0) As %DynamicObject [ Private ]
{
	if maxLead = "" set maxLead = ..#BACKUPLEADDAYS
	set (best, bestKey) = "", other = ""
	for {
		set other = $order(offers(p, other), 1, offer)
		quit:other=""
		if (other = supplier) || $data(excluded(other)) || ($listget(offer, 2) > maxLead) || ($get(share(other), 1) >= ..#CALLSHARE) continue
		set covers = $select($listget(offer, 1) < units:$listget(offer, 1), 1:units)
		set key = $listbuild(-covers, $get(share(other)), $listget(offer, 2), $listget(offer, 3), other)
		if earliest set key = $listbuild($listget(offer, 2), -covers, $get(share(other)), $listget(offer, 3), other)
		if (best = "") || ..Before(key, bestKey) set best = other, bestKey = key
	}
	if best = "" quit ""
	set offer = offers(p, best), cost = $listget(offer, 3)
	quit {
		"supplierId":(best), "name":($get(names(best))), "covers":(+$select($listget(offer, 1) < units:$listget(offer, 1), 1:units)),
		"spareUnits":($listget(offer, 1)), "leadTimeDays":($listget(offer, 2)), "unitCost":(cost),
		"premiumPct":($select(+price:+$normalize(((cost - price) * 100) / price, 1), 1:0)),
		"latePct":(..Pct($get(share(best)), 1)), "capacityUid":($listget(offer, 4))
	}
}

/// Does key <var>a</var> sort before key <var>b</var>? Keys are $lb(number, number, number, number, text).
ClassMethod Before(a As %List, b As %List) As %Boolean [ Private ]
{
	for i = 1:1:4 {
		set x = $listget(a, i), y = $listget(b, i)
		if x < y return 1
		if x > y return 0
	}
	quit $listget(b, 5) ] $listget(a, 5)
}

/// The backup suppliers of one supplier's parts, most units first: [{supplierId, name, units,
/// parts, leadTimeDays, latePct, onTimePct, promisedOnTimePct, items: [{productId, name, covers,
/// units}]}]. <var>kept</var>(supplier) is the share of deliveries that kept the promised date.
ClassMethod Calls(ByRef calls, ByRef names, ByRef share, ByRef kept) As %DynamicArray [ Private ]
{
	set b = ""
	for {
		set b = $order(calls(b), 1, units)
		quit:b=""
		set order(-units, b) = ""
	}
	set list = [], k = ""
	for {
		set k = $order(order(k))
		quit:k=""
		set b = ""
		for {
			set b = $order(order(k, b))
			quit:b=""
			set items = [], n = ""
			for {
				set n = $order(calls(b, "items", n), 1, item)
				quit:n=""
				do items.%Push(item)
			}
			do list.%Push({"supplierId":(b), "name":($get(names(b))), "units":(-k), "parts":(+$get(calls(b, "parts"))),
				"leadTimeDays":(+$get(calls(b, "lead"))), "latePct":(..Pct($get(share(b)), 1)),
				"onTimePct":(..Pct(1 - $get(share(b)), 1)), "promisedOnTimePct":(+$get(kept(b))), "items":(items)})
		}
	}
	quit list
}

// ------------------------------------------------------------------ store orders that cannot be packed

/// The next working day after a $HOROLOG day: Saturday and Sunday are skipped.
ClassMethod ShipDay(today As %Integer) As %Integer
{
	set day = today + 1
	for {
		set weekday = $zdate(day, 10)
		quit:(weekday'=0)&&(weekday'=6)
		set day = day + 1
	}
	quit day
}

/// The last working day up to a $HOROLOG day: for a Saturday or a Sunday, the Friday before it.
ClassMethod WorkingDay(day As %Integer) As %Integer
{
	set weekday = $zdate(day, 10)
	quit day - $select(weekday = 6:1, weekday = 0:2, 1:0)
}

/// The last day on which an order that takes <var>lead</var> days still arrives by the ship day, or ""
/// when that day has passed (all days in $HOROLOG format; lead times are calendar days).
ClassMethod OrderDay(shipDay As %Integer, lead As %Integer, today As %Integer) As %String [ CodeMode = expression ]
{
$select((shipDay - lead) < today:"", 1:shipDay - lead)
}

/// "Monday" for a $HOROLOG day.
ClassMethod DayName(day As %Integer) As %String [ CodeMode = expression ]
{
$piece("Sunday,Monday,Tuesday,Wednesday,Thursday,Friday,Saturday", ",", $zdate(day, 10) + 1)
}

/// Great-circle distance in km between two points given as "latitude,longitude", or "" when one of
/// them is missing.
ClassMethod Km(a As %String, b As %String) As %String
{
	if ($length(a, ",") '= 2) || ($length(b, ",") '= 2) quit ""
	set rad = $zpi / 180
	set lat1 = $zstrip($piece(a, ",", 1), "<>W") * rad, lon1 = $zstrip($piece(a, ",", 2), "<>W") * rad
	set lat2 = $zstrip($piece(b, ",", 1), "<>W") * rad, lon2 = $zstrip($piece(b, ",", 2), "<>W") * rad
	set h = ($zsin((lat2 - lat1) / 2) ** 2) + ($zcos(lat1) * $zcos(lat2) * ($zsin((lon2 - lon1) / 2) ** 2))
	if h > 1 set h = 1
	quit 2 * 6371.0088 * $zarcsin($zsqr(h))
}

/// Every supplier's name, the share of its deliveries (up to the day <var>today</var>) that arrived
/// more than LATEHOURS after the requested time (0 to 1), the percentage that kept the promised
/// (committed) time by the same rule, and the number that did not.
ClassMethod LateShares(today As %Integer, Output share, Output names, Output kept, Output latePromised) [ Private ]
{
	kill share, names, kept, latePromised
	set rs = ##class(HRCT.Util.SQL).Run("SELECT supplierId, actualTimeOfArrival, requestedTimeOfArrival, committedTimeOfArrival FROM SC_Data.SupplyShipment WHERE actualTimeOfArrival IS NOT NULL")
	while rs.%Next() {
		set id = rs.%Get("supplierId"), arrived = rs.%Get("actualTimeOfArrival")
		set day = ##class(HRCT.Util.SQL).Day(arrived)
		if (id = "") || (day = "") || (day > today) continue
		set count(id) = $get(count(id)) + 1
		set hours = ##class(HRCT.Util.SQL).Hours(rs.%Get("requestedTimeOfArrival"), arrived)
		if (hours '= "") && (hours > ..#LATEHOURS) set late(id) = $get(late(id)) + 1
		set hours = ##class(HRCT.Util.SQL).Hours(rs.%Get("committedTimeOfArrival"), arrived)
		if (hours '= "") && (hours > ..#LATEHOURS) set latePromised(id) = $get(latePromised(id)) + 1
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, name FROM SC_Data.Supplier")
	while rs.%Next() {
		set id = rs.%Get("uid")
		if id = "" continue
		set n = +$get(count(id))
		set names(id) = rs.%Get("name"), share(id) = $select(n:$get(late(id)) / n, 1:0)
		set kept(id) = ..Pct(n - $get(latePromised(id)), n)
	}
}

/// Serve the orders <var>order</var>(1..n) in that order from <var>stock</var>(part): an order gets
/// all the parts it needs (<var>need</var>(order, part)) or none, and an order that gets none takes
/// nothing. Returns <var>packed</var>(order) for the orders served and <var>short</var>(order, part)
/// for the parts the others were short of.
ClassMethod Allocate(ByRef order, ByRef need, ByRef stock, Output packed, Output short) [ Private ]
{
	kill packed, short
	merge left = stock
	for i = 1:1:+$get(order) {
		set o = order(i), ok = 1, c = ""
		for {
			set c = $order(need(o, c), 1, units)
			quit:c=""
			if +$get(left(c)) < units set ok = 0, short(o, c) = ""
		}
		if 'ok continue
		set c = ""
		for {
			set c = $order(need(o, c), 1, units)
			quit:c=""
			set left(c) = left(c) - units
		}
		set packed(o) = 1
	}
}

/// What <method>Packing</method> and <method>WhatIf</method> count with, read from SC_Data: the lots
/// (lots(part, expiration day) = units), the store orders whose committed ship date is on or before
/// <var>lastDay</var> (due(order) = $lb(committed ship day, requested delivery day, customer)), the units
/// each still needs (need(order, part)) and the value of its baskets still to ship (value(order)).
/// Days are in $HOROLOG format.
ClassMethod Demand(lastDay As %Integer, Output lots, Output due, Output need, Output value) [ Private ]
{
	kill lots, due, need, value
	set rs = ##class(HRCT.Util.SQL).Run("SELECT productId, quantity, expirationDate FROM SC_Data.ProductInventory WHERE quantity > 0")
	while rs.%Next() {
		set p = rs.%Get("productId"), day = ##class(HRCT.Util.SQL).Day(rs.%Get("expirationDate"))
		if (p = "") || (day = "") continue
		set lots(p, day) = $get(lots(p, day)) + rs.%Get("quantity")
	}
	// recipes
	set rs = ##class(HRCT.Util.SQL).Run("SELECT productId, itemId, quantity, isAlternate FROM SC_Data.BOM")
	while rs.%Next() {
		set p = rs.%Get("productId"), c = rs.%Get("itemId")
		if (p = "") || (c = "") || (+rs.%Get("isAlternate") = 1) continue
		set recipe(p, c) = $get(recipe(p, c)) + rs.%Get("quantity")
	}
	// what has left already, per order line
	set rs = ##class(HRCT.Util.SQL).Run("SELECT salesOrderLineId, quantityShipped FROM SC_Data.SalesShipmentLine")
	while rs.%Next() {
		set line = rs.%Get("salesOrderLineId")
		if line '= "" set shipped(line) = $get(shipped(line)) + rs.%Get("quantityShipped")
	}
	// orders due and what each still needs
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, customerId, committedShipDate, requestedDeliveryDate FROM SC_Data.SalesOrder WHERE orderStatus IN ('Open', 'PartialShip')")
	while rs.%Next() {
		set o = rs.%Get("uid"), committed = ##class(HRCT.Util.SQL).Day(rs.%Get("committedShipDate"))
		if (o = "") || (committed = "") || (committed > lastDay) continue
		set due(o) = $listbuild(committed, +##class(HRCT.Util.SQL).Day(rs.%Get("requestedDeliveryDate")), rs.%Get("customerId"))
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, salesOrderId, productId, quantity, ""value"" AS amount FROM SC_Data.SalesOrderLine")
	while rs.%Next() {
		set o = rs.%Get("salesOrderId"), p = rs.%Get("productId"), line = rs.%Get("uid"), quantity = +rs.%Get("quantity")
		if (o = "") || (p = "") || (quantity <= 0) continue
		if '$data(due(o)) continue
		set left = quantity - $select(line = "":0, 1:+$get(shipped(line)))
		if left <= 0 continue
		set value(o) = $get(value(o)) + ((rs.%Get("amount") / quantity) * left)
		if $data(recipe(p)) {
			set c = ""
			for {
				set c = $order(recipe(p, c), 1, units)
				quit:c=""
				set need(o, c) = $get(need(o, c)) + (units * left)
			}
		} else {
			set need(o, p) = $get(need(o, p)) + left
		}
	}
}

/// Units of every part in the lots that can ship on <var>shipDay</var>: they expire more than the ship
/// window (21 days) after it.
ClassMethod Usable(ByRef lots, shipDay As %Integer, Output usable) [ Private ]
{
	kill usable
	set window = ##class(HRCT.AsOf).ShipWindowDays(), p = ""
	for {
		set p = $order(lots(p))
		quit:p=""
		set day = shipDay + window
		for {
			set day = $order(lots(p, day), 1, units)
			quit:day=""
			set usable(p) = $get(usable(p)) + units
		}
	}
}

/// The orders due by <var>shipDay</var> in the order they are served, order(1..order): by committed ship
/// date, requested delivery date and id.
ClassMethod Queue(ByRef due, ByRef need, shipDay As %Integer, Output order) [ Private ]
{
	kill order
	set o = ""
	for {
		set o = $order(need(o))
		quit:o=""
		if $listget(due(o), 1) > shipDay continue
		set seq($listget(due(o), 1), $listget(due(o), 2), o) = ""
	}
	set order = 0, a = ""
	for {
		set a = $order(seq(a))
		quit:a=""
		set b = ""
		for {
			set b = $order(seq(a, b))
			quit:b=""
			set o = ""
			for {
				set o = $order(seq(a, b, o))
				quit:o=""
				set order = order + 1, order(order) = o
			}
		}
	}
}

/// Which store orders can be packed, and which part stops the others (the contest's "baskets can't
/// be packed"). The ship day is the next working day after the as-of date. A store order is due
/// when its status is Open or PartialShip, its committed ship date is on or before the ship day and
/// something is left to ship (line quantity minus the quantity shipped for that line). It needs the
/// quantity left times the basket's recipe (SC_Data.BOM without alternates). A lot can be used when
/// it expires more than the ship window (21 days) after the ship day. Orders are served by committed
/// ship date, requested delivery date and id, and an order gets all its parts or none.
/// <p>For every part that stops an order: the units usable, needed by all orders due and missing;
/// the shipments on the way that carry it, overdue against the promised date first, with the
/// distance from their last position to their destination; and the supplier that can deliver the
/// missing units by the ship day (<method>Backup</method>, own dataset), leaving out the suppliers
/// of the overdue shipments. "earliest" is the first day on which a shipment can be here at TRUCKDAYKM
/// km of road a day, "" when its position is not known; "orderBy" the last day on which an order to the
/// backup supplier still arrives by the ship day, "" when it is too late for that ("inTime" false).</p>
/// {asOf, shipDay, shipDayName, shipWindowDays, due, dueValue, packable, packableValue, blocked,
/// blockedValue, packableWithMissing, late: {orders, value, packable} (due orders past their
/// committed ship date), stores, blockedFrom, blockedTo, parts: [{productId, name, usable, needed,
/// missing, orders, value, shipments: [{uid, short, supplierId, supplierName, units, promised, eta,
/// overdue, daysOverdue, byShipDay, km, miles, earliest}], backup: {what Backup returns, inTime,
/// arrives, arrivesName, orderBy, orderByName, cost, onTimePct, promisedOnTimePct}}], blockedOrders:
/// [{orderId, customerId, customer, committedShipDate, value, parts}]}.
ClassMethod Packing(asOf As %String = "") As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf), today = $zdateh(asOf, 3)
	set shipDay = ..ShipDay(today), window = ##class(HRCT.AsOf).ShipWindowDays()
	do ..Products(.info, .cost)
	do ..Demand(shipDay, .lots, .due, .need, .value)
	do ..Usable(.lots, shipDay, .usable)
	do ..Queue(.due, .need, shipDay, .order)
	do ..Allocate(.order, .need, .usable, .packed, .short)
	set (dueValue, packable, packableValue, blocked, blockedValue, late, lateValue, latePackable) = 0
	set (firstBlocked, lastBlocked) = "", blockedOrders = []
	for i = 1:1:order {
		set o = order(i), committed = $listget(due(o), 1), v = +$get(value(o)), isLate = (committed < today)
		set dueValue = dueValue + v
		if isLate set late = late + 1, lateValue = lateValue + v
		set c = ""
		for {
			set c = $order(need(o, c), 1, units)
			quit:c=""
			set needed(c) = $get(needed(c)) + units
		}
		if $data(packed(o)) {
			set packable = packable + 1, packableValue = packableValue + v
			if isLate set latePackable = latePackable + 1
			continue
		}
		set blocked = blocked + 1, blockedValue = blockedValue + v
		set customer = $listget(due(o), 3)
		if customer '= "" set stores(customer) = ""
		if (firstBlocked = "") || (committed < firstBlocked) set firstBlocked = committed
		if committed > lastBlocked set lastBlocked = committed
		set parts = [], c = ""
		for {
			set c = $order(short(o, c))
			quit:c=""
			set block(c) = $get(block(c)) + 1, blockValue(c) = $get(blockValue(c)) + v
			do parts.%Push(c)
		}
		do blockedOrders.%Push({"orderId":(o), "customerId":(customer), "customer":(..Lookup("customerName", customer)),
			"committedShipDate":($zdate(committed, 3)), "value":(..Money(v)), "parts":(parts)})
	}
	set stores = 0, customer = ""
	for {
		set customer = $order(stores(customer))
		quit:customer=""
		set stores = stores + 1
	}
	// with the missing units in the building
	merge more = usable
	set c = ""
	for {
		set c = $order(block(c))
		quit:c=""
		set more(c) = +$get(needed(c))
	}
	do ..Allocate(.order, .need, .more, .packedMore)
	set packableMore = 0, o = ""
	for {
		set o = $order(packedMore(o))
		quit:o=""
		set packableMore = packableMore + 1
	}
	do ..Shipments(.block, today, shipDay, .ships)
	do ..Capacity(.offers)
	do ..LateShares(today, .share, .names, .kept)
	set c = ""
	for {
		set c = $order(block(c), 1, orders)
		quit:c=""
		// the suppliers of the overdue shipments are no backup
		kill excluded
		set shipments = ships(c), iter = shipments.%GetIterator()
		while iter.%GetNext(.k, .ship) {
			if ship.overdue && (ship.supplierId '= "") set excluded(ship.supplierId) = ""
		}
		set missing = needed(c) - $get(usable(c))
		set part = {"productId":(c), "name":($listget($get(info(c)), 1)), "usable":(+$get(usable(c))), "needed":(+needed(c)),
			"missing":(missing), "orders":(+orders), "value":(..Money($get(blockValue(c)))), "shipments":(shipments)}
		set backup = ..Backup(c, missing, "", .offers, .share, .names, $get(cost(c)), shipDay - today, .excluded), inTime = 1
		if '$isobject(backup) {
			// nobody delivers by the ship day: the earliest supplier within BACKUPLEADDAYS days, too late for that day
			set backup = ..Backup(c, missing, "", .offers, .share, .names, $get(cost(c)), ..#BACKUPLEADDAYS, .excluded, 1), inTime = 0
		}
		if $isobject(backup) {
			do backup.%Set("inTime", inTime, "boolean")
			set arrives = today + backup.leadTimeDays
			set backup.arrives = $zdate(arrives, 3), backup.arrivesName = ..DayName(arrives)
			set orderBy = ..OrderDay(shipDay, backup.leadTimeDays, today)
			set backup.orderBy = $select(orderBy = "":"", 1:$zdate(orderBy, 3)), backup.orderByName = $select(orderBy = "":"", 1:..DayName(orderBy))
			set backup.cost = ..Money(backup.covers * backup.unitCost)
			set backup.onTimePct = ..Pct(1 - $get(share(backup.supplierId)), 1), backup.promisedOnTimePct = +$get(kept(backup.supplierId))
			set part.backup = backup
		} else {
			do part.%Set("backup", "", "null")
		}
		set byValue(-$get(blockValue(c)), c) = part
	}
	set parts = [], k = ""
	for {
		set k = $order(byValue(k))
		quit:k=""
		set c = ""
		for {
			set c = $order(byValue(k, c), 1, part)
			quit:c=""
			do parts.%Push(part)
		}
	}
	quit {
		"asOf":(asOf), "shipDay":($zdate(shipDay, 3)), "shipDayName":(..DayName(shipDay)), "shipWindowDays":(window),
		"due":(+order), "dueValue":(..Money(dueValue)), "packable":(packable), "packableValue":(..Money(packableValue)),
		"blocked":(blocked), "blockedValue":(..Money(blockedValue)), "packableWithMissing":(packableMore),
		"late":{"orders":(late), "value":(..Money(lateValue)), "packable":(latePackable)},
		"stores":(+stores), "blockedFrom":($select(firstBlocked = "":"", 1:$zdate(firstBlocked, 3))),
		"blockedTo":($select(lastBlocked = "":"", 1:$zdate(lastBlocked, 3))),
		"parts":(parts), "blockedOrders":(blockedOrders)
	}
}

/// The shipments on the way on <var>today</var> (not delivered by then) that carry the parts which are the
/// subscripts of <var>parts</var>: list(part) = the "shipments" of <method>Packing</method>, the overdue ones
/// first, then by promised date, the nearer one first. "byShipDay" means promised by <var>shipDay</var>.
ClassMethod Shipments(ByRef parts, today As %Integer, shipDay As %Integer, Output list) [ Private ]
{
	kill list
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, latitude, longitude FROM SC_Data.Location")
	while rs.%Next() {
		set id = rs.%Get("uid"), lat = $zstrip(rs.%Get("latitude"), "<>W"), lon = $zstrip(rs.%Get("longitude"), "<>W")
		if (id '= "") && (lat '= "") && (lon '= "") set place(id) = lat_","_lon
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, name FROM SC_Data.Supplier")
	while rs.%Next() {
		set id = rs.%Get("uid")
		if id '= "" set names(id) = rs.%Get("name")
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, supplierId, actualTimeOfArrival, committedTimeOfArrival, estimatedTimeOfArrival, latestCoordinate, destinationLocationId FROM SC_Data.SupplyShipment")
	while rs.%Next() {
		set s = rs.%Get("uid"), arrived = ##class(HRCT.Util.SQL).Day(rs.%Get("actualTimeOfArrival"))
		if (s = "") || ((arrived '= "") && (arrived <= today)) continue
		set way(s) = $listbuild(rs.%Get("supplierId"), ##class(HRCT.Util.SQL).Day(rs.%Get("committedTimeOfArrival")),
			##class(HRCT.Util.SQL).Day(rs.%Get("estimatedTimeOfArrival")), rs.%Get("latestCoordinate"), rs.%Get("destinationLocationId"))
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT supplyShipmentId, productId, quantityShipped FROM SC_Data.SupplyShipmentLine")
	while rs.%Next() {
		set s = rs.%Get("supplyShipmentId"), p = rs.%Get("productId")
		if (s = "") || (p = "") continue
		if '$data(parts(p)) continue
		if '$data(way(s)) continue
		set carried(p, s) = $get(carried(p, s)) + rs.%Get("quantityShipped")
	}
	set c = ""
	for {
		set c = $order(parts(c))
		quit:c=""
		kill sorted, distance
		set s = ""
		for {
			set s = $order(carried(c, s), 1, units)
			quit:s=""
			set w = way(s), promised = $listget(w, 2), to = $listget(w, 5)
			set km = ..Km($listget(w, 4), $select(to = "":"", 1:$get(place(to))))
			set distance(s) = km
			// overdue first, then by promised date, the nearer one first
			set sorted($select((promised '= "") && (promised < today):0, 1:1), +promised, $select(km = "":999999, 1:+km), s) = units
		}
		set shipments = [], k = ""
		for {
			set k = $order(sorted(k))
			quit:k=""
			set d = ""
			for {
				set d = $order(sorted(k, d))
				quit:d=""
				set far = ""
				for {
					set far = $order(sorted(k, d, far))
					quit:far=""
					set s = ""
					for {
						set s = $order(sorted(k, d, far, s), 1, units)
						quit:s=""
						set w = way(s), supplier = $listget(w, 1), promised = $listget(w, 2), eta = $listget(w, 3), km = distance(s)
						set item = {"uid":(s), "short":($extract(s, 1, 8)), "supplierId":(supplier),
							"supplierName":($select(supplier = "":"", 1:$get(names(supplier)))), "units":(+units),
							"promised":($select(promised = "":"", 1:$zdate(promised, 3))), "eta":($select(eta = "":"", 1:$zdate(eta, 3))),
							"daysOverdue":($select(k = 0:today - promised, 1:0))}
						do item.%Set("overdue", (k = 0), "boolean")
						do item.%Set("byShipDay", ((promised '= "") && (promised <= shipDay)), "boolean")
						if km = "" {
							do item.%Set("km", "", "null"), item.%Set("miles", "", "null")
						} else {
							set item.km = +$normalize(km, 0), item.miles = +$normalize(km / 1.609344, 0)
						}
						set item.earliest = $select(km = "":"", 1:$zdate(today + ((km * ..#ROADFACTOR) \ ..#TRUCKDAYKM), 3))
						do shipments.%Push(item)
					}
				}
			}
		}
		set list(c) = shipments
	}
}

/// What ships if more units of a missing part are in the building by the next ship day: the answer for that
/// day and for the ship days after it (<var>days</var> in all). There is no rule of its own: the orders,
/// recipes, lots and the order of serving are those of <method>Packing</method>, allocated once without the
/// units and once with them. A later ship day has all the orders due by then and the lots in the
/// building today that can still ship then: nothing leaves and nothing else arrives in between.
/// <p><var>productId</var>: by default the part whose waiting orders are worth the most on the next ship
/// day. <var>shipmentId</var>, the uid of a shipment on the way with that part (or its first 8 characters),
/// takes the place of <var>packs</var>: the units it carries count from the first ship day on which it can
/// be here ("earliest" of <method>Packing</method>).</p>
/// <p>"ships" are the orders that wait without the units and can be packed with them, in the order they are
/// served; "displaced" those that can be packed without the units and wait with them, because an older
/// order gets its parts now and takes the last units of some part. "stillMissing" are the parts that
/// stop the orders that wait with the units, the one that stops the most money first.</p>
/// <p>"nextShortage": the first ship day on which orders wait although the units are here, how many, and the
/// part that stops them; null when the units are too few for the first day. When it is another part,
/// "shipment" is the truck to ask about, picked as <method>Packing</method> orders them: the first one with the
/// part that is overdue or promised by that day and can be here by then. "others" are the other shipments with
/// the part that are overdue or promised by that day: what the shortage leaves out, and why the call is a
/// safeguard. "stillBlockedWithNext" are the orders that still wait when the truck arrives too; it counts from the
/// first ship day on which it can be here.</p>
/// {asOf, productId, name, packs, shipment: {uid, short, supplierId, supplierName, units, earliest} or null,
/// days: [{shipDay, shipDayName, due, blocked, blockedValue, missing, packs, ships: [{orderId, customerId,
/// customer, committedShipDate, units, value}], shipsValue, displaced: [the same], displacedValue,
/// stillBlocked, stillBlockedValue, stillMissing: [{productId, name, missing}], stillBlockedWithNext}],
/// nextShortage: {shipDay, shipDayName, orders, productId, name, missing, shipment: {as in Packing} or null,
/// others: {shipments, units, overdue: [{short, supplierName, units}]}, null for today's part} or null}, or ""
/// when no order due by the next ship day waits for the part, or the shipment does not carry it.
ClassMethod WhatIf(asOf As %String = "", packs As %Integer = 0, productId As %String = "", shipmentId As %String = "", days As %Integer = 5) As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf), shipDay(1) = ..ShipDay($zdateh(asOf, 3))
	for d = 2:1:days { set shipDay(d) = ..ShipDay(shipDay(d - 1)) }
	do ..Demand(shipDay(days), .lots, .due, .need, .value)
	do ..Usable(.lots, shipDay(1), .usable)
	do ..Queue(.due, .need, shipDay(1), .order)
	do ..Allocate(.order, .need, .usable, .packed, .short)
	do ..Stopped(.short, .value, .worth, .byWorth)
	if productId = "" {
		set v = $order(byWorth(""))
		if v '= "" set productId = $order(byWorth(v, ""))
	}
	if (productId = "") || '$data(worth(productId)) quit ""
	set truck = ""
	if shipmentId '= "" {
		set parts = ..Cached("Packing", asOf).parts.%GetIterator()
		while parts.%GetNext(.k, .part) {
			if part.productId '= productId continue
			set ships = part.shipments.%GetIterator()
			while ships.%GetNext(.j, .ship) {
				if (ship.uid '= shipmentId) && (ship.short '= shipmentId) continue
				set truck = {"uid":(ship.uid), "short":(ship.short), "supplierId":(ship.supplierId), "supplierName":(ship.supplierName), "units":(ship.units), "earliest":(ship.earliest)}
			}
		}
		if '$isobject(truck) quit ""
		set packs = truck.units
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, name FROM SC_Data.Product")
	while rs.%Next() { set names(rs.%Get("uid")) = rs.%Get("name") }
	set result = {"asOf":(asOf), "productId":(productId), "name":($get(names(productId))), "packs":(+packs), "shipment":null, "days":[]}
	if $isobject(truck) set result.shipment = truck
	for d = 1:1:days {
		do ..Usable(.lots, shipDay(d), .usable)
		do ..Queue(.due, .need, shipDay(d), .order)
		do ..Allocate(.order, .need, .usable, .packed)
		set extra = +packs
		if $isobject(truck) && (truck.earliest '= "") && ($zdateh(truck.earliest, 3) > shipDay(d)) set extra = 0
		kill more, needed
		merge more = usable
		set more(productId) = $get(more(productId)) + extra
		do ..Allocate(.order, .need, .more, .packedMore, .short)
		set (blocked, blockedValue, shipsValue, displacedValue, still, stillValue) = 0, ships = [], displaced = []
		for i = 1:1:order {
			set o = order(i), v = +$get(value(o)), before = $data(packed(o)), after = $data(packedMore(o)), c = ""
			for {
				set c = $order(need(o, c), 1, units)
				quit:c=""
				set needed(c) = $get(needed(c)) + units
			}
			if 'before set blocked = blocked + 1, blockedValue = blockedValue + v
			if 'after set still = still + 1, stillValue = stillValue + v
			if before = after continue
			set row = {"orderId":(o), "customerId":($listget(due(o), 3)), "customer":(..Lookup("customerName", $listget(due(o), 3))),
				"committedShipDate":($zdate($listget(due(o), 1), 3)), "units":(+$get(need(o, productId))), "value":(..Money(v))}
			if after {
				do ships.%Push(row)
				set shipsValue = shipsValue + v
			} else {
				do displaced.%Push(row)
				set displacedValue = displacedValue + v
			}
		}
		set missing = $get(needed(productId)) - $get(usable(productId)), stillMissing = []
		do ..Stopped(.short, .value, .worth, .byWorth)
		set v = ""
		for {
			set v = $order(byWorth(v))
			quit:v=""
			set c = ""
			for {
				set c = $order(byWorth(v, c))
				quit:c=""
				do stillMissing.%Push({"productId":(c), "name":($get(names(c))), "missing":(needed(c) - $get(more(c)))})
			}
		}
		do result.days.%Push({
			"shipDay":($zdate(shipDay(d), 3)), "shipDayName":(..DayName(shipDay(d))), "due":(+order),
			"blocked":(blocked), "blockedValue":(..Money(blockedValue)), "missing":($select(missing > 0:missing, 1:0)), "packs":(extra),
			"ships":(ships), "shipsValue":(..Money(shipsValue)), "displaced":(displaced), "displacedValue":(..Money(displacedValue)),
			"stillBlocked":(still), "stillBlockedValue":(..Money(stillValue)), "stillMissing":(stillMissing), "stillBlockedWithNext":null
		})
	}
	// the next shortage
	do result.%Set("nextShortage", "", "null")
	set day = result.days.%Get(0), next = ""
	if 'day.packs quit result
	for d = 1:1:days {
		set day = result.days.%Get(d - 1)
		if 'day.stillBlocked continue
		set part = day.stillMissing.%Get(0)
		// orders that wait for the part itself on the first day: the units are too few
		if (d > 1) || (part.productId '= productId) set next = {"shipDay":(day.shipDay), "shipDayName":(day.shipDayName), "orders":(day.stillBlocked), "productId":(part.productId), "name":(part.name), "missing":(part.missing), "shipment":null, "others":null}
		quit
	}
	if '$isobject(next) quit result
	set result.nextShortage = next
	// the trucks of the first part are in Packing
	if next.productId = productId quit result
	set carry(next.productId) = ""
	do ..Shipments(.carry, $zdateh(asOf, 3), $zdateh(next.shipDay, 3), .trucks)
	set iter = trucks(next.productId).%GetIterator(), second = "", others = {"shipments":0, "units":0, "overdue":[]}
	while iter.%GetNext(.k, .ship) {
		if ('ship.overdue) && ('ship.byShipDay) continue
		if '$isobject(second) && '(ship.earliest ] next.shipDay) {
			set second = ship
			continue
		}
		set others.shipments = others.shipments + 1, others.units = others.units + ship.units
		if ship.overdue do others.overdue.%Push({"short":(ship.short), "supplierName":(ship.supplierName), "units":(ship.units)})
	}
	set next.others = others
	if '$isobject(second) quit result
	set next.shipment = second
	for d = 1:1:days {
		set day = result.days.%Get(d - 1)
		do ..Usable(.lots, shipDay(d), .usable)
		do ..Queue(.due, .need, shipDay(d), .order)
		set usable(productId) = $get(usable(productId)) + day.packs
		if '(second.earliest ] day.shipDay) set usable(next.productId) = $get(usable(next.productId)) + second.units
		do ..Allocate(.order, .need, .usable, .packed)
		set still = 0
		for i = 1:1:order { if '$data(packed(order(i))) set still = still + 1 }
		set day.stillBlockedWithNext = still
	}
	quit result
}

/// The next shortage once there is enough of today's missing part: "nextShortage" of <method>WhatIf</method>
/// for more units than all orders need. "" when nothing waits today, or nothing runs short after it.
ClassMethod NextShortage(asOf As %String = "") As %DynamicObject
{
	set data = ..WhatIf(asOf, 999999)
	quit $select($isobject(data):data.nextShortage, 1:"")
}

/// The parts that stop orders, from the <var>short</var> of <method>Allocate</method>: worth(part) = value of
/// the orders it stops, byWorth(-value, part) for the part that stops the most money first.
ClassMethod Stopped(ByRef short, ByRef value, Output worth, Output byWorth) [ Private ]
{
	kill worth, byWorth
	set o = ""
	for {
		set o = $order(short(o))
		quit:o=""
		set c = ""
		for {
			set c = $order(short(o, c))
			quit:c=""
			set worth(c) = $get(worth(c)) + $get(value(o))
		}
	}
	set c = ""
	for {
		set c = $order(worth(c), 1, v)
		quit:c=""
		set byWorth(-v, c) = ""
	}
}

/// One field of one part from <method>Packing</method>, for the basket cube: "blocking" (1 when store
/// orders wait for it), "missing" (units), "orders" (store orders that wait) or "value" (their value).
/// 0 for products nothing waits for.
ClassMethod PartFact(productId As %String, field As %String) As %String
{
	set iter = ..Cached("Packing").parts.%GetIterator()
	while iter.%GetNext(.k, .part) {
		if part.productId = productId return $select(field = "blocking":1, 1:+part.%Get(field))
	}
	quit 0
}

// ------------------------------------------------------------------ helpers for the delivery, order and capacity cubes

/// A stored timestamp as ODBC text (YYYY-MM-DD HH:MM:SS), whether it is text or a %PosixTime value.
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

/// A supply shipment on the as-of date, against its requested time of arrival: Late (more than
/// LATEHOURS after), Early (more than LATEHOURS before), On time, or In transit (not arrived by the
/// as-of date). The same rule as <method>Suppliers</method>.
ClassMethod DeliveryStatus(requested As %String, actual As %String) As %String
{
	set arrived = ##class(HRCT.AsOf).ToHorolog(actual)
	if (arrived = "") || (arrived > ##class(HRCT.AsOf).Horolog()) quit "In transit"
	set hours = ##class(HRCT.Util.SQL).Hours(..Odbc(requested), ..Odbc(actual))
	if hours = "" quit "On time"
	quit $select(hours > ..#LATEHOURS:"Late", hours < (-..#LATEHOURS):"Early", 1:"On time")
}

/// Day of arrival (YYYY-MM-DD) of a supply shipment that arrived by the as-of date, else "".
ClassMethod ArrivalDay(actual As %String) As %String
{
	set arrived = ##class(HRCT.AsOf).ToHorolog(actual)
	if (arrived = "") || (arrived > ##class(HRCT.AsOf).Horolog()) quit ""
	quit $zdate(arrived, 3)
}

/// 1 when the shipment arrived by the as-of date more than LATEHOURS after the requested time.
ClassMethod IsLate(requested As %String, actual As %String) As %Integer [ CodeMode = expression ]
{
..DeliveryStatus(requested, actual) = "Late"
}

/// Hours between the requested time and the arrival of a shipment that arrived by the as-of date
/// (negative when early), else "".
ClassMethod HoursLate(requested As %String, actual As %String) As %String
{
	if ..ArrivalDay(actual) = "" quit ""
	quit ##class(HRCT.Util.SQL).Hours(..Odbc(requested), ..Odbc(actual))
}

/// A purchase order on the as-of date: Closed, Past due (not closed, requested for delivery on or
/// before the as-of date), Due in 7 days (DUEDAYS: requested 1 to 7 days after it), Later, or
/// No date.
ClassMethod DueWindow(orderId As %String) As %String
{
	set info = ..Lookup("orderDue", orderId)
	if info = "" quit "No date"
	if $zconvert($listget(info, 1), "U") = "CLOSED" quit "Closed"
	set day = $listget(info, 2), today = ##class(HRCT.AsOf).Horolog()
	if day = "" quit "No date"
	quit $select(day <= today:"Past due", day <= (today + ..#DUEDAYS):"Due in 7 days", 1:"Later")
}

/// Requested delivery day (YYYY-MM-DD) of a purchase order that is not closed, else "".
ClassMethod DueDay(orderId As %String) As %String
{
	set info = ..Lookup("orderDue", orderId)
	if (info = "") || ($zconvert($listget(info, 1), "U") = "CLOSED") || ($listget(info, 2) = "") quit ""
	quit $zdate($listget(info, 2), 3)
}

/// Name of the supplier whose site (Location uid) holds a capacity record.
ClassMethod SiteSupplierName(facilityId As %String) As %String [ CodeMode = expression ]
{
..Lookup("supplierName", ..Lookup("siteSupplier", facilityId))
}

/// One field of the supplier whose site holds a capacity record (see <method>SupplierFact</method>).
ClassMethod SiteSupplierFact(facilityId As %String, field As %String) As %String [ CodeMode = expression ]
{
..SupplierFact(..Lookup("siteSupplier", facilityId), field)
}

// ------------------------------------------------------------------ tile 2: lots and expiry

/// Lots in stock by days left on the as-of date: {asOf, shipWindowDays, totalLots, totalUnits,
/// totalValue, bands: {expired, window, shipFirst, later: {lots, units, value}}, windowPct,
/// expiredPct, expiredLots: [...], shipFirstLots: [...], sensitive: {categories, lots, units, value},
/// shipToday: {lots, units, value} (ship-first lots that no store takes on the next ship day; each
/// ship-first lot says so in "today" and names its last day in "lastDay" and "lastDayName": the last
/// working day on which it has more than the ship window left), shipDay, shipDayName,
/// sites: {locationId: {expired..., window..., shipFirst...}}}. "window" = 1 to 21 days left (too
/// soon to ship), "shipFirst" = 22 to 28 (leaves the window within 7 days), "later" = 29 or more.
ClassMethod Stock(asOf As %String = "") As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf), today = $zdateh(asOf, 3)
	set window = ##class(HRCT.AsOf).ShipWindowDays(), shipFirst = window + ..#SHIPFIRSTDAYS
	// a lot with more than the window left today but not on the next ship day must leave today
	set shipDay = ..ShipDay(today), lastCall = window + (shipDay - today)
	set shipToday = {"lots":0, "units":0, "value":0}
	do ..Products(.info, .cost)
	set sensitive = ","_..#SENSITIVE_","
	set bands = {}, sites = {}
	for b = "expired", "window", "shipFirst", "later" { do bands.%Set(b, {"lots":0, "units":0, "value":0}) }
	set (lots, units, value) = 0, sens = {"categories":[], "lots":0, "units":0, "value":0}
	for i = 1:1:$length(..#SENSITIVE, ",") { do sens.categories.%Push($piece(..#SENSITIVE, ",", i)) }
	set lists("expiredLots") = [], lists("shipFirstLots") = []
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, productId, siteLocationId, quantity, expirationDate FROM SC_Data.ProductInventory WHERE quantity > 0 ORDER BY expirationDate, uid")
	while rs.%Next() {
		set day = ##class(HRCT.Util.SQL).Day(rs.%Get("expirationDate"))
		if day = "" continue
		set left = day - today, q = +rs.%Get("quantity"), p = rs.%Get("productId")
		set v = q * $get(cost(p), 0), site = rs.%Get("siteLocationId")
		set band = $select(left <= 0:"expired", left <= window:"window", left <= shipFirst:"shipFirst", 1:"later")
		set node = bands.%Get(band)
		set node.lots = node.lots + 1, node.units = node.units + q, node.value = node.value + v
		if site '= "" {
			if '$isobject(sites.%Get(site)) {
				set fresh = {}
				for b = "expired", "window", "shipFirst", "later" { do fresh.%Set(b, {"lots":0, "units":0, "value":0}) }
				do sites.%Set(site, fresh)
			}
			set sn = sites.%Get(site).%Get(band)
			set sn.lots = sn.lots + 1, sn.units = sn.units + q, sn.value = sn.value + v
		}
		set lots = lots + 1, units = units + q, value = value + v
		set category = $listget($get(info(p)), 3)
		if (left > window) && (sensitive [ (","_category_",")) {
			set sens.lots = sens.lots + 1, sens.units = sens.units + q, sens.value = sens.value + v
		}
		if (band = "expired") || (band = "shipFirst") {
			set lot = {"uid":(rs.%Get("uid")), "productId":(p), "name":($listget($get(info(p)), 1)), "category":(category),
				"units":(q), "value":(..Money(v)), "expirationDate":(rs.%Get("expirationDate")), "daysLeft":(left), "site":(site)}
			if band = "shipFirst" {
				do lot.%Set("today", (left <= lastCall), "boolean")
				set lastDay = ..WorkingDay(day - window - 1)
				if lastDay < today set lastDay = today
				set lot.lastDay = $zdate(lastDay, 3), lot.lastDayName = ..DayName(lastDay)
				if left <= lastCall set shipToday.lots = shipToday.lots + 1, shipToday.units = shipToday.units + q, shipToday.value = shipToday.value + v
			}
			do lists(band_"Lots").%Push(lot)
		}
	}
	for b = "expired", "window", "shipFirst", "later" {
		set node = bands.%Get(b), node.value = ..Money(node.value)
	}
	set iter = sites.%GetIterator()
	while iter.%GetNext(.site, .siteNode) {
		for b = "expired", "window", "shipFirst", "later" {
			set sn = siteNode.%Get(b), sn.value = ..Money(sn.value)
		}
	}
	set sens.value = ..Money(sens.value), shipToday.value = ..Money(shipToday.value)
	set result = {
		"asOf":(asOf), "shipWindowDays":(window), "shipFirstDays":(..#SHIPFIRSTDAYS),
		"totalLots":(lots), "totalUnits":(units), "totalValue":(..Money(value)),
		"bands":(bands),
		"windowPct":(..Pct(bands.window.units, units)), "expiredPct":(..Pct(bands.expired.units, units)),
		"expiredLots":(lists("expiredLots")), "shipFirstLots":(lists("shipFirstLots")),
		"shipToday":(shipToday), "shipDay":($zdate(shipDay, 3)), "shipDayName":(..DayName(shipDay)),
		"sensitive":(sens), "sites":(sites)
	}
	quit result
}

/// Purchase value of a lot (quantity x unit purchase price), for the lot cube.
ClassMethod LotValue(productId As %String, quantity As %Numeric) As %Numeric
{
	quit ..Money(quantity * ..Lookup("cost", productId))
}

// ------------------------------------------------------------------ tile 3: store orders

/// Store orders (sales orders) past their committed delivery date on the as-of date: not Closed and
/// committed before the as-of date. {asOf, orders, value, inTransit: {orders, value}, notShipped:
/// {orders, value, list}, deliveredNotClosed, etaPassed, oldestCommitted, maxDaysLate, byCarrier:
/// [{id, name, orders, value}], byCustomer: [{id, name, orders, value}], dueThisWeek: {orders, value}}.
ClassMethod StoreOrders(asOf As %String = "") As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf), today = $zdateh(asOf, 3)
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, carrierId, actualTimeOfArrival, estimatedTimeOfArrival FROM SC_Data.SalesShipment")
	while rs.%Next() {
		if rs.%Get("uid") = "" continue
		set arrived = ##class(HRCT.Util.SQL).Day(rs.%Get("actualTimeOfArrival"))
		set ship(rs.%Get("uid")) = $listbuild(rs.%Get("carrierId"), (arrived '= "") && (arrived <= today), ##class(HRCT.Util.SQL).Day(rs.%Get("estimatedTimeOfArrival")))
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT salesOrderId, salesShipmentId FROM SC_Data.SalesShipmentLine")
	while rs.%Next() {
		set o = rs.%Get("salesOrderId"), s = rs.%Get("salesShipmentId")
		if (o '= "") && (s '= "") set byOrder(o, s) = ""
	}
	set (orders, value, transitOrders, transitValue, notShipped, notShippedValue, deliveredNotClosed, etaPassed, maxLate) = 0
	set (dueOrders, dueValue) = 0, oldest = "", notShippedList = []
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, customerId, committedDeliveryDate, orderValue FROM SC_Data.SalesOrder WHERE orderStatus <> 'Closed'")
	while rs.%Next() {
		set committed = ##class(HRCT.Util.SQL).Day(rs.%Get("committedDeliveryDate"))
		if committed = "" continue
		set uid = rs.%Get("uid"), amount = +rs.%Get("orderValue"), customer = rs.%Get("customerId")
		if uid = "" continue
		if customer = "" set customer = "unknown"
		if (committed >= today) && (committed <= (today + 7)) {
			set dueOrders = dueOrders + 1, dueValue = dueValue + amount
		}
		if committed >= today continue
		set orders = orders + 1, value = value + amount
		if (today - committed) > maxLate set maxLate = today - committed
		if (oldest = "") || (committed < oldest) set oldest = committed
		set cust(customer) = $get(cust(customer)) + 1, custValue(customer) = $get(custValue(customer)) + amount
		if '$data(byOrder(uid)) {
			set notShipped = notShipped + 1, notShippedValue = notShippedValue + amount
			do notShippedList.%Push({"orderId":(uid), "customerId":(customer), "customer":(..Lookup("customerName", customer)), "committedDeliveryDate":($zdate(committed, 3)), "value":(..Money(amount))})
			continue
		}
		set s = "", carrier = ""
		for {
			set s = $order(byOrder(uid, s))
			quit:s=""
			set info = $get(ship(s))
			if $listget(info, 2) continue
			set carrier = $listget(info, 1)
			set eta = $listget(info, 3)
			if (eta '= "") && (eta < today) set etaPassed = etaPassed + 1
			quit
		}
		if carrier = "" {
			set deliveredNotClosed = deliveredNotClosed + 1
			continue
		}
		set transitOrders = transitOrders + 1, transitValue = transitValue + amount
		set car(carrier) = $get(car(carrier)) + 1, carValue(carrier) = $get(carValue(carrier)) + amount
	}
	set result = {
		"asOf":(asOf), "orders":(orders), "value":(..Money(value)),
		"inTransit":{"orders":(transitOrders), "value":(..Money(transitValue))},
		"notShipped":{"orders":(notShipped), "value":(..Money(notShippedValue)), "list":(notShippedList)},
		"deliveredNotClosed":(deliveredNotClosed), "etaPassed":(etaPassed),
		"oldestCommitted":($select(oldest = "":"", 1:$zdate(oldest, 3))), "maxDaysLate":(maxLate),
		"dueThisWeek":{"orders":(dueOrders), "value":(..Money(dueValue))},
		"byCarrier":(..Ranked(.car, .carValue, "carrierName")),
		"byCustomer":(..Ranked(.cust, .custValue, "customerName"))
	}
	quit result
}

/// [{id, name, orders, value}] sorted by orders (most first), then id.
ClassMethod Ranked(ByRef counts, ByRef values, map As %String) As %DynamicArray [ Private ]
{
	set id = ""
	for {
		set id = $order(counts(id), 1, n)
		quit:id=""
		set order(-n, id) = ""
	}
	set list = [], k = ""
	for {
		set k = $order(order(k))
		quit:k=""
		set id = ""
		for {
			set id = $order(order(k, id))
			quit:id=""
			do list.%Push({"id":(id), "name":(..Lookup(map, id)), "orders":(-k), "value":(..Money($get(values(id))))})
		}
	}
	quit list
}

/// Delivery risk of a store order on the as-of date, for the store-order cube: Closed,
/// PastCommitted, DueToday, DueThisWeek, Later or NoCommittedDate.
ClassMethod OrderRisk(status As %String, committed As %String) As %String
{
	if $zconvert(status, "U") = "CLOSED" quit "Closed"
	set day = ##class(HRCT.AsOf).ToHorolog(committed)
	if day = "" quit "NoCommittedDate"
	set today = ##class(HRCT.AsOf).Horolog()
	quit $select(day < today:"PastCommitted", day = today:"DueToday", day <= (today + 7):"DueThisWeek", 1:"Later")
}

/// Days past the committed date of an open store order, as a band ("" when not late).
ClassMethod DaysLateBand(status As %String, committed As %String) As %String
{
	if ..OrderRisk(status, committed) '= "PastCommitted" quit ""
	set late = ##class(HRCT.AsOf).Horolog() - ##class(HRCT.AsOf).ToHorolog(committed)
	quit $select(late <= 2:"1 to 2 days", late <= 5:"3 to 5 days", 1:"6 days or more")
}

// ------------------------------------------------------------------ tile 4: baskets and plan

/// Revenue by basket (order lines of store orders placed up to the as-of date) and the demand plan
/// for the next PLANDAYS days compared with the units already booked to ship in those days:
/// {asOf, planFrom, planTo, revenue, plannedUnits, bookedUnits, plannedValue, bookedValue,
/// baskets: [{id, name, price, revenue, revenueUnits, planned, booked, plannedValue, bookedValue,
/// coveragePct, above, atRisk}]}.
ClassMethod Baskets(asOf As %String = "") As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf), today = $zdateh(asOf, 3)
	set from = today + 1, to = today + ..#PLANDAYS
	do ..Products(.info, .cost, .price)
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, orderPlacedDate, requestedShipDate FROM SC_Data.SalesOrder")
	while rs.%Next() {
		set order(rs.%Get("uid")) = $listbuild(##class(HRCT.Util.SQL).Day(rs.%Get("orderPlacedDate")), ##class(HRCT.Util.SQL).Day(rs.%Get("requestedShipDate")))
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT salesOrderId, productId, quantity, ""value"" AS amount FROM SC_Data.SalesOrderLine")
	while rs.%Next() {
		set o = rs.%Get("salesOrderId"), p = rs.%Get("productId")
		if (o = "") || (p = "") || '$data(order(o), dates) continue
		set placed = $listget(dates, 1), shipDay = $listget(dates, 2)
		if (placed '= "") && (placed <= today) {
			set revenue(p) = $get(revenue(p)) + rs.%Get("amount"), revenueUnits(p) = $get(revenueUnits(p)) + rs.%Get("quantity")
		}
		if (shipDay '= "") && (shipDay >= from) && (shipDay <= to) set booked(p) = $get(booked(p)) + rs.%Get("quantity")
	}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT productId, startDate, timeFrameDays, quantity FROM SC_Data.DemandPlan")
	while rs.%Next() {
		set p = rs.%Get("productId"), start = ##class(HRCT.Util.SQL).Day(rs.%Get("startDate")), length = +rs.%Get("timeFrameDays")
		if (p = "") || (start = "") || (length < 1) continue
		set end = start + length - 1
		set first = $select(start > from:start, 1:from), last = $select(end < to:end, 1:to)
		if last < first continue
		set planned(p) = $get(planned(p)) + ((rs.%Get("quantity") * (last - first + 1)) / length)
	}
	set result = {"asOf":(asOf), "planFrom":($zdate(from, 3)), "planTo":($zdate(to, 3)), "baskets":[]}
	set (tRevenue, tPlanned, tBooked, tPlannedValue, tBookedValue) = 0
	set p = ""
	for {
		set p = $order(info(p), 1, row)
		quit:p=""
		if $zconvert($listget(row, 2), "U") '= "PRODUCT" continue
		set unitPrice = $get(price(p), 0), plan = $get(planned(p), 0), book = +$get(booked(p))
		set above = (book > (plan + 0.000001))
		set entry = {
			"id":(p), "name":($listget(row, 1)), "price":(..Money(unitPrice)),
			"revenue":(..Money($get(revenue(p)))), "revenueUnits":(+$get(revenueUnits(p))),
			"planned":(+$normalize(plan, 2)), "booked":(book),
			"plannedValue":(..Money(plan * unitPrice)), "bookedValue":(..Money(book * unitPrice)),
			"coveragePct":(..Pct(book, plan)),
			"atRisk":($select(above:..Money((book - plan) * unitPrice), 1:0))
		}
		do entry.%Set("above", above, "boolean")
		do result.baskets.%Push(entry)
		set tRevenue = tRevenue + $get(revenue(p)), tPlanned = tPlanned + plan, tBooked = tBooked + book
		set tPlannedValue = tPlannedValue + (plan * unitPrice), tBookedValue = tBookedValue + (book * unitPrice)
	}
	set result.revenue = ..Money(tRevenue), result.plannedUnits = +$normalize(tPlanned, 2), result.bookedUnits = tBooked
	set result.plannedValue = ..Money(tPlannedValue), result.bookedValue = ..Money(tBookedValue)
	set result.coveragePct = ..Pct(tBooked, tPlanned)
	quit result
}

/// One field of one product from <method>Baskets</method> (0 or "" for parts), for the basket cube.
ClassMethod BasketFact(productId As %String, field As %String) As %String
{
	set iter = ..Cached("Baskets").baskets.%GetIterator()
	while iter.%GetNext(.k, .b) {
		if b.id = productId return b.%Get(field)
	}
	quit $select((field = "above") || (field = "atRisk") || (field = "revenue") || (field = "planned") || (field = "booked") || (field = "plannedValue") || (field = "bookedValue"):0, 1:"")
}

/// Plan status of a product for the basket cube.
ClassMethod PlanStatus(productId As %String) As %String
{
	set iter = ..Cached("Baskets").baskets.%GetIterator()
	while iter.%GetNext(.k, .b) {
		if b.id '= productId continue
		if b.above return "Orders above plan"
		return $select(+b.planned = 0:"No plan", 1:"Within plan")
	}
	quit "Part"
}

// ------------------------------------------------------------------ the distribution center

/// Site view for the action cube: one entry per location; warehouses carry the stock bands of their
/// lots and the store orders past their committed date (all store orders ship from the distribution
/// center in this dataset). {asOf, sites: [{id, name, type, warehouse, expiredLots, expiredUnits,
/// expiredValue, windowLots, windowUnits, windowValue, shipFirstLots, shipFirstUnits, clearValue,
/// lateOrders, lateValue, clear, chase}]}.
ClassMethod Sites(asOf As %String = "") As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf)
	set stock = ..Cached("Stock", asOf), orders = ..Cached("StoreOrders", asOf)
	set result = {"asOf":(asOf), "sites":[]}, zero = {"lots":0, "units":0, "value":0}
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, name, ""type"" AS ltype FROM SC_Data.Location ORDER BY uid")
	while rs.%Next() {
		set id = rs.%Get("uid"), warehouse = ($zconvert(rs.%Get("ltype"), "U") = "WAREHOUSE")
		set node = stock.sites.%Get(id)
		set entry = {"id":(id), "name":(rs.%Get("name")), "type":(rs.%Get("ltype"))}
		for b = "expired", "window", "shipFirst" {
			set n = zero
			if $isobject(node) set n = node.%Get(b)
			do entry.%Set(b_"Lots", +n.lots), entry.%Set(b_"Units", +n.units), entry.%Set(b_"Value", ..Money(n.value))
		}
		set entry.clearValue = ..Money(entry.expiredValue + entry.windowValue)
		set entry.lateOrders = $select(warehouse:orders.orders, 1:0)
		set entry.lateValue = $select(warehouse:orders.value, 1:0)
		do entry.%Set("warehouse", warehouse, "boolean")
		do entry.%Set("clear", warehouse && ((entry.expiredUnits > 0) || (entry.windowUnits > 0)), "boolean")
		do entry.%Set("chase", warehouse && (entry.lateOrders > 0), "boolean")
		do result.sites.%Push(entry)
	}
	quit result
}

/// One field of one location from <method>Sites</method>, for the site cube.
ClassMethod SiteFact(locationId As %String, field As %String) As %String
{
	set iter = ..Cached("Sites").sites.%GetIterator()
	while iter.%GetNext(.k, .s) {
		if s.id = locationId return s.%Get(field)
	}
	quit ""
}

// ------------------------------------------------------------------ next lot (contest task 2)

/// The in-stock lot of <var>item</var> at <var>site</var> that expires next among the lots with
/// more than the ship window left (FEFO): {item, name, site, asOf, shipWindowDays, lot: {uid,
/// quantity, expirationDate, daysLeft} or null, skipped: {expired, tooSoon}}.
ClassMethod NextLot(item As %String, asOf As %String = "", site As %String = "LOC-WARE-001") As %DynamicObject
{
	set asOf = ##class(HRCT.AsOf).Date(asOf), today = $zdateh(asOf, 3), window = ##class(HRCT.AsOf).ShipWindowDays()
	set result = {"item":(item), "name":(..Lookup("productName", item)), "site":(site), "asOf":(asOf), "shipWindowDays":(window), "lot":null}
	set (expired, tooSoon) = 0
	set rs = ##class(HRCT.Util.SQL).Run("SELECT uid, quantity, expirationDate FROM SC_Data.ProductInventory WHERE productId = ? AND siteLocationId = ? AND quantity > 0 ORDER BY expirationDate, uid", item, site)
	while rs.%Next() {
		set day = ##class(HRCT.Util.SQL).Day(rs.%Get("expirationDate"))
		if day = "" continue
		set left = day - today
		if left <= 0 {
			set expired = expired + 1
			continue
		}
		if left <= window {
			set tooSoon = tooSoon + 1
			continue
		}
		if $isobject(result.lot) continue
		set result.lot = {"uid":(rs.%Get("uid")), "quantity":(+rs.%Get("quantity")), "expirationDate":(rs.%Get("expirationDate")), "daysLeft":(left)}
	}
	set result.skipped = {"expired":(expired), "tooSoon":(tooSoon)}
	quit result
}

}
