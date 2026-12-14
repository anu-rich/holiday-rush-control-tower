"""Expected values computed straight from the contest CSV files, independently of the application.

The tests compare what the running application reports (through its REST API and SCO's) with
these numbers. Nothing here imports the application's code or reads its database: every rule is
written out again from its plain-language definition (see web/how.html).

Rules, for an as-of date D (calendar days, times compared as written in the files):
- A supply shipment is delivered when it has a DeliveryDate on or before D; it is late when it
  arrived more than 8 hours after its RequestedDeliveryDate, early when more than 8 hours before.
- A supplier gets a call when 20 % or more of its delivered shipments were late and it has purchase
  orders that are not Closed with a RequestedDeliveryDate from D+1 to D+7, or when one of its
  shipments is overdue (not delivered, CommittedDeliveryDate before D) and carries a part that
  store orders wait for.
- Packing: the ship day is the next working day after D. A store order is due when its status is
  Open or PartialShip, its CommittedShipDate is on or before the ship day and something is left to
  ship (line quantity minus the shipped quantity of that line). It needs quantity left x BOM (rows
  that are not alternates). A lot can be used when it expires 22 days or more after the ship day.
  Orders are served by CommittedShipDate, RequestedDeliveryDate, ID; an order gets all its parts
  or none.
- Trucks: every shipment on the way that carries a missing part, the overdue ones first, then by
  promised date, the nearer one first. Who can deliver instead: a supplier with spare capacity whose
  lead time (calendar days) ends by the ship day, to be ordered by the ship day minus that lead time;
  when there is none, the one with the shortest lead time within 7 days, marked as too late.
- A truck covers 800 km of road a day, and the road is 1.2 times the straight line: the earliest day a
  shipment can be here is D plus the whole days of that drive.
- What if N more units of a missing part arrive by the next ship day: the same rules with N units more
  in stock, for the next ship day and the four after it. A later ship day has all orders due by then and
  the lots of today that can still ship then. The units of a shipment count from the ship day on or
  after the earliest day it can be here.
- Ship today: lots with 22 to 28 days left that have 21 or fewer left on the ship day. The last day of
  such a lot: the last working day with more than 21 days left; D when no working day is left.
- A lot is in stock when its quantity is above 0. Days left = expiration date - D. Expired: 0 or
  fewer; too soon to ship: 1 to 21; ship first: 22 to 28 (it leaves the ship window within 7 days).
- Unit cost of a part = purchase order line value / quantity; basket price = sales order line value
  / quantity (each is a single price in this dataset).
- A store order (sales order) is past its committed date when it is not Closed and its
  CommittedDeliveryDate is before D.
- Basket revenue = sales order lines of orders placed on or before D. Demand plan for the next 28
  days (D+1 to D+28) is prorated by calendar days; booked = order lines whose order's
  RequestShipDate falls in the same days.
"""
import collections
import csv
import datetime
import hashlib
import json
import math
import os
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..', '..')
MANIFEST = os.path.join(ROOT, 'data', 'contest', 'dataset.json')
DATA = os.environ.get('CONTEST_DATA') or os.path.join(HERE, '.data', 'contest')
FIXTURE = os.path.join(ROOT, 'docker', 'weather', 'open-meteo-harrisburg.json')
CAPACITY = os.path.join(ROOT, 'data', 'capacity', 'productionCapacity.csv')
BACKUP_LEAD_DAYS = 7
SHIP_WINDOW_DAYS = 21
LATE_HOURS = 8
CALL_SHARE = 0.20
DUE_DAYS = 7
PLAN_DAYS = 28
SHIP_FIRST_DAYS = 7
HUMID_RH = 85
WINDOW_HOURS = 72
MIN_HUMID_HOURS = 3
SENSITIVE = ('Candy', 'Cookies', 'Snacks')
SITE = 'LOC-WARE-001'
KM_PER_TRUCK_DAY = 800
ROAD_FACTOR = 1.2


_downloaded = False


def contest_folder():
    """The folder with the contest CSV files. The files named in data/contest/dataset.json are
    downloaded into tests/py/.data/contest the first time (each checked against its SHA-256);
    CONTEST_DATA points to another folder that holds them."""
    global _downloaded
    if _downloaded:
        return DATA
    with open(MANIFEST, encoding='utf-8') as f:
        manifest = json.load(f)
    os.makedirs(DATA, exist_ok=True)
    for item in manifest['files']:
        path = os.path.join(DATA, item['name'])
        if os.path.exists(path):
            with open(path, 'rb') as f:
                if hashlib.sha256(f.read()).hexdigest() == item['sha256']:
                    continue
        with urllib.request.urlopen(manifest['download'] + item['name'], timeout=120) as response:
            data = response.read()
        if hashlib.sha256(data).hexdigest() != item['sha256']:
            raise RuntimeError(item['name'] + ': the downloaded file does not have the SHA-256 of the manifest')
        with open(path, 'wb') as f:
            f.write(data)
    _downloaded = True
    return DATA


def rows(file_name):
    """Data rows of one contest file as dicts (blank lines ignored)."""
    with open(os.path.join(contest_folder(), file_name), encoding='utf-8-sig', newline='') as f:
        return [r for r in csv.DictReader(f) if any((v or '').strip() for v in r.values())]


def row_counts():
    """{file name: data rows} for every file of the manifest."""
    with open(MANIFEST, encoding='utf-8') as f:
        names = [item['name'] for item in json.load(f)['files']]
    return {name: len(rows(name)) for name in sorted(names)}


