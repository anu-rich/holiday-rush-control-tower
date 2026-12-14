"""Sam's supplier call: pick a supplier, see its overdue truck that store orders wait for, or the one that
brings the part that runs short next, its late deliveries and the orders at stake, see who can cover the
parts due, decide whom to call, and close the supplier's SCO issue with the note.

The figures come from four IRIS BI cubes through the IRIS BI REST API (Data/MDXExecute and
Data/MDXDrillthrough): HRCTSupplierRisk, HRCTSupplierDelivery, HRCTPurchaseOrderRisk and
HRCTSupplierCapacity (this application's own dataset). The call sheet (the recommended calls) and the
close action come from the Control Tower's REST API; supplier, carrier and part names for the ids in
the drill-throughs come from SCO's Data API.
"""
import datetime

import pandas as pd
import streamlit as st

import charts
import hrctapi
from irisbi import BIError, member

SUPPLIER = '[Supplier].[H1].[Name]'
STATE = {'Open': 'call today', 'Handled': 'handled today', 'None': 'no call needed'}


@st.cache_data(ttl=30, show_spinner=False)
def as_of():
    return hrctapi.app('as-of')


@st.cache_data(ttl=30, show_spinner=False)
def suppliers():
    """Every supplier with its figures and its call state (cube HRCTSupplierRisk) and its id (SCO's Data API)."""
    ids = {s.get('name'): s.get('uid') for s in hrctapi.suppliers()}
    bi = hrctapi.bi()
    figures = bi.mdx('SELECT {[Measures].[Delivered],[Measures].[Late],[Measures].[DueOrders],[Measures].[DueValue],[Measures].[DueUnits],'
                     '[Measures].[BlockedOrders],[Measures].[LatePromised]} ON 0, '
                     'NON EMPTY [Supplier].[H1].[Name].Members ON 1 FROM [HRCTSupplierRisk]')
    states = bi.mdx('SELECT NON EMPTY [CallAction].[H1].[State].Members ON 0, '
                    'NON EMPTY [Supplier].[H1].[Name].Members ON 1 FROM [HRCTSupplierRisk]')
    state_of = {row[0]: next((state for state, n in zip(states.columns, values) if n), 'None')
                for row, values in zip(states.rows, states.values)}
    out = []
    for row, (delivered, late, due_orders, due_value, due_units, blocked, late_promised) in zip(figures.rows, figures.values):
        name = row[0]
        state = state_of.get(name, 'None')
        if name not in ids:
            continue
        delivered, late = int(delivered or 0), int(late or 0)
        out.append({'id': ids[name], 'name': name, 'state': state, 'delivered': delivered, 'late': late,
                    'latePct': round(100.0 * late / delivered, 1) if delivered else 0.0,
                    'keptPct': round(100.0 * (delivered - int(late_promised or 0)) / delivered, 1) if delivered else 0.0,
                    'blockedOrders': int(blocked or 0),
                    'dueOrders': int(due_orders or 0), 'dueValue': float(due_value or 0), 'dueUnits': int(due_units or 0)})
    # the suppliers to call first: the one whose overdue truck holds up store orders, then by the
    # value of the orders due; then the others
    return sorted(out, key=lambda s: (s['state'] != 'Open', -s['blockedOrders'], -s['dueValue'], s['name']))


@st.cache_data(ttl=30, show_spinner=False)
def call_sheet(supplier_id):
    return hrctapi.call_sheet(supplier_id)


@st.cache_data(ttl=30, show_spinner=False)
def deliveries(name):
    table = hrctapi.bi().mdx('SELECT NON EMPTY [Delivery].[H1].[Status].Members ON 0, '
                             'NON EMPTY [ArrivalDay].[H1].[Day].Members ON 1 FROM [HRCTSupplierDelivery]',
                             filters=[member(SUPPLIER, name)])
    return [{'day': row[0], 'status': status, 'deliveries': value}
            for row, values in zip(table.rows, table.values) for status, value in zip(table.columns, values)
            if value and row[0] != 'Not arrived' and status != 'In transit']


