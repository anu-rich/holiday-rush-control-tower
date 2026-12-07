"""Altair charts for the Streamlit pages: one per IRIS BI widget type, and the two charts of the
supplier call page. Colours: a fixed categorical order for series (never cycled; more than eight
series fall back to a table); series that are delivery states (Early, On time, Late) get light blue,
blue and red, always named in the legend and the tooltip.
"""
import altair as alt
import pandas as pd

FONT = 'system-ui, -apple-system, "Segoe UI", Roboto, sans-serif'
INK = '#1b2230'
MUTED = '#5d6676'
GRID = '#e7e7e7'
AXIS = '#c2c2c2'
SURFACE = '#ffffff'
SERIES = ['#257de0', '#f47230', '#00b894', '#f2a600', '#ee7fac', '#008a17', '#6a4ce2', '#ec4647']
DELIVERY = {'Early': '#84b9f3', 'On time': '#257de0', 'Late': '#dc3c3d', 'In transit': '#9c9c9c'}
# the same states as IRIS BI members name them
STATES = dict(DELIVERY, OnTime=DELIVERY['On time'], InTransit=DELIVERY['In transit'])

HORIZONTAL = {'barChart', 'barChartStacked', 'barChart3D', 'barChartStacked3D'}
VERTICAL = {'columnChart', 'columnChartStacked', 'columnChart3D', 'columnChartStacked3D'}
LINES = {'lineChart', 'lineChartMarkers', 'areaChart', 'timeChart'}
PIES = {'pieChart', 'donutChart', 'pieChart3D', 'donutChart3D'}


def _finish(chart, height):
    return (chart.properties(height=height, background=SURFACE)
            .configure(font=FONT)
            .configure_axis(labelColor=MUTED, titleColor=MUTED, gridColor=GRID, domainColor=AXIS, tickColor=AXIS,
                            labelFontSize=11, titleFontSize=11, titleFontWeight='normal')
            .configure_legend(labelColor=INK, titleColor=MUTED, labelFontSize=11, orient='bottom', symbolType='square',
                              labelLimit=240)
            .configure_view(strokeWidth=0))


def widget_chart(table, subtype, row_title='', value_format=',.0f'):
    """An Altair chart for a pivot result drawn as the IRIS BI widget subtype, or None when the widget
    is a table (or has more series than colours)."""
    if table.empty or len(table.columns) > len(SERIES):
        return None
    labels = [' / '.join(r) if r else '' for r in table.rows]
    data = pd.DataFrame([{'label': labels[i], 'series': table.columns[j], 'value': value}
                         for i, row in enumerate(table.values) for j, value in enumerate(row) if value is not None])
    if data.empty:
        return None
    multi = len(table.columns) > 1
    stacked = 'Stacked' in subtype
    palette = ([STATES[c] for c in table.columns] if all(c in STATES for c in table.columns)
               else SERIES[:len(table.columns)])
    # a narrow widget fits two short legend entries a row, or one long one
    columns = 1 if max(len(c) for c in table.columns) > 16 else 2
    color = (alt.Color('series:N', title=None, sort=table.columns, scale=alt.Scale(domain=table.columns, range=palette),
                       legend=alt.Legend(columns=columns))
             if multi else alt.value(SERIES[0]))
    tooltip = [alt.Tooltip('label:N', title=row_title or 'Member')]
    if multi:
        tooltip.append(alt.Tooltip('series:N', title='Measure'))
    tooltip.append(alt.Tooltip('value:Q', title='Value', format=value_format))
    gap = {'stroke': SURFACE, 'strokeWidth': 1.5} if stacked and multi else {}
    if subtype in HORIZONTAL:
        y = alt.Y('label:N', sort=labels, title=None, axis=alt.Axis(labelLimit=160))
        x = alt.X('value:Q', title=None, stack='zero' if stacked else None)
        encode = dict(y=y, x=x, color=color, tooltip=tooltip)
        if multi and not stacked:
            encode['yOffset'] = alt.YOffset('series:N', sort=table.columns)
        per_row = len(table.columns) if multi and not stacked else 1
        chart = alt.Chart(data).mark_bar(cornerRadiusEnd=3, **gap).encode(**encode)
        return _finish(chart, max(140, 22 * per_row * len(labels) + 40))
    if subtype in VERTICAL:
        upright = len(labels) <= 6 and max(len(label) for label in labels) <= 10
        x = alt.X('label:N', sort=labels, title=None, axis=alt.Axis(labelAngle=0 if upright else -35, labelLimit=120))
        y = alt.Y('value:Q', title=None, stack='zero' if stacked else None)
        encode = dict(x=x, y=y, color=color, tooltip=tooltip)
        if multi and not stacked:
            encode['xOffset'] = alt.XOffset('series:N', sort=table.columns)
        chart = alt.Chart(data).mark_bar(cornerRadiusEnd=3, **gap).encode(**encode)
        return _finish(chart, 260)
    if subtype in LINES:
        x = alt.X('label:N', sort=labels, title=None,
                  axis=alt.Axis(labelAngle=-40, labelOverlap='greedy', labelLimit=120))
        y = alt.Y('value:Q', title=None, scale=alt.Scale(zero=False))
        line = alt.Chart(data).mark_line(strokeWidth=2, point=alt.OverlayMarkDef(size=36, filled=True)).encode(
            x=x, y=y, color=color, tooltip=tooltip)
        return _finish(line, 260)
    if subtype in PIES and not multi:
        chart = alt.Chart(data).mark_arc(innerRadius=50, stroke=SURFACE, strokeWidth=2).encode(
            theta=alt.Theta('value:Q'),
            color=alt.Color('label:N', title=None, sort=labels,
                            scale=alt.Scale(domain=labels, range=SERIES[:len(labels)])),
            tooltip=tooltip)
        return _finish(chart, 260) if len(labels) <= len(SERIES) else None
    return None