def _day(text):
    text = (text or '').strip()
    return datetime.date.fromisoformat(text[:10]) if text else None


def _time(text):
    text = (text or '').strip()
    if not text:
        return None
    if len(text) == 10:
        text += ' 00:00:00'
    return datetime.datetime.strptime(text[:19], '%Y-%m-%d %H:%M:%S')


def _date(as_of):
    return datetime.date.fromisoformat(as_of)


def products():
    return {r['ID']: r for r in rows('products.csv')}


def unit_costs():
    value, qty = collections.defaultdict(float), collections.defaultdict(float)
    for line in rows('purchaseOrderLines.csv'):
        value[line['ProductId']] += float(line['Value'])
        qty[line['ProductId']] += float(line['Quantity'])
    return {p: value[p] / qty[p] for p in value if qty[p]}


def unit_prices():
    value, qty = collections.defaultdict(float), collections.defaultdict(float)
    for line in rows('salesOrderLines.csv'):
        value[line['ProductId']] += float(line['Value'])
        qty[line['ProductId']] += float(line['Quantity'])
    return {p: value[p] / qty[p] for p in value if qty[p]}


# ---------------------------------------------------------------- tile 1 and the supplier calls

def suppliers(as_of):
    """Per supplier: delivered, late, early, onTime, latePct, dueOrders, dueValue, dueUnits, items, call. Three
    reasons for a call: late on 20 percent or more with orders due; an overdue truck with a part that store orders
    wait for; the truck with the part that runs short next (next)."""
    day = _date(as_of)
    names = {r['ID']: r['Name'] for r in rows('suppliers.csv')}
    stats = {s: collections.Counter() for s in names}
    for r in rows('supplyShipments.csv'):
        arrived = _time(r['DeliveryDate'])
        if arrived is None or arrived.date() > day:
            continue
        s = stats[r['SupplierId']]
        s['delivered'] += 1
        requested = _time(r['RequestedDeliveryDate'])
        hours = (arrived - requested).total_seconds() / 3600 if requested else 0
        s['late' if hours > LATE_HOURS else ('early' if hours < -LATE_HOURS else 'onTime')] += 1
        promised = _time(r['CommittedDeliveryDate'])
        if promised and (arrived - promised).total_seconds() / 3600 > LATE_HOURS:
            s['latePromised'] += 1
    blocking, carrying = collections.defaultdict(list), collections.defaultdict(list)
    for part in packing(as_of)['parts']:
        for shipment in part['shipments']:
            if shipment['overdue']:
                blocking[shipment['supplierId']].append((shipment['uid'], part['productId']))
            elif shipment['byShipDay']:
                carrying[shipment['supplierId']].append((shipment['uid'], part['productId']))
    first, last = day + datetime.timedelta(days=1), day + datetime.timedelta(days=DUE_DAYS)
    due = {}
    for po in rows('purchaseOrders.csv'):
        when = _day(po['RequestedDeliveryDate'])
        if po['Status'] != 'Closed' and when and first <= when <= last:
            due[po['ID']] = po['SupplierId']
            stats[po['SupplierId']]['dueOrders'] += 1
    items = collections.defaultdict(collections.Counter)
    value = collections.defaultdict(float)
    for line in rows('purchaseOrderLines.csv'):
        supplier = due.get(line['OrderId'])
        if supplier:
            items[supplier][line['ProductId']] += float(line['Quantity'])
            value[supplier] += float(line['Value'])
    follow = next_shortage(as_of)
    if follow and follow['shipment'] and (follow['shipment']['uid'], follow['productId']) in blocking[follow['shipment']['supplierId']]:
        follow = None  # orders wait for this overdue truck today already: that is its reason for a call
    out = []
    for sid in sorted(names):
        s = stats[sid]
        second = follow['shipment']['uid'] if follow and follow['shipment'] and follow['shipment']['supplierId'] == sid else None
        late_pct = s['late'] / s['delivered'] if s['delivered'] else 0.0
        out.append({
            'id': sid, 'name': names[sid], 'delivered': s['delivered'], 'late': s['late'],
            'early': s['early'], 'onTime': s['onTime'], 'latePct': late_pct,
            'dueOrders': s['dueOrders'], 'dueValue': round(value[sid], 2),
            'dueUnits': sum(items[sid].values()),
            'items': sorted(items[sid].items(), key=lambda kv: (-kv[1], kv[0])),
            'latePromised': s['latePromised'], 'blocking': sorted(blocking[sid]), 'carrying': carrying[sid], 'next': second,
            'call': (late_pct >= CALL_SHARE and s['dueOrders'] > 0) or bool(blocking[sid]) or bool(second),
        })
    return out


def supplier_totals(as_of):
    t = collections.Counter()
    for s in suppliers(as_of):
        for k in ('delivered', 'late', 'early', 'onTime', 'latePromised'):
            t[k] += s[k]
    return dict(t)


