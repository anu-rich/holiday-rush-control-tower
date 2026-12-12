/// Every Business KPI definition passes the checks for SCO 1.7.3's silent failure modes and answers
/// through SCO's Analytics API with the value the application computes itself.
Class HRCT.Test.KPITest Extends %UnitTest.TestCase
{

Method TestDefinitions()
{
	set dir = ##class(HRCT.Setup).Home()_"kpi/", count = 0, issueKpis = 0
	set files = ##class(%ResultSet).%New("%File:FileSet")
	do files.Execute(dir, "*.json", "Name", 0)
	while files.Next() {
		set stream = ##class(%Stream.FileCharacter).%New()
		set stream.TranslateTable = "UTF8"
		do stream.LinkToFile(files.Get("Name"))
		set def = {}.%FromJSON(stream), count = count + 1
		do $$$AssertEquals(##class(HRCT.KPI.Deploy).Validate(def), "", def.name_" passes validation")
		do $$$AssertTrue($length(def.description) <= 128, def.name_" description fits an SCO issue")
		if def.issueKpi set issueKpis = issueKpis + 1
		set code = ##class(HRCT.Util.SCORest).Call("GET", ##class(HRCT.Util.SCORest).Prefix()_"/scbi/v1/kpi/values/"_def.name, , .body, .error)
		do $$$AssertEquals(code, 200, def.name_" value through SCO: "_$extract(body, 1, 200))
	}
	do $$$AssertEquals(count, 11, "eleven KPIs")
	do $$$AssertEquals(issueKpis, 5, "five of them raise issues")
}

Method TestValuesMatchTheMetrics()
{
	do $$$AssertEquals(..Value("HRCTLateStoreOrders"), ##class(HRCT.Metrics).StoreOrders().orders, "late store orders")
	set revenue = ..Value("HRCTBasketRevenue"), expected = ##class(HRCT.Metrics).Baskets().revenue
	do $$$AssertTrue((revenue '= "") && ($zabs(revenue - expected) < 1), "revenue by basket: SCO "_revenue_", application "_expected)
	do $$$AssertEquals(..Value("HRCTSupplierLatePct"), 18, "SCO rounds 17.16 percent up to 18")
	do $$$AssertEquals(..Value("HRCTSupplierLatePromisedPct"), 41, "SCO rounds 40.37 percent up to 41")
	do $$$AssertEquals(..Value("HRCTPartsBlocking"), ##class(HRCT.Metrics).Packing().parts.%Size(), "parts that store orders wait for")
}

ClassMethod Value(name As %String) As %String
{
	set code = ##class(HRCT.Util.SCORest).Call("GET", ##class(HRCT.Util.SCORest).Prefix()_"/scbi/v1/kpi/values/"_name, , .body, .error)
	if code '= 200 quit "HTTP "_code
	set value = "bad answer"
	try { set value = {}.%FromJSON(body).values.%Get(0).value } catch {}
	quit value
}

}
