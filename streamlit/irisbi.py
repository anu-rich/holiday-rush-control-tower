"""A small client for the InterSystems IRIS BI REST API, written for "Run IRIS BI from Streamlit"
(InterSystems Ideas DPI-I-710): it reads dashboards, pivot tables, KPIs and cubes from a namespace
through the IRIS BI REST API (the /api/deepsee web application, version v3) and turns the answers into
plain Python structures that a Streamlit page (or anything else) can draw.

    bi = IrisBI('http://webgateway/api/deepsee/v3/SC', 'superuser', 'SYS')
    bi.dashboards()                                  saved dashboards: [{fullName, name, ...}]
    board = bi.dashboard('HRCT/Control Tower')       Dashboard: widgets, grid geometry, filter controls
    table = bi.run_widget(board.widgets[0])          the widget's pivot table or KPI, run on the server
    table = bi.mdx('SELECT ... FROM [cube]', filters=['[Carrier].[H1].[Name].&[UPS]'])
    table = bi.kpi('SomeKPI', filters=['[Carrier].[H1].[Name].&[UPS]'])
    rows = bi.drillthrough('DRILLTHROUGH SELECT FROM [cube] WHERE ...', fields='uid,actualTimeOfArrival')
    bi.filter_members('HRCTStoreOrderRisk', '[Carrier].[H1].[Name]')   [(text, value), ...]

A widget's data source decides how it runs: a pivot table (name.pivot) with Data/PivotExecute (or its
MDX with Data/MDXExecute when filtered), a KPI (name.kpi) with Data/KPIExecute. Other data sources
(business metrics, worksheets) and widgets without one are reported by Widget.kind as "other" and
not run.

Endpoints used (all documented for InterSystems IRIS 2026.1): GET Info/Dashboards, Info/Pivots,
Info/FilterMembers/{cube or kpi}/{filter}, Data/GetDashboard/{name}, Data/GetPivot/{name}; POST
Data/PivotExecute, Data/MDXExecute, Data/KPIExecute, Data/MDXDrillthrough.

Behaviours of SCO 2026.1-1.7.3's IRIS observed in this repository's CI shape the code:
  - Data/PivotExecute ignores FILTERS, so a widget with a filter value runs its pivot's MDX through
    Data/MDXExecute, which applies them;
  - an error comes back as HTTP 200 with Info.Error = {ErrorCode, ErrorMessage};
  - the members of a NONEMPTYCROSSJOIN(A, B) tuple come back as [B member, A member]; Table keeps the
    order of the answer, so the Streamlit pages ask for two axes instead of crossjoins;
  - drill-through rows give some numeric fields as text ("490.00").
When Data/GetDashboard is not available, dashboard() falls back to the pivot tables of the
dashboard's folder (Info/Pivots), laid out three to a row.

Standard library only, so that tests can use it without Streamlit.
"""
import base64
import json
import math
import re
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, field


class BIError(Exception):
    """The IRIS BI REST API answered with an error (or not at all)."""


@dataclass
class Table:
    """The result of an MDX query: row labels x column labels -> values."""
    columns: list            # one label per column tuple (crossjoined members joined with ' / ')
    rows: list               # one tuple of member names per row
    values: list             # values[r][c]: a number, or None for an empty cell
    row_levels: list = field(default_factory=list)   # level names of the row members
    mdx: str = ''
    cube: str = ''

    @property
    def empty(self):
        return not self.rows or all(v is None for row in self.values for v in row)

    def records(self, row_names=None):
        """One dict per row: the row members under their level names, then each column."""
        names = row_names or self.row_levels or ['Row %d' % (i + 1) for i in range(len(self.rows[0]) if self.rows else 0)]
        out = []
        for labels, values in zip(self.rows, self.values):
            record = dict(zip(names, labels))
            record.update(zip(self.columns, values))
            out.append(record)
        return out

    def cell(self, row, column):
        """The value at a row label (text, or tuple for crossjoined rows) and a column label."""
        key = row if isinstance(row, tuple) else (row,)
        for labels, values in zip(self.rows, self.values):
            if labels == key:
                return values[self.columns.index(column)]
        return None