def deliveries_by_day(as_of, supplier_name):
    """{(arrival day 'YYYY-MM-DD', 'Late' | 'On time' | 'Early'): deliveries} of one supplier."""
    day = _date(as_of)
    names = {r['ID']: r['Name'] for r in rows('suppliers.csv')}
    out = collections.Counter()
    for r in rows('supplyShipments.csv'):
        arrived = _time(r['DeliveryDate'])
        if names.get(r['SupplierId']) != supplier_name or arrived is None or arrived.date() > day:
            continue
        requested = _time(r['RequestedDeliveryDate'])
        hours = (arrived - requested).total_seconds() / 3600 if requested else 0
        status = 'Late' if hours > LATE_HOURS else ('Early' if hours < -LATE_HOURS else 'On time')
        out[(arrived.date().isoformat(), status)] += 1
    return dict(out)


def due_by_product(as_of, supplier_id):
    """{part id: (units, value)} on the purchase orders of one supplier that are not Closed and are
    requested for delivery 1 to 7 days after the as-of date."""
    day = _date(as_of)
    first, last = day + datetime.timedelta(days=1), day + datetime.timedelta(days=DUE_DAYS)
    due = {po['ID'] for po in rows('purchaseOrders.csv')
           if po['SupplierId'] == supplier_id and po['Status'] != 'Closed'
           and first <= _day(po['RequestedDeliveryDate']) <= last}
    units, value = collections.Counter(), collections.Counter()
    for line in rows('purchaseOrderLines.csv'):
        if line['OrderId'] in due:
            units[line['ProductId']] += float(line['Quantity'])
            value[line['ProductId']] += float(line['Value'])
    return {p: (units[p], round(value[p], 2)) for p in units}


# ---------------------------------------------------------------- store orders that cannot be packed

def ship_day(as_of):
    """The next working day after the as-of date (Saturday and Sunday are skipped)."""
    day = _date(as_of) + datetime.timedelta(days=1)
    while day.weekday() >= 5:
        day += datetime.timedelta(days=1)
    return day


def late_shares(as_of):
    """{supplier id: share of its delivered shipments that arrived more than 8 h after the requested time}."""
    day = _date(as_of)
    count, late = collections.Counter(), collections.Counter()
    for r in rows('supplyShipments.csv'):
        arrived = _time(r['DeliveryDate'])
        if arrived is None or arrived.date() > day:
            continue
        count[r['SupplierId']] += 1
        requested = _time(r['RequestedDeliveryDate'])
        if requested and (arrived - requested).total_seconds() / 3600 > LATE_HOURS:
            late[r['SupplierId']] += 1
    return {r['ID']: (late[r['ID']] / count[r['ID']] if count[r['ID']] else 0.0) for r in rows('suppliers.csv')}


