/// The as-of cube agrees with SQL, and the as-of refresh task is scheduled.
Class HRCT.Test.CubeTest Extends %UnitTest.TestCase
{

Method TestCubeMatchesSql()
{
	set asOf = ##class(HRCT.AsOf).Date()
	for status = "Expired", "TooSoonToShip", "OkToShip" {
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data.ProductInventory WHERE quantity > 0 AND HRCT.AsOfExpiryStatus(expirationDate) = ?", status)
		do rs.%Next()
		set sql = rs.%Get("n"), sc = $$$OK
		set mdx = ##class(%DeepSee.ResultSet).%ExecuteDirect("SELECT FROM [HRCTLotExpiry] WHERE [ExpiryStatus].[H1].[Status].&["_status_"]", , .sc)
		do $$$AssertStatusOK(sc, "MDX for "_status)
		set cube = $select($isobject(mdx):+mdx.%GetOrdinalValue(), 1:"")
		do $$$AssertEquals(cube, +sql, status_" lots as of "_asOf_": cube "_cube_", SQL "_sql)
	}
}

Method TestRefreshTaskScheduled()
{
	do $$$AssertNotEquals(##class(HRCT.Setup).FindTask(), "", "the daily as-of refresh task exists")
}

/// The store-order cube, the action cubes and the lot values agree with the figures of HRCT.Metrics.
Method TestCubesMatchMetrics()
{
	set asOf = ##class(HRCT.AsOf).Date()
	set orders = ##class(HRCT.Metrics).StoreOrders(asOf)
	do $$$AssertEquals(..Mdx("SELECT FROM [HRCTStoreOrderRisk] WHERE [DeliveryRisk].[H1].[Risk].&[PastCommitted]"), orders.orders, "late store orders")
	set suppliers = ##class(HRCT.Metrics).Suppliers(asOf)
	do $$$AssertEquals(..Mdx("SELECT [Measures].[Late] ON 0 FROM [HRCTSupplierRisk]"), suppliers.late, "late deliveries")
	do $$$AssertEquals(..Mdx("SELECT [Measures].[Delivered] ON 0 FROM [HRCTSupplierRisk]"), suppliers.delivered, "deliveries")
	set stock = ##class(HRCT.Metrics).Stock(asOf)
	do $$$AssertEquals(..Mdx("SELECT [Measures].[ExpiredUnits] ON 0 FROM [HRCTSiteRisk]"), stock.bands.expired.units, "expired units")
	do $$$AssertEquals(..Mdx("SELECT [Measures].[Value] ON 0 FROM [HRCTLotExpiry]"), stock.totalValue, "purchase value of the lots")
	set baskets = ##class(HRCT.Metrics).Baskets(asOf)
	do $$$AssertEquals(..Mdx("SELECT [Measures].[Revenue] ON 0 FROM [HRCTBasketPlan]"), baskets.revenue, "revenue")
	set packing = ##class(HRCT.Metrics).Packing(asOf), (missing, blocked) = 0, iter = packing.parts.%GetIterator()
	while iter.%GetNext(.k, .part) { set missing = missing + part.missing, blocked = blocked + part.orders }
	do $$$AssertEquals(..Mdx("SELECT [Measures].[MissingUnits] ON 0 FROM [HRCTBasketPlan]"), missing, "units missing for the store orders due")
	do $$$AssertEquals(..Mdx("SELECT [Measures].[BlockedOrders] ON 0 FROM [HRCTBasketPlan]"), blocked, "store orders that wait for a part")
	do $$$AssertEquals(..Mdx("SELECT [Measures].[LatePromised] ON 0 FROM [HRCTSupplierRisk]"), suppliers.latePromised, "deliveries after the promised time")
}

/// The cubes of the supplier call page agree with HRCT.Metrics and with SQL.
Method TestSupplierCallCubes()
{
	set suppliers = ##class(HRCT.Metrics).Suppliers(##class(HRCT.AsOf).Date())
	do $$$AssertEquals(..Mdx("SELECT FROM [HRCTSupplierDelivery] WHERE [Delivery].[H1].[Status].&[Late]"), suppliers.late, "late deliveries")
	do $$$AssertEquals(..Mdx("SELECT [Measures].[Late] ON 0 FROM [HRCTSupplierDelivery]"), suppliers.late, "the Late measure")
	set delivered = ..Mdx("SELECT FROM [HRCTSupplierDelivery] WHERE [Delivery].[H1].[Status].&[In transit]")
	do $$$AssertEquals(suppliers.delivered + delivered, ##class(HRCT.Data.Loader).Count("SupplyShipment"), "delivered plus in transit is every shipment")
	set (units, value) = 0, iter = suppliers.suppliers.%GetIterator()
	while iter.%GetNext(.k, .s) { set units = units + s.dueUnits, value = value + s.dueValue }
	do $$$AssertEquals(..Mdx("SELECT [Measures].[Units] ON 0 FROM [HRCTPurchaseOrderRisk] WHERE [Due].[H1].[Window].&[Due in 7 days]"), units, "units due in 7 days")
	do $$$AssertEquals(..Mdx("SELECT [Measures].[Value] ON 0 FROM [HRCTPurchaseOrderRisk] WHERE [Due].[H1].[Window].&[Due in 7 days]"), value, "value due in 7 days")
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT SUM(bandwidth) AS n FROM SC_Data.ProductionCapacity")
	do rs.%Next()
	do $$$AssertEquals(..Mdx("SELECT [Measures].[SpareUnits] ON 0 FROM [HRCTSupplierCapacity]"), +rs.%Get("n"), "spare units of the own dataset")
}

/// The single cell of an MDX query, rounded to cents.
ClassMethod Mdx(query As %String) As %String
{
	set sc = $$$OK, value = ""
	try {
		set rs = ##class(%DeepSee.ResultSet).%ExecuteDirect(query, , .sc)
		if $isobject(rs) set value = +$normalize(rs.%GetOrdinalValue(), 2)
	} catch ex {
		set value = ex.DisplayString()
	}
	quit $select($$$ISERR(sc):$system.Status.GetErrorText(sc), 1:value)
}

}
