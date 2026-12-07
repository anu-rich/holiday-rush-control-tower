"""Expected values computed straight from the contest CSV files, independently of the application.

The tests compare what the running application reports (through its REST API and SCO's) with
these numbers. Nothing here imports the application's code or reads its database: every rule is
written out again from its plain-language definition (see web/how.html).

Rules, for an as-of date D (calendar days, times compared as written in the files):
- A supply shipment is delivered when it has a DeliveryDate on or before D; it is late when it
  arrived more than 8 hours after its RequestedDeliveryDate, early when more than 8 hours before.
- A supplier gets a call when 20 % or more of its delivered shipments were late and it has purchase
  orders that are not Closed with a RequestedDeliveryDate from D+1 to D+7.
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
WINDOW_HOURS = 48
MIN_HUMID_HOURS = 3
SENSITIVE = ('Candy', 'Cookies', 'Snacks')
SITE = 'LOC-WARE-001'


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
    """Per supplier: delivered, late, early, onTime, latePct, dueOrders, dueValue, dueUnits, items, call."""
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
    out = []
    for sid in sorted(names):
        s = stats[sid]
        late_pct = s['late'] / s['delivered'] if s['delivered'] else 0.0
        out.append({
            'id': sid, 'name': names[sid], 'delivered': s['delivered'], 'late': s['late'],
            'early': s['early'], 'onTime': s['onTime'], 'latePct': late_pct,
            'dueOrders': s['dueOrders'], 'dueValue': round(value[sid], 2),
            'dueUnits': sum(items[sid].values()),
            'items': sorted(items[sid].items(), key=lambda kv: (-kv[1], kv[0])),
            'call': late_pct >= CALL_SHARE and s['dueOrders'] > 0,
        })
    return out


def supplier_totals(as_of):
    t = collections.Counter()
    for s in suppliers(as_of):
        for k in ('delivered', 'late', 'early', 'onTime'):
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


# ---------------------------------------------------------------- the application's own dataset

def capacity():
    """Spare weekly capacity confirmed by the suppliers (data/capacity/productionCapacity.csv):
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

def fixture_hours():
    """Hourly (UTC time, relative humidity) pairs of the recorded Open-Meteo forecast."""
    with open(FIXTURE, encoding='utf-8') as f:
        data = json.load(f)
    hourly = data['response']['hourly']
    start = data['recordedAt'][:13].replace('T', ' ') + ':00:00'
    hours = [(t.replace('T', ' ')[:16] + ':00', rh) for t, rh in zip(hourly['time'], hourly['relative_humidity_2m'])
             if rh is not None]
    return start, hours


def humidity_window(start, hours):
    """Hours at or above 85 % among the 48 hours from `start`, and the highest value."""
    begin = datetime.datetime.strptime(start, '%Y-%m-%d %H:%M:%S')
    end = begin + datetime.timedelta(hours=WINDOW_HOURS)
    window = [(t, rh) for t, rh in hours if begin <= datetime.datetime.strptime(t, '%Y-%m-%d %H:%M:%S') < end]
    humid = [t for t, rh in window if rh >= HUMID_RH]
    return {'hours': len(window), 'humidHours': len(humid), 'maxRH': max((rh for _, rh in window), default=None),
            'firstHumid': humid[0] if humid else None}


# ---------------------------------------------------------------- the ranked list

def today(as_of, humid_hours=None):
    """Action lines ranked by money at risk: (kind, subject, money)."""
    lines = []
    bands, sensitive = stock_bands(as_of)
    clear = bands['expired']['value'] + bands['window']['value']
    if bands['expired']['units'] or bands['window']['units']:
        lines.append(('stock', SITE, round(clear, 2)))
    for s in suppliers(as_of):
        if s['call']:
            lines.append(('supplier', s['id'], s['dueValue']))
    late = late_store_orders(as_of)
    if late['orders']:
        lines.append(('orders', SITE, late['value']))
    for b in baskets(as_of):
        if b['above']:
            lines.append(('plan', b['id'], b['atRisk']))
    if humid_hours is not None and humid_hours >= MIN_HUMID_HOURS:
        lines.append(('humidity', SITE, sensitive['value']))
    return sorted(lines, key=lambda line: -line[2])


if __name__ == '__main__':
    d = '2026-12-11'
    print(json.dumps({'suppliers': supplier_totals(d), 'bands': stock_bands(d), 'late': late_store_orders(d),
                      'baskets': baskets(d), 'today': today(d, humid_hours=10)}, indent=1, default=str))
    for s in suppliers(d):
        print(s['id'], s['name'], s['delivered'], s['late'], round(100 * s['latePct'], 2), s['dueOrders'],
              s['dueValue'], s['items'][:2], s['call'])
