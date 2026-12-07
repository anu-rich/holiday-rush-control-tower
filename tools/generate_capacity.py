"""Generate this application's own dataset: the spare weekly capacity that CrunchCo's suppliers have
confirmed for the holiday rush (data/capacity/productionCapacity.csv).

    python3 tools/generate_capacity.py              write the file (the contest dataset is downloaded
                                                     first if it is not in tests/py/.data/contest)
    python3 tools/generate_capacity.py --check      exit 1 if the committed file differs from a fresh run
    python3 tools/generate_capacity.py --contest DIR   read the contest CSV files from DIR

The contest dataset says who supplied what and when, but not what a supplier could still deliver when
another one is late. During a holiday rush a distribution center asks its suppliers for exactly that:
how many more units of each part they can ship in a week, how fast, and at what price. The answer
goes into Supply Chain Orchestrator's standard object ProductionCapacity (one record per supplier site
and part): facilityId is the supplier's site (a Location of the contest dataset), bandwidth the spare
units per week, leadTime the days from order to arrival at the distribution center, unitCost the price
per unit for the extra order.

The numbers are made up, like the contest data, by fixed rules from the contest data and a seeded
random generator, so every run gives the same file:
  - a supplier has spare capacity for a part with probability OFFER_SHARE;
  - the spare units per week are 15 to 50 percent of the units of that part the supplier was ordered
    per week in the contest data (purchase orders placed Nov 20 to Dec 11), rounded to tens;
  - the lead time is one day to pick and pack plus one truck day per 800 km of road, the road being
    1.2 times the great-circle distance between the supplier's site and the distribution center
    (coordinates from the contest's locations.csv);
  - the price is the part's purchase price in the contest data plus a rush premium of 3 to 12 percent.

Standard library only.
"""
import argparse
import collections
import csv
import datetime
import io
import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, 'data', 'capacity', 'productionCapacity.csv')
CACHE = os.path.join(ROOT, 'tests', 'py', '.data', 'contest')
SEED = 20261211
OFFER_SHARE = 0.65
SPARE_SHARE = (0.15, 0.50)
RUSH_PREMIUM = (0.03, 0.12)
ROAD_FACTOR = 1.2
KM_PER_TRUCK_DAY = 800
DC = 'LOC-WARE-001'
COLUMNS = ['uid', 'facilityId', 'productId', 'bandwidth', 'bandwidthUom', 'leadTime', 'leadTimeUom',
           'unitCost', 'costCurrency', 'status']


def read(folder, name):
    with open(os.path.join(folder, name), encoding='utf-8-sig', newline='') as f:
        return [r for r in csv.DictReader(f) if any((v or '').strip() for v in r.values())]


def coordinates(location):
    lat, lon = (float(x) for x in location['Coordinates'].split(','))
    return lat, lon


def km_between(a, b):
    """Great-circle distance in km (haversine, mean Earth radius 6,371 km)."""
    (lat1, lon1), (lat2, lon2) = a, b
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lon2 - lon1)
    h = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * 6371.0 * math.asin(math.sqrt(h))


def lead_days(km):
    return 1 + max(1, math.ceil(km * ROAD_FACTOR / KM_PER_TRUCK_DAY))


def generate(contest):
    """The rows of productionCapacity.csv, as lists of strings in COLUMNS order."""
    rng = random.Random(SEED)
    locations = {r['ID']: r for r in read(contest, 'locations.csv')}
    suppliers = sorted(read(contest, 'suppliers.csv'), key=lambda r: r['ID'])
    parts = sorted((r['ID'] for r in read(contest, 'products.csv') if r['Type'] == 'Part'))
    orders = {r['ID']: r for r in read(contest, 'purchaseOrders.csv')}
    placed = [datetime.date.fromisoformat(r['PlacedDate'][:10]) for r in orders.values()]
    weeks = ((max(placed) - min(placed)).days + 1) / 7.0
    units, value, quantity = collections.Counter(), collections.Counter(), collections.Counter()
    for line in read(contest, 'purchaseOrderLines.csv'):
        supplier = orders[line['OrderId']]['SupplierId']
        units[(supplier, line['ProductId'])] += float(line['Quantity'])
        value[line['ProductId']] += float(line['Value'])
        quantity[line['ProductId']] += float(line['Quantity'])
    dc = coordinates(locations[DC])
    rows = []
    for supplier in suppliers:
        site = supplier['PrimaryLocation']
        lead = lead_days(km_between(coordinates(locations[site]), dc))
        for part in parts:
            # three draws per supplier and part, whether or not it becomes a row, so that the
            # sequence (and the file) does not depend on earlier outcomes
            offered = rng.random() < OFFER_SHARE
            share = SPARE_SHARE[0] + (SPARE_SHARE[1] - SPARE_SHARE[0]) * rng.random()
            premium = RUSH_PREMIUM[0] + (RUSH_PREMIUM[1] - RUSH_PREMIUM[0]) * rng.random()
            spare = int(units[(supplier['ID'], part)] / weeks * share / 10 + 0.5) * 10
            if not offered or spare < 10:
                continue
            price = value[part] / quantity[part]
            rows.append([f"CAP-{supplier['ID']}-{part}", site, part, str(spare), 'units per week',
                         str(lead), 'days', f'{price * (1 + premium):.2f}', 'USD', 'Confirmed'])
    return rows


def as_csv(rows):
    buffer = io.StringIO()
    writer = csv.writer(buffer, lineterminator='\n')
    writer.writerow(COLUMNS)
    writer.writerows(rows)
    return buffer.getvalue()


def contest_folder(given):
    """The folder with the contest CSV files: --contest, or the test cache (downloaded if missing)."""
    if given:
        return given
    sys.path.insert(0, os.path.join(ROOT, 'python'))
    import hrct_fetch  # noqa: E402  (the application's own download helper, standard library only)
    hrct_fetch.fetch(os.path.join(ROOT, 'data', 'contest', 'dataset.json'), CACHE)
    return CACHE


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--contest', help='folder with the contest CSV files')
    parser.add_argument('--out', default=OUT, help='file to write (default: %(default)s)')
    parser.add_argument('--check', action='store_true', help='compare with the file instead of writing it')
    args = parser.parse_args(argv)
    text = as_csv(generate(contest_folder(args.contest)))
    if args.check:
        with open(args.out, encoding='utf-8', newline='') as f:
            same = f.read() == text
        print('up to date' if same else 'DIFFERS from a fresh run: ' + args.out)
        return 0 if same else 1
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, 'w', encoding='utf-8', newline='') as f:
        f.write(text)
    print('wrote', args.out, text.count('\n') - 1, 'rows')
    return 0


if __name__ == '__main__':
    sys.exit(main())
