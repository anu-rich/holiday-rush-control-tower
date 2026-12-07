/// "Handled": an action line that was closed with a note. One record per issue KPI, subject and day
/// (the as-of date, or for damp weather the day of the forecast event). The action cubes read it,
/// so that a line closed today is not raised again today.
Class HRCT.Data.Ack Extends %Persistent
{

/// Issue KPI (or external-event trigger) that raised the line.
Property Kpi As %String(MAXLEN = 64) [ Required ];

/// uid of the subject: supplier, location or product.
Property ObjectId As %String(MAXLEN = 128) [ Required ];

/// The day the line belongs to (YYYY-MM-DD).
Property AsOf As %String(MAXLEN = 10) [ Required ];

/// The note entered when the line was closed; SCO keeps it as the issue's closing comment.
Property Note As %String(MAXLEN = 2000);

/// uid of the SCO issue that was closed.
Property IssueUid As %String(MAXLEN = 128);

Property ClosedBy As %String(MAXLEN = 128);

Property ClosedAt As %TimeStamp;

Index SubjectIndex On (Kpi, ObjectId, AsOf) [ Unique ];

Index IssueIndex On IssueUid;

/// Has this line been closed for that day?
ClassMethod Handled(kpi As %String, objectId As %String, asOf As %String) As %Boolean
{
	if (kpi = "") || (objectId = "") || (asOf = "") quit 0
	quit ..SubjectIndexExists(kpi, objectId, asOf)
}

/// Was this SCO issue closed through this application (or adopted from SCO)?
ClassMethod Recorded(issueUid As %String) As %Boolean
{
	if issueUid = "" quit 0
	quit ##class(HRCT.Util.SQL).Value(0, "SELECT COUNT(*) FROM HRCT_Data.Ack WHERE IssueUid = ?", issueUid) > 0
}

/// Store (or replace) the note for a line.
ClassMethod Record(kpi As %String, objectId As %String, asOf As %String, note As %String, issueUid As %String = "", user As %String = "") As %Status
{
	set ack = ..SubjectIndexOpen(kpi, objectId, asOf)
	if '$isobject(ack) {
		set ack = ..%New()
		set ack.Kpi = kpi, ack.ObjectId = objectId, ack.AsOf = asOf
	}
	set ack.Note = $extract(note, 1, 2000), ack.IssueUid = issueUid
	set ack.ClosedBy = $select(user '= "":user, 1:$username)
	set ack.ClosedAt = $zdatetime($horolog, 3)
	quit ack.%Save()
}

/// The note of a closed line as {note, closedBy, closedAt, issueUid}, or "" when it is open.
ClassMethod Info(kpi As %String, objectId As %String, asOf As %String) As %DynamicObject
{
	set ack = ..SubjectIndexOpen(kpi, objectId, asOf)
	if '$isobject(ack) quit ""
	quit {"note":(ack.Note), "closedBy":(ack.ClosedBy), "closedAt":(ack.ClosedAt), "issueUid":(ack.IssueUid)}
}

}