@dataclass
class Control:
    """A dashboard filter control (action applyFilter)."""
    label: str
    target_property: str     # e.g. [Carrier].[H1].[Name]
    target: str = '*'        # widget name, or * for every widget
    location: str = 'widget'
    default: str = ''        # the value saved with the control, e.g. &[UPS]


@dataclass
class Widget:
    name: str
    title: str
    subtype: str             # barChart, barChartStacked, columnChart, lineChart, pivot, ...
    data_source: str         # e.g. HRCT/Units by days left.pivot, or SomeKPI.kpi
    base_mdx: str = ''
    sidebar: str = ''        # HTML shown next to the widget
    controls: list = field(default_factory=list)
    row: int = 0
    col: int = 0
    row_span: int = 1
    col_span: int = 4
    type: str = 'pivot'      # the widget type of the definition: pivot, meter, scoreCard, portlet, ...

    @property
    def kind(self):
        """How the widget's data is had: 'pivot' (a pivot table), 'kpi', or 'other' (no data source,
        or one of another type, such as a business metric or a worksheet)."""
        source = (self.data_source or '').strip()
        if not source:
            return 'other'
        last = source.rsplit('/', 1)[-1]
        if last.lower().endswith('.kpi'):
            return 'kpi'
        if last.lower().endswith('.pivot') or '.' not in last:
            return 'pivot'
        return 'other'

    @property
    def source_name(self):
        """The data source's logical name, without its .pivot or .kpi extension."""
        source = (self.data_source or '').strip()
        for extension in ('.pivot', '.kpi'):
            if source.lower().endswith(extension):
                return source[:-len(extension)]
        return source

    @property
    def filter_source(self):
        """The data source to ask for filter members: the KPI (name.kpi), or the pivot's cube."""
        if self.kind == 'kpi':
            return self.source_name + '.kpi'
        found = re.search(r'FROM\s+\[([^\]]+)\]', self.base_mdx or '', re.I)
        return found.group(1) if found else ''


@dataclass
class Dashboard:
    full_name: str
    title: str
    description: str
    grid_cols: int
    widgets: list
    source: str = 'Data/GetDashboard'   # or 'Info/Pivots' when the fallback was used
    note: str = ''

    def rows(self):
        """Widgets grouped by grid row, left to right."""
        grouped = {}
        for w in sorted(self.widgets, key=lambda w: (w.row, w.col)):
            grouped.setdefault(w.row, []).append(w)
        return [grouped[r] for r in sorted(grouped)]

    def controls(self):
        """Every filter control with the widgets it applies to: [(control, [widget, ...])]."""
        out = []
        for w in self.widgets:
            for c in w.controls:
                targets = [x for x in self.widgets if c.target in ('*', '', x.name)] if c.location == 'dashboard' else [w]
                out.append((c, targets))
        return out


def _number(value):
    if value in (None, ''):
        return None
    if isinstance(value, (int, float)):
        return value
    try:
        number = float(value)
        return int(number) if number.is_integer() else number
    except ValueError:
        return None