def deliveries_by_day(rows):
    """Stacked columns of deliveries per arrival day. rows: [{'day': 'YYYY-MM-DD', 'status': ..., 'deliveries': n}]."""
    data = pd.DataFrame(rows)
    if data.empty:
        return None
    statuses = [s for s in DELIVERY if s in set(data['status'])]
    data['date'] = pd.to_datetime(data['day'])
    data['rank'] = data['status'].map({s: i for i, s in enumerate(statuses)})
    chart = alt.Chart(data).mark_bar(cornerRadiusEnd=2, stroke=SURFACE, strokeWidth=1).encode(
        x=alt.X('yearmonthdate(date):T', title=None, axis=alt.Axis(format='%b %d', labelAngle=0, tickCount=8)),
        y=alt.Y('sum(deliveries):Q', title='Deliveries', stack='zero'),
        color=alt.Color('status:N', title=None, sort=statuses,
                        scale=alt.Scale(domain=statuses, range=[DELIVERY[s] for s in statuses])),
        order=alt.Order('rank:Q'),
        tooltip=[alt.Tooltip('yearmonthdate(date):T', title='Arrived', format='%a %b %d'),
                 alt.Tooltip('status:N', title='Against the requested time'),
                 alt.Tooltip('sum(deliveries):Q', title='Deliveries')])
    return _finish(chart, 240)


def units_by_part(rows):
    """Horizontal bars of the units due per part. rows: [{'part': ..., 'units': n, 'value': usd}]."""
    data = pd.DataFrame(rows)
    if data.empty:
        return None
    order = list(data.sort_values(['units', 'part'], ascending=[False, True])['part'])
    chart = alt.Chart(data).mark_bar(cornerRadiusEnd=3, color=SERIES[0]).encode(
        y=alt.Y('part:N', sort=order, title=None, axis=alt.Axis(labelLimit=200)),
        x=alt.X('units:Q', title='Units due'),
        tooltip=[alt.Tooltip('part:N', title='Part'), alt.Tooltip('units:Q', title='Units', format=','),
                 alt.Tooltip('value:Q', title='Value (USD)', format=',.0f')])
    return _finish(chart, max(140, 20 * len(order) + 40))
