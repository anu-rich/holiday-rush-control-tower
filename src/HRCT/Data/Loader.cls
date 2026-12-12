Include %occInclude

/// Loads the contest dataset and this application's own dataset into SCO's SC_Data tables.
/// <p><method>Download</method> fetches the contest dataset at setup (Embedded Python,
/// <code>python/hrct_fetch.py</code>): the files named in <code>data/contest/dataset.json</code>, from
/// the contest's setup repository at a pinned commit, each checked against its SHA-256. The
/// repository does not store them.</p>
/// <p>Embedded Python (<code>python/hrct_dataset.py</code>) maps the friendly CSV headers onto SC_Data
/// columns, converts values and stages one file per table; SQL <code>LOAD DATA</code> then loads the
/// staged files in foreign-key order and every table is checked against its file's row count. The own
/// dataset (<code>data/capacity/productionCapacity.csv</code>, SC_Data column names as headers) goes
/// through the same steps into SCO's ProductionCapacity object.</p>
/// <p>The load only runs into empty tables: if the dataset is already there it is left alone, and if
/// SC_Data holds other rows the load stops with an error instead of mixing data.</p>
/// <p>The schema queries (INFORMATION_SCHEMA.COLUMNS with the identity, generated, updatable and
/// auto-increment flags, and the foreign keys from INFORMATION_SCHEMA.KEY_COLUMN_USAGE), the
/// <code>LOAD DATA FROM FILE ... USING {"from":{"file":{"header":"1"}}}</code> statement and reading
/// the load diagnostics from %SQL_Diag are adapted from intersystems-community/sco-workbench at
/// commit 552b3cc, backend/src/iris/sc-data-load-ops.ts (MIT licence, Copyright (c) 2026 InterSystems
/// Corporation; the licence is in python/LICENSE-sco-workbench). The mapping in
/// python/hrct_dataset.py is adapted from the same commit, see its header.</p>
Class HRCT.Data.Loader
{

/// Folder of the downloaded contest dataset: &lt;mgr&gt;/hrct/dataset/.
ClassMethod ContestFolder() As %String
{
	quit ##class(HRCT.Setup).Home()_"dataset/"
}

/// The pinned source of the contest dataset: {repository, commit, download, files, rows}, from
/// data/contest/dataset.json.
ClassMethod Source() As %DynamicObject
{
	set source = {}
	try {
		set stream = ##class(%Stream.FileCharacter).%New()
		set stream.TranslateTable = "UTF8"
		$$$ThrowOnError(stream.LinkToFile(##class(HRCT.Setup).Home()_"data/contest/dataset.json"))
		set manifest = {}.%FromJSON(stream)
		set source = {"repository":(manifest.repository), "commit":(manifest.commit), "download":(manifest.download), "files":(manifest.files.%Size()), "rows":(manifest.rows)}
	} catch {
	}
	quit source
}

/// Make sure the contest dataset is in <method>ContestFolder</method>: files already there with the
/// right SHA-256 are kept, files copied into data/contest/ beforehand are used, the others are
/// downloaded. Returns an error that says what to do when a file cannot be had; <var>dir</var>
/// returns the folder.
ClassMethod Download(Output dir As %String, verbose As %Boolean = 1) As %Status
{
	set dir = ..ContestFolder(), home = ##class(HRCT.Setup).Home()
	set answer = {}.%FromJSON(..Fetch(home_"data/contest/dataset.json", dir, home_"data/contest/", home_"python/"))
	if 'answer.ok quit $$$ERROR($$$GeneralError, answer.error)
	set report = answer.report
	if verbose write "  commit ", report.commit, ": ", report.downloaded.%Size(), " downloaded, ", report.copied.%Size(), " copied from data/contest, ", report.kept.%Size(), " already there; SHA-256 checked", !
	quit $$$OK
}

/// Embedded Python: hrct_fetch.fetch() as JSON {ok, report} or {ok: false, error}.
ClassMethod Fetch(manifest As %String, targetDir As %String, localDir As %String, pythonDir As %String) As %String [ Language = python ]
{
    import json
    import sys
    if pythonDir not in sys.path:
        sys.path.insert(0, pythonDir)
    import hrct_fetch
    try:
        return json.dumps({"ok": True, "report": hrct_fetch.fetch(manifest, targetDir, [localDir])})
    except Exception as error:
        return json.dumps({"ok": False, "error": str(error)})
}

/// Load the CSV files in <var>dir</var> (default: the downloaded contest dataset) and keep the load
/// report in ^HRCT.Config(<var>key</var>). <var>loadedNow</var> is 1 when rows were loaded by this
/// call, 0 when the dataset was already there.
ClassMethod Load(dir As %String = "", Output loadedNow As %Boolean, verbose As %Boolean = 1, key As %String = "dataset") As %Status
{
	set sc = $$$OK, loadedNow = 0
	try {
		if dir = "" set dir = ..ContestFolder()
		set dir = ##class(%File).NormalizeDirectory(dir)
		if '##class(%File).DirectoryExists(dir) $$$ThrowStatus($$$ERROR($$$GeneralError, "Dataset folder not found: "_dir))
		set stage = ##class(%File).NormalizeDirectory("Temp/hrct-stage", $system.Util.ManagerDirectory())
		do ##class(%File).RemoveDirectoryTree(stage)
		if '##class(%File).CreateDirectoryChain(stage) $$$ThrowStatus($$$ERROR($$$GeneralError, "Cannot create "_stage))

		set t0 = $zhorolog
		set manifest = {}.%FromJSON(..Stage(dir, stage, ##class(HRCT.Setup).Home()_"python/"))
		if verbose write "Mapped ", manifest.tables.%Size(), " files in ", $fnumber($zhorolog - t0, "", 2), " s (Embedded Python)", !
		set iter = manifest.skipped.%GetIterator()
		while iter.%GetNext(.k, .skip) { write "  skipped ", skip.file, ": ", skip.reason, ! }
		if manifest.tables.%Size() = 0 $$$ThrowStatus($$$ERROR($$$GeneralError, "No dataset files found in "_dir))

		// already loaded, empty, or something else?
		set empty = 1, complete = 1, iter = manifest.tables.%GetIterator()
		while iter.%GetNext(.k, .t) {
			set n = ..Count(t.table)
			if n '= 0 set empty = 0
			if n '= t.rows set complete = 0
		}
		if complete {
			if verbose write "Dataset already loaded; nothing to do", !
			if $get(^HRCT.Config(key)) = "" {
				set report = ..Report(manifest, "")
				set ^HRCT.Config(key) = report.%ToJSON()
			}
			quit
		}
		if 'empty {
			$$$ThrowStatus($$$ERROR($$$GeneralError, "SC_Data already holds rows that are not this dataset; load into an empty SCO instance"))
		}

		// LOAD DATA needs IRIS's Java server. On a slow machine it starts later than SQL waits for it (SQLCODE -219),
		// so wait for it, at most three minutes in all, instead of giving up
		set added = {}, problems = "", total = 0, patience = $zhorolog + 180, iter = manifest.tables.%GetIterator()
		while iter.%GetNext(.k, .t) {
			set t1 = $zhorolog, before = ..Count(t.table)
			set cols = ""
			for i = 0:1:t.columns.%Size() - 1 { set cols = cols_$select(i:",", 1:"")_""""_t.columns.%Get(i)_"""" }
			set sql = "LOAD DATA FROM FILE '"_t.csv_"' INTO SC_Data."""_t.table_"""("_cols_") VALUES ("_cols_") "_
				"USING {""from"":{""file"":{""header"":""1""}}}"
			for {
				set rs = ##class(%SQL.Statement).%ExecDirect(, sql)
				quit:(rs.%SQLCODE '= -219)||($zhorolog > patience)
				if verbose write "  waiting for IRIS's Java server, which LOAD DATA needs", !
				hang 2
			}
			set n = ..Count(t.table) - before, total = total + n
			do added.%Set(t.table, n)
			if verbose write "  ", $justify(n, 6), " / ", $justify(t.rows, 6), "  ", t.table, "  (", $fnumber($zhorolog - t1, "", 2), " s)", !
			if n '= t.rows {
				set problems = problems_$select(problems = "":"", 1:"; ")_t.table_": "_n_" of "_t.rows_" rows (SQLCODE "_rs.%SQLCODE_" "_rs.%Message_" "_..LastDiagnostics()_")"
			}
		}
		set loadedNow = 1
		set report = ..Report(manifest, added)
		set ^HRCT.Config(key) = report.%ToJSON()
		if verbose write "Loaded ", total, " rows in ", $fnumber($zhorolog - t0, "", 1), " s", !
		if problems '= "" $$$ThrowStatus($$$ERROR($$$GeneralError, "Dataset load incomplete: "_problems))
	} catch ex {
		set sc = ex.AsStatus()
	}
	quit sc
}

/// Expected and loaded rows per table, as stored in ^HRCT.Config("dataset") or ^HRCT.Config("capacity").
ClassMethod Report(manifest As %DynamicObject, added) As %DynamicObject [ Private ]
{
	set out = {"loadedAt":($zdatetime($horolog, 3)), "tables":[]}, iter = manifest.tables.%GetIterator()
	while iter.%GetNext(.k, .t) {
		set row = {"file":(t.file), "table":(t.table), "expected":(t.rows), "unmatchedHeaders":(t.unmatched)}
		if $isobject(added) do row.%Set("added", added.%Get(t.table), "number")
		do out.tables.%Push(row)
	}
	quit out
}

/// Rows in SC_Data.&lt;table&gt;, or -1 when the table cannot be read.
ClassMethod Count(table As %String) As %Integer
{
	set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS n FROM SC_Data."""_table_"""")
	if (rs.%SQLCODE = 0) && rs.%Next() quit +rs.%Get("n")
	quit -1
}

/// The most recent LOAD DATA diagnostics, for error messages.
ClassMethod LastDiagnostics() As %String [ Private ]
{
	set text = ""
	try {
		set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 3 * FROM %SQL_Diag.Message ORDER BY %ID DESC")
		while rs.%Next() {
			set line = ""
			for i = 1:1:rs.%ResultColumnCount { set line = line_" "_rs.%GetData(i) }
			set text = text_" |"_$extract(line, 1, 300)
		}
	} catch {}
	quit text
}

/// Embedded Python: read the installed SC_Data schema, map and stage the CSV files, return the manifest as JSON.
ClassMethod Stage(dataDir As %String, stageDir As %String, pythonDir As %String) As %String [ Language = python ]
{
    import json
    import sys
    import iris
    if pythonDir not in sys.path:
        sys.path.insert(0, pythonDir)
    import hrct_dataset
    columns = [list(row) for row in iris.sql.exec(
        "SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE, IS_IDENTITY, IS_GENERATED, IS_UPDATABLE, AUTO_INCREMENT "
        "FROM INFORMATION_SCHEMA.COLUMNS WHERE UPPER(TABLE_SCHEMA) = 'SC_DATA' ORDER BY TABLE_NAME, ORDINAL_POSITION")]
    keys = [list(row) for row in iris.sql.exec(
        "SELECT TABLE_NAME, REFERENCED_TABLE_NAME FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE "
        "WHERE UPPER(TABLE_SCHEMA) = 'SC_DATA' AND CONSTRAINT_TYPE = 'FOREIGN KEY'")]
    return json.dumps(hrct_dataset.stage(dataDir, stageDir, columns, keys))
}

}