@st.cache_data(ttl=30, show_spinner=False)
def late_deliveries(name):
    rows = hrctapi.bi().drillthrough(
        'DRILLTHROUGH SELECT FROM [HRCTSupplierDelivery] WHERE (%s,[Delivery].[H1].[Status].&[Late])' % member(SUPPLIER, name),
        fields='uid,requestedTimeOfArrival,actualTimeOfArrival,carrierId')
    carriers = carrier_names()
    out = []
    for r in rows:
        requested, arrived = _time(r.get('requestedTimeOfArrival')), _time(r.get('actualTimeOfArrival'))
        out.append({'Shipment': (r.get('uid') or '')[:8], 'Requested': requested, 'Arrived': arrived,
                    'Days late': round((arrived - requested).total_seconds() / 86400, 1) if requested and arrived else None,
                    'Carrier': carriers.get(r.get('carrierId'), r.get('carrierId'))})
    return sorted(out, key=lambda r: r['Arrived'] or datetime.datetime.min, reverse=True)


@st.cache_data(ttl=300, show_spinner=False)
def carrier_names():
    """{carrier id: name} from SCO's Data API (the drill-through returns the ids)."""
    try:
        return {c.get('uid'): c.get('name') for c in hrctapi.carriers()}
    except hrctapi.APIError:
        return {}


@st.cache_data(ttl=30, show_spinner=False)
def orders_due(name):
    table = hrctapi.bi().mdx('SELECT {[Measures].[Units],[Measures].[Value]} ON 0, '
                             'NON EMPTY [Product].[H1].[Name].Members ON 1 FROM [HRCTPurchaseOrderRisk]',
                             filters=[member(SUPPLIER, name), member('[Due].[H1].[Window]', 'Due in 7 days')])
    return [{'part': row[0], 'units': int(values[0] or 0), 'value': float(values[1] or 0)}
            for row, values in zip(table.rows, table.values) if values[0]]


@st.cache_data(ttl=30, show_spinner=False)
def capacity():
    """Every spare-capacity offer of the own dataset, drilled through from cube HRCTSupplierCapacity:
    {(part name, supplier name): {spare, lead, cost, latePct}}."""
    rows = hrctapi.bi().drillthrough('DRILLTHROUGH SELECT FROM [HRCTSupplierCapacity]',
                                     fields='facilityId,productId,bandwidth,leadTime,unitCost')
    sites = {s.get('primaryLocationId'): s.get('name') for s in hrctapi.suppliers()}
    parts = {p.get('uid'): p.get('name') for p in hrctapi.products()}
    late = {s['name']: s['latePct'] for s in suppliers()}
    offers = {}
    for r in rows:
        supplier = sites.get(r.get('facilityId'), r.get('facilityId'))
        offers[(parts.get(r.get('productId'), r.get('productId')), supplier)] = {
            'spare': _float(r.get('bandwidth')), 'lead': _float(r.get('leadTime')), 'cost': _float(r.get('unitCost')),
            'latePct': late.get(supplier)}
    return offers