def _int(value, default=0):
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def to_table(answer, mdx=''):
    """Turn a Data/MDXExecute or Data/PivotExecute answer into a Table."""
    info = answer.get('Info') or {}
    result = answer.get('Result') or {}
    axes = result.get('Axes') or []
    cells = result.get('CellData') or []

    def tuples(axis):
        labels, levels = [], []
        for t in axis.get('Tuples') or []:
            members = t.get('Members') or []
            labels.append(tuple(str(m.get('Name', '')) for m in members))
            if not levels:
                levels = [m.get('levelName') or m.get('dimName') or '' for m in t.get('MemberInfo') or []]
        return labels, levels

    columns, _ = tuples(axes[0]) if axes else ([()], [])
    rows, levels = tuples(axes[1]) if len(axes) > 1 else ([()], [])
    columns = columns or [()]
    rows = rows or [()]
    width = len(columns)
    values = []
    for r in range(len(rows)):
        values.append([_number(cells[r * width + c].get('ValueLogical')) if r * width + c < len(cells) else None
                       for c in range(width)])
    # an axis without members comes back as one empty tuple: no data on that axis
    if rows == [()] and len(axes) > 1:
        rows, values = [], []
    if columns == [()] and rows and all(v is None for row in values for v in row):
        rows, values = [], []
    labels = [' / '.join(c) if c else 'Value' for c in columns]
    return Table(columns=labels, rows=rows, values=values, row_levels=levels,
                 mdx=info.get('MDXText', mdx), cube=info.get('Cube', ''))


def kpi_table(answer, name=''):
    """Turn a Data/KPIExecute answer (Result.Properties and Result.Series) into a Table: one row per
    series, one column per property."""
    result = answer.get('Result') or {}
    properties = sorted(result.get('Properties') or [], key=lambda p: _int(p.get('columnNo'), 0))
    series = result.get('Series') or []
    names = [p.get('name') for p in properties if p.get('name')]
    captions = [p.get('caption') or p.get('name') for p in properties if p.get('name')]
    if not names and series:
        names = [k for k in series[0] if k != 'seriesName']
        captions = list(names)
    rows = [(str(s.get('seriesName', '')),) for s in series]
    values = [[_number(s.get(n)) for n in names] for s in series]
    return Table(columns=captions or ['Value'], rows=rows, values=values, row_levels=['Series'],
                 mdx='KPI %s' % name, cube=name)


def _split_spec(spec):
    """A member spec such as [Carrier].[H1].[Name].&[UPS] as (filter, value): ('[Carrier].[H1].[Name]', '&[UPS]')."""
    level, separator, key = spec.rpartition('.&[')
    return (level, '&[' + key) if separator else (spec, '')


def _pairs(filters):
    """Filters given as (filter, value) pairs or as member specs, as pairs."""
    return [tuple(f) if isinstance(f, (tuple, list)) else _split_spec(f) for f in (filters or [])]


def _kpi_filter(spec):
    """A filter (a member spec, or a (filter, value) pair) as Data/KPIExecute takes it: {name, value}.
    An MDX-based KPI names its filters by level ([aged].[h1].[age group], &[0 to 29]); other KPIs
    use their own names and values (Period, Minute)."""
    name, value = _pairs([spec])[0]
    return {'name': name, 'value': value}


def _html_to_markdown(html):
    """Sidebar HTML (text and links) as Markdown; other tags are dropped."""
    text = re.sub(r'<a\s[^>]*href="([^"]+)"[^>]*>(.*?)</a>', r'[\2](\1)', html or '', flags=re.I | re.S)
    text = re.sub(r'<br\s*/?>', '\n', text, flags=re.I)
    text = re.sub(r'<[^>]+>', '', text)
    return text.replace('&amp;', '&').replace('&lt;', '<').replace('&gt;', '>').replace('&quot;', '"').strip()