def _km(a, b):
    """Great-circle distance in km between two "latitude, longitude" texts."""
    (lat1, lon1), (lat2, lon2) = ([math.radians(float(x)) for x in p.split(',')] for p in (a, b))
    h = math.sin((lat2 - lat1) / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2
    return 2 * 6371.0088 * math.asin(math.sqrt(h))


def _allocate(orders, need, stock):
    """Ids of the orders that get all their parts, served in the given order; {id: parts it is short of}."""
    left = collections.Counter(stock)
    packed, short = set(), {}
    for o in orders:
        missing = sorted(c for c, n in need[o].items() if left[c] < n)
        if missing:
            short[o] = missing
            continue
        for c, n in need[o].items():
            left[c] -= n
        packed.add(o)
    return packed, short


def trucks(as_of, part, by):
    """The shipments on the way with a part: [{uid, supplierId, units, promised, eta, overdue, byShipDay, km,
    earliest}], overdue first, then by promised date, the nearer one first; byShipDay: promised by that day."""
    day = _date(as_of)
    warehouse = {r['ID']: r['Coordinates'] for r in rows('locations.csv')}
    on_the_way = {r['ID']: r for r in rows('supplyShipments.csv')
                  if not (_time(r['DeliveryDate']) and _time(r['DeliveryDate']).date() <= day)}
    carried = collections.Counter()
    for line in rows('supplyShipmentLines.csv'):
        if line['ShipmentId'] in on_the_way and line['ProductId'] == part:
            carried[line['ShipmentId']] += float(line['Quantity'])
    shipments = []
    for uid, units in carried.items():
        r = on_the_way[uid]
        promised, eta = _day(r['CommittedDeliveryDate']), _day(r['ETA'])
        here, there = r['LatestCoordinate'].strip(), warehouse.get(r['DestinationId'], '').strip()
        km = _km(here, there) if here and there else None
        drive = datetime.timedelta(days=int((km or 0) * ROAD_FACTOR / KM_PER_TRUCK_DAY))
        shipments.append({'uid': uid, 'supplierId': r['SupplierId'], 'units': units,
                          'promised': promised.isoformat() if promised else '',
                          'eta': eta.isoformat() if eta else '',
                          'overdue': bool(promised and promised < day),
                          'byShipDay': bool(promised and promised <= by),
                          'km': km, 'earliest': '' if km is None else (day + drive).isoformat()})
    return sorted(shipments, key=lambda s: (not s['overdue'], s['promised'], float('inf') if s['km'] is None else s['km'], s['uid']))


def packing(as_of):
    """Which store orders due by the ship day can be packed from usable stock, and which part stops
    the others: {shipDay, due, packable, blocked, packableValue, blockedValue, late, lateValue,
    latePackable, packableWithMissing, stores, parts: [{productId, usable, needed, missing, orders,
    value, shipments: [{uid, supplierId, units, promised, eta, overdue, byShipDay, km, earliest}],
    backup}], blockedOrders}."""
    day, ship = _date(as_of), ship_day(as_of)
    usable = collections.Counter()
    for r in rows('productInventory.csv'):
        if float(r['Quantity'] or 0) > 0 and r['ExpirationDate'].strip() and (_day(r['ExpirationDate']) - ship).days > SHIP_WINDOW_DAYS:
            usable[r['ProductId']] += float(r['Quantity'])
    recipe = collections.defaultdict(collections.Counter)
    for r in rows('BOM.csv'):
        if r['Is Alternate'].strip().upper() not in ('YES', 'TRUE', '1'):
            recipe[r['ProductId']][r['ItemId']] += float(r['Quantity'])
    shipped = collections.Counter()
    for r in rows('salesShipmentLines.csv'):
        shipped[r['OrderLineId']] += float(r['Quantity'])
    due = {o['ID']: o for o in rows('salesOrders.csv')
           if o['Status'] in ('Open', 'PartialShip') and _day(o['CommittedShipDate']) and _day(o['CommittedShipDate']) <= ship}
    need, value = collections.defaultdict(collections.Counter), collections.Counter()
    for line in rows('salesOrderLines.csv'):
        left = float(line['Quantity']) - shipped[line['ID']]
        if line['OrderId'] not in due or left <= 0:
            continue
        value[line['OrderId']] += float(line['Value']) / float(line['Quantity']) * left
        for part, n in (recipe[line['ProductId']] or {line['ProductId']: 1}).items():
            need[line['OrderId']][part] += n * left
    orders = sorted(need, key=lambda o: (_day(due[o]['CommittedShipDate']), _day(due[o]['RequestedDeliveryDate']) or datetime.date.min, o))
    packed, short = _allocate(orders, need, usable)
    late = [o for o in orders if _day(due[o]['CommittedShipDate']) < day]
    needed = collections.Counter()
    for o in orders:
        needed.update(need[o])
    blocking = sorted({c for parts in short.values() for c in parts})
    more = collections.Counter(usable)
    for c in blocking:
        more[c] += needed[c] - usable[c]
    shares, offers = late_shares(as_of), capacity()
    parts = []
    for c in blocking:
        shipments = trucks(as_of, c, ship)
        missing = needed[c] - usable[c]
        overdue = {s['supplierId'] for s in shipments if s['overdue']}
        best, in_time = None, True
        for limit in ((ship - day).days, BACKUP_LEAD_DAYS):
            for (supplier, part), offer in offers.items():
                if part != c or supplier in overdue or offer['lead'] > limit or shares[supplier] >= CALL_SHARE:
                    continue
                covers = min(offer['spare'], missing)
                key = ((-covers, shares[supplier], offer['lead'], offer['cost'], supplier) if in_time
                       else (offer['lead'], -covers, shares[supplier], offer['cost'], supplier))
                if best is None or key < best[0]:
                    best = (key, supplier, offer, covers)
            if best is not None:
                break
            in_time = False
        parts.append({
            'productId': c, 'usable': usable[c], 'needed': needed[c], 'missing': missing,
            'orders': sum(1 for p in short.values() if c in p),
            'value': round(sum(value[o] for o, p in short.items() if c in p), 2),
            'shipments': shipments,
            'backup': None if best is None else {'supplierId': best[1], 'covers': best[3], 'lead': best[2]['lead'],
                                                 'unitCost': best[2]['cost'], 'cost': round(best[3] * best[2]['cost'], 2),
                                                 'inTime': in_time,
                                                 'arrives': (day + datetime.timedelta(days=int(best[2]['lead']))).isoformat(),
                                                 'orderBy': (ship - datetime.timedelta(days=int(best[2]['lead']))).isoformat() if in_time else ''}})
    parts.sort(key=lambda p: (-p['value'], p['productId']))
    return {
        'shipDay': ship.isoformat(), 'due': len(orders), 'packable': len(packed), 'blocked': len(short),
        'packableValue': round(sum(value[o] for o in packed), 2), 'blockedValue': round(sum(value[o] for o in short), 2),
        'late': len(late), 'lateValue': round(sum(value[o] for o in late), 2), 'latePackable': sum(1 for o in late if o in packed),
        'packableWithMissing': len(_allocate(orders, need, more)[0]),
        'stores': len({due[o]['CustomerId'] for o in short}), 'parts': parts,
        'blockedOrders': [o for o in orders if o in short]}


def _ship_days(as_of, days):
    out = [ship_day(as_of)]
    while len(out) < days:
        out.append(ship_day(out[-1].isoformat()))
    return out


_open_orders = {}


def open_orders():
    """Every store order with something left to ship and a committed ship date, in the order they are
    served: [(id, ship by, {part: units it needs}, value still to ship)]. Read once."""
    if not _open_orders:
        shipped = collections.Counter()
        for r in rows('salesShipmentLines.csv'):
            shipped[r['OrderLineId']] += float(r['Quantity'])
        recipe = collections.defaultdict(collections.Counter)
        for r in rows('BOM.csv'):
            if r['Is Alternate'].strip().upper() not in ('YES', 'TRUE', '1'):
                recipe[r['ProductId']][r['ItemId']] += float(r['Quantity'])
        orders = {o['ID']: o for o in rows('salesOrders.csv') if o['Status'] in ('Open', 'PartialShip') and _day(o['CommittedShipDate'])}
        need, value = {}, collections.Counter()
        for line in rows('salesOrderLines.csv'):
            left = float(line['Quantity']) - shipped[line['ID']]
            if line['OrderId'] in orders and left > 0:
                value[line['OrderId']] += float(line['Value']) / float(line['Quantity']) * left
                wants = need.setdefault(line['OrderId'], collections.Counter())
                for part, n in (recipe[line['ProductId']] or {line['ProductId']: 1}).items():
                    wants[part] += n * left
        served = sorted(need, key=lambda o: (_day(orders[o]['CommittedShipDate']), _day(orders[o]['RequestedDeliveryDate']) or datetime.date.min, o))
        _open_orders['list'] = [(o, _day(orders[o]['CommittedShipDate']), need[o], value[o]) for o in served]
        _open_orders['lots'] = [(r['ProductId'], float(r['Quantity']), _day(r['ExpirationDate'])) for r in rows('productInventory.csv')
                                if float(r['Quantity'] or 0) > 0 and r['ExpirationDate'].strip()]
    return _open_orders['list']


def _waiting(ship, more=None):
    """The orders due by a ship day that cannot be packed, with more units of some parts ({part: units}):
    [(id, parts it is short of)] in the order they are served."""
    orders = [o for o in open_orders() if o[1] <= ship]
    stock = collections.Counter(more or {})
    for p, quantity, expires in _open_orders['lots']:
        if (expires - ship).days > SHIP_WINDOW_DAYS:
            stock[p] += quantity
    out = []
    for o, _, wants, _ in orders:
        short = [p for p, n in wants.items() if stock[p] < n]
        if short:
            out.append((o, short))
        else:
            stock.subtract(wants)
    return out


def what_if(as_of, packs=0, shipment=None, part=None, days=5):
    """What ships with so many more units of a missing part (or with what a shipment carries of it), per
    ship day: {part, packs, days: [{shipDay, due, blocked, blockedValue, missing, packs, ships, shipsValue,
    displaced, displacedValue, stillBlocked, stillBlockedValue, stillMissing}]}; ships and displaced are
    order ids in the order they are served, stillMissing is [(part, units)] for the orders that wait with
    the units. The part: the one whose waiting orders are worth the most. nextShortage: the first day on which
    orders wait although the units are here, {shipDay, orders, productId, missing, shipment, others}, None when the
    units are too few for the first day; the shipment is the truck with that part, if it is another one, that is
    overdue or promised by then and can be here by then; others are the other trucks with it that are overdue or
    promised by then; stillBlockedWithNext is what waits when the shipment arrives too."""
    worth = {o: value for o, _, _, value in open_orders()}
    ship_days = _ship_days(as_of, days)

    def stopping(waiting):
        """The parts that stop these orders, the one that stops the most money first."""
        stops = collections.Counter()
        for o, short in waiting:
            for p in short:
                stops[p] += worth[o]
        return sorted(stops, key=lambda p: (-stops[p], p))
    part = part or stopping(_waiting(ship_days[0]))[0]
    truck = None
    if shipment:
        truck = next(s for p in packing(as_of)['parts'] if p['productId'] == part for s in p['shipments'] if s['uid'] == shipment)
        packs = truck['units']
    out = []
    for ship in ship_days:
        units = 0 if truck and truck['earliest'] > ship.isoformat() else packs
        waiting = _waiting(ship, {part: units})
        before, after = [o for o, _ in _waiting(ship)], [o for o, _ in waiting]
        ships, displaced = [o for o in before if o not in after], [o for o in after if o not in before]
        due = [o for o in open_orders() if o[1] <= ship]

        def short_of(p):
            """What all orders due need of a part, minus the lots of today that can still ship."""
            return (sum(wants[p] for _, _, wants, _ in due)
                    - sum(q for lot, q, expires in _open_orders['lots'] if lot == p and (expires - ship).days > SHIP_WINDOW_DAYS))
        row = {'shipDay': ship.isoformat(), 'due': len(due), 'blocked': len(before), 'packs': units, 'missing': max(0, short_of(part)),
               'ships': ships, 'displaced': displaced, 'stillBlocked': len(after),
               'stillMissing': [(p, short_of(p) - (units if p == part else 0)) for p in stopping(waiting)]}
        for name, orders in (('blockedValue', before), ('shipsValue', ships), ('displacedValue', displaced), ('stillBlockedValue', after)):
            row[name] = round(sum(worth[o] for o in orders), 2)
        out.append(row)
    follow, second = None, None
    short = next((row for row in out if row['stillBlocked']), None) if out[0]['packs'] else None
    if short and (short is not out[0] or short['stillMissing'][0][0] != part):
        p, missing = short['stillMissing'][0]
        others = None
        if p != part:
            coming = [t for t in trucks(as_of, p, datetime.date.fromisoformat(short['shipDay'])) if t['overdue'] or t['byShipDay']]
            second = next((t for t in coming if t['earliest'] <= short['shipDay']), None)
            others = [t for t in coming if t is not second]
        follow = {'shipDay': short['shipDay'], 'orders': short['stillBlocked'], 'productId': p, 'missing': missing, 'shipment': second, 'others': others}
    for row, ship in zip(out, ship_days):
        row['stillBlockedWithNext'] = None if not second else len(_waiting(
            ship, {part: row['packs'], p: second['units'] if second['earliest'] <= row['shipDay'] else 0}))
    return {'part': part, 'packs': packs, 'days': out, 'nextShortage': follow}


def waiting_with(as_of, more, earliest='', days=5):
    """How many orders wait on each ship day with more units of some parts ({part: units}); those of the last part only
    from the day on which its truck can be here."""
    last = list(more)[-1]
    return [len(_waiting(ship, {p: n if p != last or earliest <= ship.isoformat() else 0 for p, n in more.items()})) for ship in _ship_days(as_of, days)]


def next_shortage(as_of):
    """What runs short next once there is enough of today's missing part (what_if's nextShortage), or None."""
    return what_if(as_of, 999999)['nextShortage'] if _waiting(ship_day(as_of)) else None


def on_time_by(as_of, truck, day):
    """How often such a truck is here by a day, by its supplier's own record: the share of the supplier's deliveries so
    far that arrived no later after the promised day than there are days between this truck's promised day and that one."""
    slack = (datetime.date.fromisoformat(day) - datetime.date.fromisoformat(truck['promised'])).days
    late = [(_day(r['DeliveryDate']) - _day(r['CommittedDeliveryDate'])).days for r in rows('supplyShipments.csv')
            if r['SupplierId'] == truck['supplierId'] and _day(r['CommittedDeliveryDate']) and _day(r['DeliveryDate']) and _day(r['DeliveryDate']) <= _date(as_of)]
    return sum(1 for days in late if days <= slack) / len(late)


# ---------------------------------------------------------------- the application's own dataset

def capacity():
    """Spare weekly capacity of the suppliers, made up (data/capacity/productionCapacity.csv):
    {(supplier id, part id): {uid, spare, lead, cost}}. A record's facility is the supplier's site."""
    site = {r['PrimaryLocation']: r['ID'] for r in rows('suppliers.csv')}
    out = {}
    with open(CAPACITY, encoding='utf-8', newline='') as f:
        for r in csv.DictReader(f):
            out[(site[r['facilityId']], r['productId'])] = {
                'uid': r['uid'], 'spare': float(r['bandwidth']), 'lead': float(r['leadTime']),
                'cost': float(r['unitCost'])}
    return out


def backups(as_of):
    """For every part due from a supplier in the next 7 days, the supplier to call if it cannot
    confirm: another supplier with spare capacity for the part, a lead time of 7 days or less and
    fewer than 20 % of its own deliveries late; the one that covers most of the units due, then the
    one late least often, then the shortest lead time, the lowest price, the lowest id.
    {(supplier id, part id): {supplierId, covers, spare, lead, cost} or None}."""
    data = suppliers(as_of)
    share = {s['id']: s['latePct'] for s in data}
    offers = capacity()
    out = {}
    for s in data:
        for part, units in s['items']:
            best = None
            for (other, p), offer in offers.items():
                if p != part or other == s['id'] or offer['lead'] > BACKUP_LEAD_DAYS or share[other] >= CALL_SHARE:
                    continue
                covers = min(offer['spare'], units)
                key = (-covers, share[other], offer['lead'], offer['cost'], other)
                if best is None or key < best[0]:
                    best = (key, other, offer, covers)
            out[(s['id'], part)] = None if best is None else {
                'supplierId': best[1], 'covers': best[3], 'spare': best[2]['spare'],
                'lead': best[2]['lead'], 'cost': best[2]['cost']}
    return out


# ---------------------------------------------------------------- tile 2 and the stock line

def expiry(as_of, window=SHIP_WINDOW_DAYS):
    """Lots and units by expiry status on a given date, in calendar days:
    Expired = 0 days left or fewer, TooSoonToShip = 1..window, OkToShip = more."""
    day = _date(as_of)
    lots = {'Expired': 0, 'TooSoonToShip': 0, 'OkToShip': 0, 'NoExpiryDate': 0}
    units = dict(lots)
    for r in rows('productInventory.csv'):
        quantity = float(r['Quantity'] or 0)
        if quantity <= 0:
            continue
        text = r['ExpirationDate'].strip()
        if not text:
            status = 'NoExpiryDate'
        else:
            left = (_day(text) - day).days
            status = 'Expired' if left <= 0 else ('TooSoonToShip' if left <= window else 'OkToShip')
        lots[status] += 1
        units[status] += quantity
    return lots, units


def stock_bands(as_of):
    """Bands expired / window (1-21) / shipFirst (22-28) / later (29+): lots, units, value at unit cost."""
    day = _date(as_of)
    cost = unit_costs()
    info = products()
    bands = {b: {'lots': 0, 'units': 0.0, 'value': 0.0} for b in ('expired', 'window', 'shipFirst', 'later')}
    sensitive = {'units': 0.0, 'value': 0.0, 'lots': 0}
    for r in rows('productInventory.csv'):
        q = float(r['Quantity'] or 0)
        if q <= 0 or not r['ExpirationDate'].strip():
            continue
        left = (_day(r['ExpirationDate']) - day).days
        band = ('expired' if left <= 0 else 'window' if left <= SHIP_WINDOW_DAYS
                else 'shipFirst' if left <= SHIP_WINDOW_DAYS + SHIP_FIRST_DAYS else 'later')
        b = bands[band]
        b['lots'] += 1
        b['units'] += q
        b['value'] += q * cost.get(r['ProductId'], 0)
        if left > SHIP_WINDOW_DAYS and info[r['ProductId']]['Category'] in SENSITIVE:
            sensitive['units'] += q
            sensitive['value'] += q * cost.get(r['ProductId'], 0)
            sensitive['lots'] += 1
    for b in bands.values():
        b['value'] = round(b['value'], 2)
    sensitive['value'] = round(sensitive['value'], 2)
    return bands, sensitive


def ship_today(as_of):
    """Lots that can ship today but not on the next ship day: 22 to 28 days left today, 21 or fewer
    on the ship day. {lots, units, value at unit cost, names}."""
    day, ship = _date(as_of), ship_day(as_of)
    cost, info = unit_costs(), products()
    out = {'lots': 0, 'units': 0.0, 'value': 0.0, 'names': []}
    for r in sorted(rows('productInventory.csv'), key=lambda r: (r['ExpirationDate'], r['id'])):
        if float(r['Quantity'] or 0) <= 0 or not r['ExpirationDate'].strip():
            continue
        expires = _day(r['ExpirationDate'])
        if SHIP_WINDOW_DAYS < (expires - day).days <= SHIP_WINDOW_DAYS + SHIP_FIRST_DAYS and (expires - ship).days <= SHIP_WINDOW_DAYS:
            out['lots'] += 1
            out['units'] += float(r['Quantity'])
            out['value'] += float(r['Quantity']) * cost.get(r['ProductId'], 0)
            out['names'].append(info[r['ProductId']]['Name'])
    out['value'] = round(out['value'], 2)
    return out


def ship_first(as_of):
    """The lots with 22 to 28 days left, the one that expires first first: [{name, units, lastDay}]. The
    last day is found by walking through the week ahead."""
    day, info = _date(as_of), products()
    out = []
    for r in sorted(rows('productInventory.csv'), key=lambda r: (r['ExpirationDate'], r['id'])):
        if float(r['Quantity'] or 0) <= 0 or not r['ExpirationDate'].strip():
            continue
        expires, last = _day(r['ExpirationDate']), day
        if not SHIP_WINDOW_DAYS < (expires - day).days <= SHIP_WINDOW_DAYS + SHIP_FIRST_DAYS:
            continue
        for ahead in range(1, SHIP_FIRST_DAYS + 1):
            later = day + datetime.timedelta(days=ahead)
            if later.weekday() < 5 and (expires - later).days > SHIP_WINDOW_DAYS:
                last = later
        out.append({'name': info[r['ProductId']]['Name'], 'units': float(r['Quantity']), 'lastDay': last.isoformat()})
    return out


def next_lot(item, as_of, window=SHIP_WINDOW_DAYS):
    """The in-stock lot of an item that expires next among lots with more than `window` days left."""
    day = _date(as_of)
    best = None
    for r in rows('productInventory.csv'):
        if r['ProductId'] != item or float(r['Quantity'] or 0) <= 0 or not r['ExpirationDate'].strip():
            continue
        if (_day(r['ExpirationDate']) - day).days <= window:
            continue
        key = (_time(r['ExpirationDate']), r['id'])
        if best is None or key < best[0]:
            best = (key, r)
    return best[1]['id'] if best else None


# ---------------------------------------------------------------- tile 3 and the store-order line

def late_store_orders(as_of):
    """Store orders past their committed delivery date: count, value, carriers of those in transit."""
    day = _date(as_of)
    carriers = {r['ID']: r['Name'] for r in rows('carriers.csv')}
    shipments = {r['ID']: r for r in rows('salesShipments.csv')}
    by_order = collections.defaultdict(set)
    for line in rows('salesShipmentLines.csv'):
        by_order[line['OrderId']].add(line['ShipmentId'])
    out = {'orders': 0, 'value': 0.0, 'notShipped': 0, 'notShippedValue': 0.0,
           'inTransit': 0, 'etaPassed': 0, 'byCarrier': collections.Counter(), 'byCarrierValue': collections.defaultdict(float)}
    for o in rows('salesOrders.csv'):
        committed = _day(o['CommittedDeliveryDate'])
        if o['Status'] == 'Closed' or committed is None or committed >= day:
            continue
        out['orders'] += 1
        out['value'] += float(o['OrderValue'])
        open_shipments = [shipments[s] for s in sorted(by_order.get(o['ID'], ()))
                          if not (_time(shipments[s]['DeliveryDate']) and _time(shipments[s]['DeliveryDate']).date() <= day)]
        if not by_order.get(o['ID']):
            out['notShipped'] += 1
            out['notShippedValue'] += float(o['OrderValue'])
        elif open_shipments:
            out['inTransit'] += 1
            eta = _day(open_shipments[0]['ETA'])
            if eta and eta < day:
                out['etaPassed'] += 1
            name = carriers.get(open_shipments[0]['CarrierID'], open_shipments[0]['CarrierID'])
            out['byCarrier'][name] += 1
            out['byCarrierValue'][name] += float(o['OrderValue'])
    out['value'] = round(out['value'], 2)
    out['notShippedValue'] = round(out['notShippedValue'], 2)
    out['byCarrier'] = dict(out['byCarrier'])
    out['byCarrierValue'] = {k: round(v, 2) for k, v in out['byCarrierValue'].items()}
    return out


# ---------------------------------------------------------------- tile 4 and the plan line

def baskets(as_of):
    """Per basket: revenue to date, demand plan and booked units for the next 28 days."""
    day = _date(as_of)
    first, last = day + datetime.timedelta(days=1), day + datetime.timedelta(days=PLAN_DAYS)
    info = products()
    price = unit_prices()
    orders = {o['ID']: o for o in rows('salesOrders.csv')}
    revenue, booked = collections.defaultdict(float), collections.defaultdict(float)
    for line in rows('salesOrderLines.csv'):
        o = orders[line['OrderId']]
        if _day(o['PlacedDate']) <= day:
            revenue[line['ProductId']] += float(line['Value'])
        ship = _day(o['RequestShipDate'])
        if ship and first <= ship <= last:
            booked[line['ProductId']] += float(line['Quantity'])
    planned = collections.defaultdict(float)
    for p in rows('demandPlan.csv'):
        start = _day(p['StartDate'])
        length = int(float(p['PeriodLength']))
        end = start + datetime.timedelta(days=length - 1)
        overlap = (min(end, last) - max(start, first)).days + 1
        if overlap > 0:
            planned[p['Product']] += float(p['Quantity']) * overlap / length
    out = []
    for pid in sorted(info):
        if info[pid]['Type'] != 'Product':
            continue
        above = booked[pid] > planned[pid] + 1e-9
        out.append({
            'id': pid, 'name': info[pid]['Name'], 'price': round(price.get(pid, 0), 2),
            'revenue': round(revenue[pid], 2), 'planned': round(planned[pid], 2), 'booked': booked[pid],
            'above': above,
            'atRisk': round((booked[pid] - planned[pid]) * price.get(pid, 0), 2) if above else 0.0,
        })
    return out


# ---------------------------------------------------------------- tile 5 and the humidity line

def fixture_hours(as_of='2026-12-11'):
    """The recorded Open-Meteo values as the application replays them for an as-of date: the window
    starts at 23:00 UTC of that date (the evening at the warehouse), and for another as-of date than
    the recording's own the hours move by whole days. Returns the start and (UTC time, relative
    humidity) pairs."""
    with open(FIXTURE, encoding='utf-8') as f:
        data = json.load(f)
    hourly = data['response']['hourly']
    shift = _date(as_of) - _date(data['asOf'])
    start = as_of + ' 23:00:00'
    hours = [((datetime.datetime.strptime(t[:16], '%Y-%m-%dT%H:%M') + shift).strftime('%Y-%m-%d %H:%M:%S'), rh)
             for t, rh in zip(hourly['time'], hourly['relative_humidity_2m']) if rh is not None]
    return start, hours


def humidity_window(start, hours):
    """Hours at or above 85 % among the 72 hours from `start`, the highest value, and the start of the
    damp spell: the first run of 3 or more damp hours in a row (else the first damp hour)."""
    begin = datetime.datetime.strptime(start, '%Y-%m-%d %H:%M:%S')
    end = begin + datetime.timedelta(hours=WINDOW_HOURS)
    window = [(t, rh) for t, rh in hours if begin <= datetime.datetime.strptime(t, '%Y-%m-%d %H:%M:%S') < end]
    humid = [t for t, rh in window if rh >= HUMID_RH]
    spell, run = None, []
    for t, rh in window:
        run = run + [t] if rh >= HUMID_RH else []
        if len(run) == MIN_HUMID_HOURS and spell is None:
            spell = run[0]
    return {'hours': len(window), 'humidHours': len(humid), 'maxRH': max((rh for _, rh in window), default=None),
            'firstHumid': spell or (humid[0] if humid else None)}


# ---------------------------------------------------------------- the ranked list

def today(as_of, humid_hours=None):
    """Action lines (kind, subject, money) in the order of the page: what stops today's shipping first.
    1 store orders that wait for a part; 2 late store orders; 3 suppliers to call, those with an
    overdue shipment that store orders wait for first; 4 damp air; 5 stock; 6 demand plan. Inside a
    group the larger amount comes first."""
    lines = []
    for part in packing(as_of)['parts']:
        lines.append((1, 0, 'blocked', part['productId'], part['value']))
    late = late_store_orders(as_of)
    if late['orders']:
        lines.append((2, 0, 'orders', SITE, late['value']))
    for s in suppliers(as_of):
        if s['call']:
            lines.append((3, 0 if s['blocking'] else 1, 'supplier', s['id'], s['dueValue']))
    bands, sensitive = stock_bands(as_of)
    if humid_hours is not None and humid_hours >= MIN_HUMID_HOURS:
        lines.append((4, 0, 'humidity', SITE, sensitive['value']))
    clear = bands['expired']['value'] + bands['window']['value']
    if bands['expired']['units'] or bands['window']['units']:
        # the amount at stake today: the lots that must ship today; without such lots, what can no longer go to stores
        today_lots = ship_today(as_of)
        lines.append((5, 0, 'stock', SITE, today_lots['value'] if today_lots['lots'] else round(clear, 2)))
    for b in baskets(as_of):
        if b['above']:
            lines.append((6, 0, 'plan', b['id'], b['atRisk']))
    return [line[2:] for line in sorted(lines, key=lambda line: (line[0], line[1], -line[4], line[3]))]


if __name__ == '__main__':
    d = '2026-12-11'
    print(json.dumps({'suppliers': supplier_totals(d), 'bands': stock_bands(d), 'late': late_store_orders(d),
                      'baskets': baskets(d), 'packing': packing(d), 'today': today(d, humid_hours=10)}, indent=1, default=str))
    for s in suppliers(d):
        print(s['id'], s['name'], s['delivered'], s['late'], round(100 * s['latePct'], 2), s['dueOrders'],
              s['dueValue'], s['items'][:2], s['call'])
