Include %occInclude

/// The IRIS BI dashboard "HRCT/Control Tower" and its six pivots. The application ships them as DFI
/// files in dfi/, which the install step loads; this class is the generator those files were exported
/// from: <method>Create</method> saves the pivots and the dashboard, <method>Export</method> writes the
/// DFI files.
Class HRCT.BI
{

Parameter FOLDER = "HRCT";

Parameter DASHBOARD = "Control Tower";

/// Pivot name | cube | MDX | widget subtype | grid row | grid column (12 columns, 10 rows), and an
/// optional filter control shown on the widget (label and level).
ClassMethod Pivots() As %DynamicArray
{
	quit [
		{"name":"Supplier deliveries vs requested", "cube":"SupplyShipmentCube", "chart":"barChartStacked", "row":0, "col":0,
		 "mdx":"SELECT NON EMPTY [actualVsRequestedDelivery].[H1].[status].Members ON 0, NON EMPTY [supplier].[H1].[name].Members ON 1 FROM [SupplyShipmentCube] %FILTER [actualTimeOfArrival].[H1].[value].&[Delivered]"},
		{"name":"Units by days left", "cube":"HRCTLotExpiry", "chart":"columnChart", "row":0, "col":4,
		 "mdx":"SELECT [Measures].[Quantity] ON 0, NON EMPTY [DaysLeft].[H1].[Range].Members ON 1 FROM [HRCTLotExpiry]"},
		{"name":"Units too close to expiry by category", "cube":"HRCTLotExpiry", "chart":"barChart", "row":0, "col":8,
		 "mdx":"SELECT [Measures].[Quantity] ON 0, NON EMPTY [Category].[H1].[Category].Members ON 1 FROM [HRCTLotExpiry] %FILTER [ExpiryStatus].[H1].[Status].&[TooSoonToShip]"},
		{"name":"Late store orders by store and carrier", "cube":"HRCTStoreOrderRisk", "chart":"barChartStacked", "row":5, "col":0,
		 "mdx":"SELECT NON EMPTY [Carrier].[H1].[Name].Members ON 0, NON EMPTY [Customer].[H1].[Name].Members ON 1 FROM [HRCTStoreOrderRisk] %FILTER [DeliveryRisk].[H1].[Risk].&[PastCommitted]",
		 "control":{"label":"Carrier", "property":"[Carrier].[H1].[Name]"}},
		{"name":"Revenue and demand plan by basket", "cube":"HRCTBasketPlan", "chart":"barChart", "row":5, "col":4,
		 "mdx":"SELECT {[Measures].[Revenue],[Measures].[PlannedValue],[Measures].[BookedValue]} ON 0, NON EMPTY [Product].[H1].[Name].Members ON 1 FROM [HRCTBasketPlan] %FILTER [ProductType].[H1].[Type].&[Product]"},
		{"name":"Humidity in the next 72 hours", "cube":"HRCTHumidity", "chart":"lineChart", "row":5, "col":8,
		 "mdx":"SELECT [Measures].[RelativeHumidity] ON 0, NON EMPTY [Hour].[H1].[Hour].Members ON 1 FROM [HRCTHumidity] %FILTER [Window].[H1].[Window].&[Next72h]",
		 "note":"The values are a recording: Open-Meteo data for 9 to 16 December 2026, moved by whole days for another as-of date. With live weather switched on: Open-Meteo, then the US National Weather Service (public domain), then the recording. Weather data by <a href=\"https://open-meteo.com/\" target=\"_blank\">Open-Meteo.com</a>, licensed under <a href=\"https://creativecommons.org/licenses/by/4.0/\" target=\"_blank\">CC BY 4.0</a>."}
	]
}

/// Save the pivots and the dashboard (replacing earlier versions).
ClassMethod Create() As %Status
{
	set sc = $$$OK
	try {
		set dashboard = ##class(%DeepSee.Dashboard.Definition).%New()
		set dashboard.name = ..#DASHBOARD, dashboard.folderName = ..#FOLDER
		set dashboard.title = "Holiday Rush Control Tower"
		set dashboard.description = "Suppliers, expiring stock, late store orders, revenue against plan and humidity at the CrunchCo Distribution Center"
		set dashboard.snapTo = 1, dashboard.gridRows = 10, dashboard.gridCols = 12
		do ..Try(dashboard, "snapGrid", 1), ..Try(dashboard, "canResize", 1), ..Try(dashboard, "canModify", 1)
		do ..Try(dashboard, "showTitleBar", 1), ..Try(dashboard, "public", 1), ..Try(dashboard, "worklistCount", 0)
		set iter = ..Pivots().%GetIterator(), n = 0
		while iter.%GetNext(.k, .p) {
			set n = n + 1
			set pivot = ##class(%DeepSee.Dashboard.Pivot).%New()
			set pivot.name = p.name, pivot.folderName = ..#FOLDER, pivot.cubeName = p.cube
			set pivot.mdx = p.mdx, pivot.manualMode = 1, pivot.autoExecute = 1
			do ..Try(pivot, "userMDX", p.mdx)
			do ..Try(pivot, "public", 1)
			set fullName = ..#FOLDER_"/"_p.name_".pivot"
			do ..Remove(fullName)
			$$$ThrowOnError(pivot.%Save())
			set widget = ##class(%DeepSee.Dashboard.Widget).%New()
			set widget.name = "widget"_n, widget.title = p.name, widget.type = "pivot"
			set widget.subtype = p.chart
			if p.chart '= "pivot" do ..Try(widget, "subtypeClass", p.chart)
			set widget.dataSource = fullName
			set widget.homeRowL = p.row, widget.homeColL = p.col, widget.rowSpanL = 5, widget.colSpanL = 4
			do ..Try(widget, "width", 420), ..Try(widget, "height", 300)
			if p.note '= "" do ..Try(widget, "showSidebar", 1), ..Try(widget, "sidebarContent", p.note), ..Try(widget, "sidebarWidth", "140")
			if $isobject(p.control) {
				set control = ##class(%DeepSee.Dashboard.Control).%New()
				set control.action = "applyFilter", control.target = "*", control.targetProperty = p.control.property
				set control.location = "widget", control.type = "auto", control.label = p.control.label
				do widget.controls.Insert(control)
			}
			do dashboard.widgets.Insert(widget)
		}
		set fullName = ..#FOLDER_"/"_..#DASHBOARD_".dashboard"
		do ..Remove(fullName)
		$$$ThrowOnError(dashboard.%Save())
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// Export the dashboard and pivots as DFI files into <var>dir</var>.
ClassMethod Export(dir As %String) As %Status
{
	set dir = ##class(%File).NormalizeDirectory(dir), sc = $$$OK
	do ##class(%File).CreateDirectoryChain(dir)
	set items = $listbuild(..#FOLDER_"-"_..#DASHBOARD_".dashboard.DFI")
	set iter = ..Pivots().%GetIterator()
	while iter.%GetNext(.k, .p) { set items = items_$listbuild(..#FOLDER_"-"_p.name_".pivot.DFI") }
	set ptr = 0
	while $listnext(items, ptr, item) {
		set file = dir_$translate($piece(item, ".DFI", 1), " ", "_")_".xml"
		set sc1 = $system.OBJ.Export(item, file, "-d")
		write item, " -> ", file, ": ", $select($$$ISOK(sc1):"OK", 1:$system.Status.GetErrorText(sc1)), !
		if $$$ISERR(sc1) set sc = $$$ADDSC(sc, sc1)
	}
	quit sc
}

/// Set a property that not every IRIS version has.
ClassMethod Try(object, property As %String, value) [ Private ]
{
	try { set $property(object, property) = value } catch {}
}

/// Delete a pivot or dashboard by its full name, if it exists.
ClassMethod Remove(fullName As %String) [ Private ]
{
	try {
		if ##class(%DeepSee.UserLibrary.Utils).%FolderItemExists(fullName) do ##class(%DeepSee.UserLibrary.Utils).%DeleteFolderItem(fullName)
	} catch {
	}
}

/// Does the dashboard exist?
ClassMethod Exists() As %Boolean
{
	set found = 0
	try { set found = ##class(%DeepSee.UserLibrary.Utils).%FolderItemExists(..#FOLDER_"/"_..#DASHBOARD_".dashboard") } catch {}
	quit found
}

}