class IrisBI:
    """Client for the IRIS BI REST API of one namespace, e.g. http://host/api/deepsee/v3/SC."""

    def __init__(self, base, user, password, timeout=90):
        self.base = base.rstrip('/')
        self.timeout = timeout
        token = base64.b64encode(('%s:%s' % (user, password)).encode()).decode()
        self.headers = {'Authorization': 'Basic ' + token, 'Accept': 'application/json'}

    # ------------------------------------------------------------------ transport

    def call(self, method, path, body=None):
        """One request; returns the parsed JSON. Raises BIError on HTTP errors and on Info.Error."""
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(self.base + '/' + path.lstrip('/'), data=data, method=method,
                                         headers=dict(self.headers))
        if data is not None:
            request.add_header('Content-Type', 'application/json')
        try:
            with urllib.request.urlopen(request, timeout=self.timeout) as response:
                text = response.read().decode('utf-8', 'replace')
        except urllib.error.HTTPError as error:
            raise BIError('%s %s: HTTP %s %s' % (method, path, error.code, error.read()[:300].decode('utf-8', 'replace')))
        except (urllib.error.URLError, OSError) as error:
            raise BIError('%s %s: %s' % (method, path, error))
        try:
            answer = json.loads(text) if text else {}
        except ValueError:
            raise BIError('%s %s: not JSON: %s' % (method, path, text[:200]))
        problem = (answer.get('Info') or {}).get('Error') if isinstance(answer, dict) else None
        if problem:
            message = problem.get('ErrorMessage') if isinstance(problem, dict) else str(problem)
            raise BIError('%s %s: %s' % (method, path, message))
        return answer

    # ------------------------------------------------------------------ catalogue

    def dashboards(self):
        return (self.call('GET', 'Info/Dashboards').get('Result') or {}).get('Dashboards') or []

    def pivots(self):
        return (self.call('GET', 'Info/Pivots').get('Result') or {}).get('Pivots') or []

    def filter_members(self, source, spec):
        """[(text, value)] of a filter of a cube or of a KPI (name.kpi): for a cube the value is the
        member key such as &[UPS] or &[<null>]; a KPI has its own values. Slashes in the data source
        stay as they are: the web server refuses encoded ones, and IRIS reads the name with them."""
        path = 'Info/FilterMembers/%s/%s' % (urllib.parse.quote(source, safe='/'), urllib.parse.quote(spec, safe=''))
        members = (self.call('GET', path).get('Result') or {}).get('FilterMembers') or []
        return [(m.get('text', ''), m.get('value', '')) for m in members]

    # ------------------------------------------------------------------ dashboards and pivots

    def dashboard(self, name):
        """The dashboard's widgets, geometry and filter controls (Data/GetDashboard), or its folder's
        pivot tables when that endpoint is not available."""
        name = name[:-len('.dashboard')] if name.endswith('.dashboard') else name
        try:
            answer = self.call('GET', 'Data/GetDashboard/' + urllib.parse.quote(name + '.dashboard', safe='/'))
        except BIError as error:
            return self._dashboard_from_pivots(name, str(error))
        r = answer.get('Result') or {}
        geometry = {g.get('name'): g for g in r.get('widgetsGeometry') or []}
        widgets = []
        for w in r.get('widgets') or []:
            g = geometry.get(w.get('name'), {})
            controls = [Control(label=c.get('label') or c.get('targetPropertyDisplay') or c.get('targetProperty', ''),
                                target_property=c.get('targetProperty', ''), target=c.get('target') or '*',
                                location=c.get('location') or 'widget', default=str(c.get('value') or ''))
                        for c in w.get('controls') or [] if c.get('action') == 'applyFilter' and c.get('targetProperty')]
            widgets.append(Widget(
                name=w.get('name', ''), title=w.get('title') or w.get('name', ''),
                subtype=w.get('subtype') or w.get('subtypeClass') or 'pivot',
                data_source=w.get('dataSource', ''), base_mdx=w.get('baseMDX', ''),
                sidebar=_html_to_markdown(w.get('sidebarContent', '')) if _int(w.get('showSidebar')) else '',
                controls=controls, row=_int(g.get('homeRow')), col=_int(g.get('homeCol')),
                row_span=max(1, _int(g.get('rowSpan'), 1)), col_span=max(1, _int(g.get('colSpan'), 4)),
                type=w.get('type') or 'pivot'))
        return Dashboard(full_name=r.get('fullName', name + '.dashboard'), title=r.get('title') or r.get('name', name),
                         description=r.get('description', ''), grid_cols=max(1, _int(r.get('gridCols'), 12)),
                         widgets=widgets)

    def _dashboard_from_pivots(self, name, reason):
        folder = name.rsplit('/', 1)[0] + '/' if '/' in name else ''
        pivots = sorted(p['fullName'] for p in self.pivots() if p.get('fullName', '').startswith(folder))
        widgets = [Widget(name='pivot%d' % (i + 1), title=p.rsplit('/', 1)[-1], subtype='pivot',
                          data_source=p + '.pivot', row=i // 3, col=4 * (i % 3), col_span=4)
                   for i, p in enumerate(pivots)]
        return Dashboard(full_name=name + '.dashboard', title=name.rsplit('/', 1)[-1], description='',
                         grid_cols=12, widgets=widgets, source='Info/Pivots',
                         note='Data/GetDashboard did not answer (%s); showing the pivot tables of folder %s.' % (reason, folder))

    def pivot_mdx(self, name):
        """The MDX of a saved pivot table (Data/GetPivot)."""
        name = name if name.endswith('.pivot') else name + '.pivot'
        r = self.call('GET', 'Data/GetPivot/' + urllib.parse.quote(name, safe='/')).get('Result') or {}
        return r.get('userMDX') or r.get('mdx') or r.get('baseMDX') or ''

    def run_pivot(self, name, filters=None, mdx=''):
        """Run a saved pivot table. Without filters: Data/PivotExecute. With filters, or when
        PivotExecute fails: its MDX through Data/MDXExecute."""
        name = name if name.endswith('.pivot') else name + '.pivot'
        if not filters:
            try:
                return to_table(self.call('POST', 'Data/PivotExecute', {'PIVOT': name, 'WAIT': 1, 'TIMEOUT': 60}))
            except BIError:
                pass
        return self.mdx(mdx or self.pivot_mdx(name), filters)

    def run_widget(self, widget, filters=None):
        """Run a widget's data source on the server: its pivot table or its KPI. <filters> are
        (filter, value) pairs, as the widget's controls set them, or member specs."""
        pairs = _pairs(filters)
        if widget.kind == 'kpi':
            return self.kpi(widget.source_name, pairs)
        if widget.kind == 'pivot':
            return self.run_pivot(widget.data_source, [name + '.' + value for name, value in pairs], widget.base_mdx)
        raise BIError('widget %s: data source %r is neither a pivot table nor a KPI' % (widget.title, widget.data_source))

    def kpi(self, name, filters=None):
        """Run a KPI (Data/KPIExecute). <filters> are (filter, value) pairs or member specs."""
        body = {'KPI': name}
        if filters:
            body['FILTERS'] = [_kpi_filter(f) for f in filters]
        return kpi_table(self.call('POST', 'Data/KPIExecute', body), name)

    # ------------------------------------------------------------------ queries

    def mdx(self, query, filters=None):
        body = {'MDX': query, 'WAIT': 1, 'TIMEOUT': 60}
        if filters:
            body['FILTERS'] = list(filters)
        return to_table(self.call('POST', 'Data/MDXExecute', body), query)

    def drillthrough(self, query, fields=None, listing=None):
        """Detail rows behind one cell: [{field: value}]. <fields> is a comma-separated list of
        source-table fields (RETURN), <listing> the name of a cube listing; one of them."""
        body = {'MDX': query}
        if fields:
            body['RETURN'] = fields
        elif listing:
            body['LISTING'] = listing
        return (self.call('POST', 'Data/MDXDrillthrough', body).get('Result') or {}).get('children') or []


def member(spec, key):
    """An MDX member expression: member('[Supplier].[H1].[Name]', 'Golden Oven Bakery')."""
    return '%s.&[%s]' % (spec, str(key).replace(']', ']]'))


def finite(value, default=0):
    return value if isinstance(value, (int, float)) and math.isfinite(value) else default