def _float(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def _time(text):
    try:
        return datetime.datetime.strptime((text or '')[:19], '%Y-%m-%d %H:%M:%S')
    except ValueError:
        return None


def _usd(value):
    """Whole dollars, half a dollar up, as Sam's page and the call sheet write them."""
    return 'USD {:,}'.format(int((value or 0) + 0.5))


# ---------------------------------------------------------------------------------------------- page

st.title('Supplier call')
try:
    asof = as_of()
    everyone = suppliers()
except (BIError, hrctapi.APIError) as error:
    st.error('IRIS is not answering yet (%s). The Control Tower finishes starting a few minutes after '
             '`docker compose up`; reload this page then.' % error)
    st.stop()

day = datetime.date.fromisoformat(asof['date'])
st.caption('CrunchCo Distribution Center · data as of %s · charts and tables from IRIS BI cubes, read live through '
           'the IRIS BI REST API; the boxes about shipments and the calls come from the application\'s own API'
           % day.strftime('%a, %b %d, %Y').replace(' 0', ' '))

if not everyone:
    st.error('IRIS BI returned no suppliers. Reload this page in a minute.')
    st.stop()
by_id = {s['id']: s for s in everyone}
wanted = st.query_params.get('supplier')
ids = [s['id'] for s in everyone]
choice = st.selectbox(
    'Supplier', ids, index=ids.index(wanted) if wanted in ids else 0, key='supplier',
    format_func=lambda i: '%s · %s · %.1f %% late · %s due' % (
        by_id[i]['name'], STATE.get(by_id[i]['state'], by_id[i]['state']), by_id[i]['latePct'], _usd(by_id[i]['dueValue'])))
st.query_params['supplier'] = choice
supplier = by_id[choice]
name = supplier['name']

try:
    sheet = call_sheet(choice)
except hrctapi.APIError as error:
    st.error('The call sheet could not be read: %s' % error)
    st.stop()
period = sheet['period']

flag = {'Open': ':red[**Call today**]', 'Handled': ':green[**Handled today**]'}.get(supplier['state'], ':green[**No call needed**]')
st.markdown('%s · %.1f %% of its deliveries arrived more than %d h after the requested time (%.1f %% kept the date it '
            'promised itself) · a supplier gets a call at %d %% or more when orders are due, when its overdue truck holds '
            'up store orders, or when its truck brings the part that runs short next if nothing else arrives' % (flag, supplier['latePct'], sheet['lateHours'], supplier['keptPct'], round(sheet['callShare'] * 100)))
blocking = sheet['supplier'].get('blocking') or []
for held in blocking:
    where = ', last position %d km (%d miles) from the warehouse' % (held['km'], held['miles']) if held.get('km') is not None else ''
    st.error('**Overdue: shipment %s with %s %s**, promised for %s, %d %s overdue%s. %d store %s due to ship by %s wait for %s of them (%s of baskets still to ship).'
             % (held['short'], '{:,}'.format(int(held['units'])), held['name'],
                datetime.date.fromisoformat(held['promised']).strftime('%b %d').replace(' 0', ' '),
                held['daysOverdue'], 'day' if held['daysOverdue'] == 1 else 'days', where,
                held['orders'], 'order' if held['orders'] == 1 else 'orders', held['shipDayName'],
                '{:,}'.format(int(held['missing'])), _usd(held['value'])))
# its truck brings the part that runs short once today's missing part is here
second = sheet['supplier'].get('nextShortage')
if second:
    truck = second['shipment']
    late = ', %d %s overdue' % (truck['daysOverdue'], 'day' if truck['daysOverdue'] == 1 else 'days') if truck['overdue'] else ''
    where = ', last position %d km (%d miles) from the warehouse' % (truck['km'], truck['miles']) if truck.get('km') is not None else ''
    others = second['others']
    more = '%d more %s with %s %s overdue or promised by then' % (
        others['shipments'], 'shipment' if others['shipments'] == 1 else 'shipments', '{:,}'.format(int(others['units'])),
        'is' if others['shipments'] == 1 else 'are') if others['shipments'] else 'no other shipment with the part is promised by then'
    st.warning('**%s: shipment %s with %s %s**, promised for %s%s%s. This part runs short next: if nothing else arrives, by %s %d store %s wait for %s of them; %s.'
               % ('Overdue' if truck['overdue'] else 'On the way', truck['short'], '{:,}'.format(int(truck['units'])), second['name'],
                  datetime.date.fromisoformat(truck['promised']).strftime('%b %d').replace(' 0', ' '), late, where,
                  second['shipDayName'], second['orders'], 'order' if second['orders'] == 1 else 'orders', '{:,}'.format(int(second['missing'])),
                  more if others['overdue'] else more.replace('overdue or ', '')))
for coming in (sheet['supplier'].get('carrying') or [])[:2]:
    where = ', %d km (%d miles) from the warehouse' % (coming['km'], coming['miles']) if coming.get('km') is not None else ''
    eta = ', carrier\'s ETA %s' % datetime.date.fromisoformat(coming['eta']).strftime('%b %d').replace(' 0', ' ') if coming.get('eta') else ''
    st.warning('**On the way: shipment %s with %s %s**, promised for %s%s%s. %d store %s due to ship by %s wait for %s of them.'
               % (coming['short'], '{:,}'.format(int(coming['units'])), coming['name'],
                  datetime.date.fromisoformat(coming['promised']).strftime('%b %d').replace(' 0', ' '), eta, where,
                  coming['orders'], 'order' if coming['orders'] == 1 else 'orders', coming['shipDayName'],
                  '{:,}'.format(int(coming['missing']))))
m1, m2, m3, m4 = st.columns(4)
m1.metric('Deliveries to date', '{:,}'.format(supplier['delivered']))
m2.metric('More than %d h late' % sheet['lateHours'], '{:,}'.format(supplier['late']),
          help='Arrived more than %d hours after the requested time.' % sheet['lateHours'])
m3.metric('Purchase orders due %s' % period, '{:,}'.format(supplier['dueOrders']))
m4.metric('Value due %s' % period, _usd(supplier['dueValue']))

left, right = st.columns([3, 2], gap='large')
with left:
    st.subheader('Late deliveries')
    rows = deliveries(name)
    chart = charts.deliveries_by_day(rows)
    if chart is not None:
        st.altair_chart(chart, use_container_width=True, theme=None)
    st.caption('Deliveries by arrival day against the requested time (cube HRCTSupplierDelivery).')
    late = late_deliveries(name) if supplier['late'] else []
    with st.expander('The %d late deliveries, latest first' % len(late)):
        if late:
            st.dataframe(pd.DataFrame(late), hide_index=True, use_container_width=True,
                         column_config={'Requested': st.column_config.DatetimeColumn(format='MMM D, HH:mm'),
                                        'Arrived': st.column_config.DatetimeColumn(format='MMM D, HH:mm')})
        st.caption('Drill-through to the source records (Data/MDXDrillthrough).')
with right:
    st.subheader('Orders due %s' % period)
    due = orders_due(name)
    chart = charts.units_by_part(due)
    if chart is not None:
        st.altair_chart(chart, use_container_width=True, theme=None)
        st.caption('%s units on %d open purchase orders, %s (cube HRCTPurchaseOrderRisk).'
                   % ('{:,}'.format(sum(d['units'] for d in due)), supplier['dueOrders'], _usd(sum(d['value'] for d in due))))
    else:
        st.info('Nothing is due from %s %s.' % (name, period))

if due:
    st.subheader('Who can cover the parts due')
    offers = capacity()
    recommended = {item['name']: (item.get('backup') or {}).get('name') for item in sheet['supplier']['items']}
    table = []
    for d in sorted(due, key=lambda d: (-d['units'], d['part'])):
        options = [(s, o) for (p, s), o in offers.items() if p == d['part'] and s != name]
        for other, offer in sorted(options, key=lambda so: (so[0] != recommended.get(d['part']), -min(so[1]['spare'] or 0, d['units']), so[0])):
            if (offer['latePct'] or 0) >= sheet['callShare'] * 100:
                why = 'late itself'
            elif (offer['lead'] or 0) > sheet['backupLeadDays']:
                why = 'too slow'
            else:
                why = 'backup' if other == recommended.get(d['part']) else 'possible'
            table.append({'Part': d['part'], 'Units due': d['units'], 'Supplier': other, 'Use': why,
                          'Spare a week': int(offer['spare'] or 0), 'Lead time (days)': int(offer['lead'] or 0),
                          'Its late share (%)': offer['latePct'], 'Price (USD)': offer['cost']})
        if not options:
            table.append({'Part': d['part'], 'Units due': d['units'], 'Supplier': '', 'Use': 'no offer', 'Spare a week': None,
                          'Lead time (days)': None, 'Its late share (%)': None, 'Price (USD)': None})
    st.dataframe(pd.DataFrame(table), hide_index=True, use_container_width=True, height=min(420, 36 + 35 * len(table)),
                 column_config={'Its late share (%)': st.column_config.NumberColumn(format='%.1f'),
                                'Price (USD)': st.column_config.NumberColumn(format='%.2f')})
    st.caption('Spare weekly capacity of the suppliers for the holiday rush: this application\'s own, made-up dataset, '
               'in SCO\'s ProductionCapacity object (cube HRCTSupplierCapacity). A backup must deliver within %d days '
               'and be late on less than %d percent of its deliveries against the date asked; the one that covers most of the units is chosen.'
               % (sheet['backupLeadDays'], round(sheet['callShare'] * 100)))

st.subheader('Whom to call')
decision = sheet['decision']
box = st.container(border=True)
box.markdown('**%s**' % decision['headline'])
box.markdown('\n'.join('%d. %s' % (i, step) for i, step in enumerate(decision['steps'], 1)))
line = sheet.get('line') or {}
done = st.session_state.pop('closed', None)
if done:
    box.success(done)
if line.get('handled'):
    handled = line['handled']
    box.success('Handled today: %s (%s, %s)' % (handled.get('note', ''), handled.get('closedBy', ''), handled.get('closedAt', '')))
elif line.get('issue'):
    uid = line['issue']['uid']
    backups = sheet['supplier']['backupCalls']
    note = 'Called %s about the %d purchase orders due %s.' % (name, supplier['dueOrders'], period)
    if blocking:
        note = 'Called %s about shipment %s (%s %s, promised for %s).' % (
            name, blocking[0]['short'], '{:,}'.format(int(blocking[0]['units'])), blocking[0]['name'],
            datetime.date.fromisoformat(blocking[0]['promised']).strftime('%b %d').replace(' 0', ' '))
        backup = blocking[0].get('backup')
        if backup:
            # the last day on which an order still arrives by the ship day; none when it is too late for that
            last_day = backup.get('orderBy') or ''
            when = '' if not last_day else ' today' if last_day == sheet['asOf'] else ' by %s' % backup['orderByName']
            note += ' If it will not be here by %s: order from %s%s.' % (blocking[0]['shipDayName'], backup['name'], when)
    elif second:
        note = 'Called %s about shipment %s (%s %s, promised for %s). Needed by %s if nothing else arrives.' % (
            name, truck['short'], '{:,}'.format(int(truck['units'])), second['name'],
            datetime.date.fromisoformat(truck['promised']).strftime('%b %d').replace(' 0', ' '), second['shipDayName'])
    elif backups:
        note += ' If they cannot confirm: %s.' % ', then '.join(b['name'] for b in backups[:2])
    text = box.text_area('Note for SCO issue %s' % uid, value=note, key='note-' + choice, max_chars=2000)
    if box.button('Close the SCO issue with this note', type='primary', key='close-' + choice):
        try:
            hrctapi.close_issue(uid, text.strip() or note)
            st.cache_data.clear()
            st.session_state['closed'] = 'SCO issue %s is closed with your note; the line moved to "Handled today" on Sam\'s page.' % uid
            st.rerun()
        except hrctapi.APIError as error:
            box.error('SCO did not close the issue: %s' % error)
elif decision['call']:
    box.info('SCO raises the issue for this call within a minute; reload the page to close it with a note.')
st.link_button("Back to Sam's page", hrctapi.PAGE_URL + '/hrct/ui/')
