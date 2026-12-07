Include %occInclude

/// Dynamic SQL helpers. Statements run in ODBC select mode, so dates and timestamps come back as
/// text (YYYY-MM-DD or YYYY-MM-DD HH:MM:SS) whatever their storage type, and parameters are given
/// in the same form.
Class HRCT.Util.SQL
{

/// Run a statement and return its result; throws when SQL reports an error.
ClassMethod Run(sql As %String, args...) As %SQL.StatementResult
{
	set statement = ##class(%SQL.Statement).%New(1)
	set sc = statement.%Prepare(sql)
	if $$$ISERR(sc) $$$ThrowStatus(sc)
	set rs = statement.%Execute(args...)
	if rs.%SQLCODE < 0 $$$ThrowStatus($$$ERROR($$$GeneralError, "SQLCODE "_rs.%SQLCODE_" "_rs.%Message_" in: "_$extract(sql, 1, 200)))
	quit rs
}

/// First column of the first row, or <var>default</var> when there is no row.
ClassMethod Value(default As %String = "", sql As %String, args...) As %String
{
	set rs = ..Run(sql, args...)
	quit $select(rs.%Next():rs.%GetData(1), 1:default)
}

/// Seconds since 1840-12-31 00:00 of a timestamp or date given as text, or "" when it is empty
/// or not a valid date.
ClassMethod Seconds(value As %String) As %String
{
	set value = $zstrip(value, "<>W")
	if value = "" quit ""
	if $length(value) = 10 set value = value_" 00:00:00"
	set h = ""
	try { set h = $zdatetimeh($extract(value, 1, 19), 3) } catch { set h = "" }
	if h = "" quit ""
	quit ($piece(h, ",", 1) * 86400) + $piece(h, ",", 2)
}

/// $HOROLOG day number of a timestamp or date given as text, or "".
ClassMethod Day(value As %String) As %String
{
	set value = $zstrip(value, "<>W")
	if value '? 4N1"-"2N1"-"2N.E quit ""
	set h = ""
	try { set h = $zdateh($extract(value, 1, 10), 3) } catch { set h = "" }
	quit h
}

/// Hours from <var>from</var> to <var>to</var> (both timestamps as text); "" when either is empty.
ClassMethod Hours(from As %String, to As %String) As %String
{
	set a = ..Seconds(from), b = ..Seconds(to)
	if (a = "") || (b = "") quit ""
	quit (b - a) / 3600
}

}
