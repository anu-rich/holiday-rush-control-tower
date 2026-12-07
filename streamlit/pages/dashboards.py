"""IRIS BI dashboards and pivot tables in Streamlit, read through the IRIS BI REST API.

A dashboard saved in the namespace is drawn from its own definition (Data/GetDashboard): its widgets in
their grid rows, each with its side text and its "apply filter" controls as select boxes (members from
Info/FilterMembers). A widget fed by a pivot table runs it on the server (Data/PivotExecute, or its MDX
through Data/MDXExecute when a filter is set); a widget fed by a KPI runs the KPI (Data/KPIExecute).
Bar, column, line and pie widgets are drawn as charts, the others as tables. Widgets fed by anything
else (a business metric, a worksheet) or by nothing are named but not drawn. Any saved pivot table
(Info/Pivots) can also be run on its own. The page opens on this application's dashboard, or on the
one named in ?dashboard=.
"""
import pandas as pd
import streamlit as st

import charts
import hrctapi
from irisbi import BIError, Widget

DEFAULT = 'HRCT/Control Tower'


@st.cache_data(ttl=60, show_spinner=False)
def dashboards():
    """The saved dashboards, this application's first."""
    return sorted((d['fullName'] for d in hrctapi.bi().dashboards()), key=lambda name: (name != DEFAULT, name))


@st.cache_data(ttl=60, show_spinner=False)
def board(name):
    return hrctapi.bi().dashboard(name)


@st.cache_data(ttl=30, show_spinner=False)
def run(data_source, base_mdx, filters):
    """A widget's data, by its data source: a pivot table or a KPI."""
    widget = Widget(name='', title=data_source, subtype='', data_source=data_source, base_mdx=base_mdx)
    return hrctapi.bi().run_widget(widget, list(filters))


@st.cache_data(ttl=30, show_spinner=False)
def run_pivot(name):
    return hrctapi.bi().run_pivot(name)


@st.cache_data(ttl=300, show_spinner=False)
def members(source, spec):
    return hrctapi.bi().filter_members(source, spec) if source else []


@st.cache_data(ttl=60, show_spinner=False)
def pivots():
    return sorted(p['fullName'] for p in hrctapi.bi().pivots())


def frame(table):
    return pd.DataFrame(table.records()) if not table.empty else pd.DataFrame()


def show(table, subtype, row_title=''):
    chart = charts.widget_chart(table, subtype, row_title)
    if chart is not None:
        st.altair_chart(chart, use_container_width=True, theme=None)
    elif table.empty:
        st.caption('No data.')
    else:
        st.dataframe(frame(table), hide_index=True, use_container_width=True)


def pick(control, source, key):
    """A select box for a filter control, opened on the value saved with the control; returns the
    chosen (filter, value) or None for "All"."""
    try:
        options = members(source, control.target_property)
    except BIError as error:
        options = []
        st.caption('%s: no members (%s)' % (control.label, error))
    labels = ['All'] + [text for text, _ in options]
    values = [value for _, value in options]
    index = 1 + values.index(control.default) if control.default in values else 0
    choice = st.selectbox(control.label, labels, index=index, key=key)
    return next(((control.target_property, value) for text, value in options if text == choice), None)


def how(widget, filters):
    if widget.kind == 'kpi':
        chosen = ', '.join('%s = %s' % pair for pair in filters)
        return 'KPI %s, run with Data/KPIExecute%s.' % (widget.source_name, ' with ' + chosen if chosen else '')
    if filters:
        return 'Pivot %s with %s, run with Data/MDXExecute.' % (widget.data_source, ', '.join(name + '.' + value for name, value in filters))
    return 'Pivot %s, run with Data/PivotExecute.' % widget.data_source


st.title('IRIS BI dashboards')
st.caption('Drawn from the dashboard definitions, pivot tables and KPIs saved in IRIS BI, read live through the IRIS BI REST API.')
try:
    names = dashboards()
except BIError as error:
    st.error('IRIS BI is not answering yet (%s). Reload this page in a minute.' % error)
    st.stop()

tab_dashboard, tab_pivots = st.tabs(['Dashboard', 'Pivot tables'])
with tab_dashboard:
    wanted = st.query_params.get('dashboard')
    name = st.selectbox('Dashboard', names, index=names.index(wanted) if wanted in names else 0, key='dashboard')
    dash = board(name)
    st.subheader(dash.title)
    if dash.description:
        st.caption(dash.description)
    if dash.note:
        st.info(dash.note)
    # filter values chosen in the dashboard-level controls, per widget name
    chosen = {}
    for control, targets in dash.controls():
        if control.location != 'dashboard' or not targets:
            continue
        spec = pick(control, targets[0].filter_source, 'dash-%s-%s' % (name, control.target_property))
        if spec:
            for t in targets:
                chosen.setdefault(t.name, []).append(spec)
    for row in dash.rows():
        columns = st.columns([w.col_span for w in row], gap='medium')
        for widget, column in zip(row, columns):
            with column.container(border=True):
                st.markdown('**%s**' % widget.title)
                if widget.kind == 'other':
                    st.caption('Not drawn: this %s widget is fed by %s, which is neither a pivot table nor a KPI.'
                               % (widget.type, widget.data_source or 'no data source'))
                    continue
                filters = list(chosen.get(widget.name, []))
                for control in widget.controls:
                    if control.location == 'dashboard':
                        continue
                    spec = pick(control, widget.filter_source, '%s-%s-%s' % (name, widget.name, control.target_property))
                    if spec:
                        filters.append(spec)
                try:
                    table = run(widget.data_source, widget.base_mdx, tuple(filters))
                except BIError as error:
                    st.error(str(error))
                    continue
                show(table, widget.subtype, ' / '.join(table.row_levels))
                if widget.sidebar:
                    st.caption(widget.sidebar)
                with st.expander('Data and query'):
                    st.dataframe(frame(table), hide_index=True, use_container_width=True)
                    st.code(table.mdx, language='sql')
                    st.caption(how(widget, filters))
    st.caption('Read with Data/GetDashboard' if dash.source == 'Data/GetDashboard' else 'Read with Info/Pivots')

with tab_pivots:
    try:
        saved = pivots()
    except BIError as error:
        saved = []
        st.error(str(error))
    if saved:
        pivot = st.selectbox('Pivot table', saved, index=next((i for i, p in enumerate(saved) if p.startswith('HRCT/')), 0))
        try:
            table = run_pivot(pivot)
        except BIError as error:
            st.error(str(error))
        else:
            subtype = 'columnChart' if len(table.columns) <= 3 and len(table.rows) <= 12 else 'barChart'
            show(table, subtype, ' / '.join(table.row_levels))
            st.dataframe(frame(table), hide_index=True, use_container_width=True)
            st.code(table.mdx, language='sql')
