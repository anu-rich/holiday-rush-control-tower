"""Tests against the running application, through the web server, as a client would use it.

    python3 -m unittest discover -s tests/py -v

Settings: BASE_URL (default http://localhost:52773), IRIS_USER (superuser), IRIS_PASSWORD (SYS).
Expected numbers come from tests/py/oracle.py, which reads the contest CSV files directly.
Test classes run in name order; the ones that change state (Z...) run last.
"""
import base64
import collections
import datetime
import json
import math
import os
import time
import unittest
import urllib.error
import urllib.parse
import urllib.request

import oracle

BASE = os.environ.get('BASE_URL', 'http://localhost:52773').rstrip('/')
USER = os.environ.get('IRIS_USER', 'superuser')
PASSWORD = os.environ.get('IRIS_PASSWORD', 'SYS')
APP = BASE + '/hrct'
API = APP + '/api/v1'
SCO = BASE + '/api/SC'
ASOF = '2026-12-11'


def call(method, url, body=None, auth=True):
    """Return (status, headers, parsed JSON or text)."""
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(url, data=data, method=method)
    if data is not None:
        request.add_header('Content-Type', 'application/json')
    if auth:
        token = base64.b64encode(f'{USER}:{PASSWORD}'.encode()).decode()
        request.add_header('Authorization', 'Basic ' + token)
    try:
        with urllib.request.urlopen(request, timeout=180) as response:
            status, headers, raw = response.status, response.headers, response.read()
    except urllib.error.HTTPError as error:
        status, headers, raw = error.code, error.headers, error.read()
    text = raw.decode('utf-8', 'replace')
    try:
        return status, headers, json.loads(text)
    except ValueError:
        return status, headers, text


def get(path):
    status, _, body = call('GET', API + path)
    assert status == 200, (path, status, body)
    return body


def kpi(name):
    status, _, body = call('GET', f'{SCO}/scbi/v1/kpi/values/{name}')
    assert status == 200, (name, status, body)
    return body['values'][0]


def sco_issues(trigger):
    query = urllib.parse.urlencode({'triggerObjectId': trigger, 'pageSize': 1000})
    status, _, body = call('GET', f'{SCO}/scdata/v1/issues?{query}')
    assert status == 200, (trigger, status, body)
    return body if isinstance(body, list) else []


def tile(tiles, name):
    return next(t for t in tiles['tiles'] if t['id'] == name)


def day_name(date):
    return datetime.date.fromisoformat(date).strftime('%A')


def order_by(as_of, backup):
    """The end of a sentence about a backup supplier that is in time: the last day to order from it."""
    return '; order today.' if backup['orderBy'] == as_of else '; order by %s.' % day_name(backup['orderBy'])


def check_last_days(test, as_of, line):
    """The stock line against the oracle's walk through the week ahead: the last day of every ship-first lot,
    and in the title the day by which all of them must be out."""
    lots = oracle.ship_first(as_of)
    test.assertEqual([(lot['name'], lot['units'], lot['lastDay']) for lot in line['facts']['shipFirstLots']],
                     [(lot['name'], lot['units'], lot['lastDay']) for lot in lots], as_of)
    waiting = [lot['lastDay'] for lot in lots if lot['lastDay'] != as_of]
    test.assertIn(' by %s; pull ' % day_name(max(waiting)), line['title'], as_of)


class ApplicationTest(unittest.TestCase):

    def test_health(self):
        body = get('/health')
        self.assertEqual(body['status'], 'ok')
        self.assertEqual(body['application'], 'holiday-rush-control-tower')
        self.assertEqual(body['namespace'], 'SC')
        self.assertTrue(body['startup']['ready'], body)
        self.assertTrue(body['dataset']['loaded'], body)
        self.assertTrue(body['ownDataset']['loaded'], body)
        self.assertTrue(body['ipm']['registered'], 'module not registered with IPM: the build fell back to a direct compile')

    def test_login_is_required_and_browsers_are_asked_for_it(self):
        for url in (API + '/health', API + '/today', APP + '/', APP + '/ui/index.html'):
            status, headers, _ = call('GET', url, auth=False)
            self.assertEqual(status, 401, url)
            self.assertIn('basic', (headers.get('WWW-Authenticate') or '').lower(), url)

    def test_wrong_password_is_refused(self):
        global PASSWORD
        saved, PASSWORD = PASSWORD, PASSWORD + '-wrong'
        try:
            status, _, _ = call('GET', API + '/health')
        finally:
            PASSWORD = saved
        self.assertEqual(status, 401)

    def test_page_and_its_files(self):
        status, headers, body = call('GET', APP + '/ui/')
        self.assertEqual(status, 200)
        self.assertIn('text/html', headers.get('Content-Type', ''))
        self.assertIn('<title>Holiday Rush Control Tower</title>', body)
        for name in ('app.js', 'style.css', 'how.html', 'favicon.svg'):
            status, _, _ = call('GET', APP + '/ui/' + name)
            self.assertEqual(status, 200, name)
        status, _, _ = call('GET', APP + '/ui/..%2Fkpi%2FHRCTSuppliersToCall.json')
        self.assertEqual(status, 404)

    def test_dataset_matches_the_csv_files(self):
        body = get('/dataset')
        expected = oracle.row_counts()
        self.assertEqual(sum(expected.values()), 30938)
        by_file = {t['file']: t for t in body['tables']}
        self.assertEqual(set(by_file), set(expected))
        for name, count in expected.items():
            self.assertEqual(by_file[name]['rows'], count, name)
        with open(oracle.MANIFEST, encoding='utf-8') as f:
            manifest = json.load(f)
        self.assertEqual(body['source']['commit'], manifest['commit'], 'downloaded from the pinned commit')
        self.assertEqual(body['source']['files'], 17)

    def test_own_dataset_is_in_sco(self):
        """The own dataset: every capacity record is in SCO's ProductionCapacity object, which SCO's Data API serves."""
        offers = oracle.capacity()
        own = get('/dataset')['ownDataset']
        self.assertTrue(own['loaded'], own)
        self.assertEqual([(t['file'], t['table'], t['rows']) for t in own['tables']],
                         [('productionCapacity.csv', 'ProductionCapacity', len(offers))])
        status, _, records = call('GET', SCO + '/scdata/v1/productioncapacities?pageSize=1000')
        self.assertEqual(status, 200, records)
        self.assertEqual(sorted(r['uid'] for r in records), sorted(o['uid'] for o in offers.values()))

    def test_default_as_of_date(self):
        body = get('/as-of')
        self.assertEqual(body['date'], ASOF)
        self.assertEqual(body['shipWindowDays'], 21)

    def test_expiry_summary_matches_oracle(self):
        for as_of in ('2026-12-11', '2026-12-01', '2027-01-10'):
            body = get('/inventory/expiry?asOf=' + as_of)
            lots, units = oracle.expiry(as_of)
            for key in ('Expired', 'TooSoonToShip', 'OkToShip'):
                self.assertEqual(body['lots'][key], lots[key], f'{as_of} {key} lots')
                self.assertAlmostEqual(body['units'][key], units[key], places=3, msg=f'{as_of} {key} units')

    def test_bad_input_is_rejected(self):
        status, _, _ = call('GET', API + '/inventory/expiry?asOf=2026-13-01')
        self.assertEqual(status, 400)
        status, _, _ = call('PUT', API + '/as-of', {'value': 'yesterday'})
        self.assertEqual(status, 400)
        status, _, _ = call('POST', API + '/actions/no-such-issue/close', {'note': 'x'})
        self.assertEqual(status, 404)
        status, _, _ = call('POST', API + '/weather/refresh?source=moon')
        self.assertEqual(status, 400)

    def test_sco_data_api_answers_with_the_documented_account(self):
        status, _, body = call('GET', SCO + '/scdata/v1/backend-version')
        self.assertEqual(status, 200, body)
        self.assertEqual(str(body).strip(), '1.7.3')

    def test_bi_portal_is_enabled(self):
        status, _, _ = call('GET', BASE + '/csp/sc/_DeepSee.UserPortal.Home.zen')
        self.assertEqual(status, 200)


class NextLotTest(unittest.TestCase):

    def test_every_part_matches_the_oracle(self):
        cases = [(f'PART{i:03d}', ASOF) for i in range(1, 17)] + [('PART013', '2027-01-10'), ('PART001', '2027-01-10')]
        for item, as_of in cases:
            expected = oracle.next_lot(item, as_of)
            status, _, body = call('GET', f'{API}/items/{item}/next-lot?asOf={as_of}')
            if expected is None:
                self.assertEqual(status, 404, (item, as_of, body))
                self.assertIsNone(body['lot'])
            else:
                self.assertEqual(status, 200, (item, as_of, body))
                self.assertEqual(body['lot']['uid'], expected, (item, as_of))
                self.assertGreater(body['lot']['daysLeft'], 21)

    def test_unknown_item(self):
        status, _, _ = call('GET', API + '/items/NO-SUCH-ITEM/next-lot')
        self.assertEqual(status, 404)


class TilesTest(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.tiles = get('/tiles')

    def test_five_tiles(self):
        self.assertEqual([t['id'] for t in self.tiles['tiles']], ['suppliers', 'stock', 'orders', 'baskets', 'humidity'])
        for t in self.tiles['tiles']:
            self.assertIn(t['status'], ('ok', 'watch', 'act'), t['id'])
            self.assertTrue(t['how'].startswith('how.html#'), t['id'])

    def test_suppliers(self):
        totals = oracle.supplier_totals(ASOF)
        figures = tile(self.tiles, 'suppliers')['figures']
        self.assertEqual(figures['delivered'], totals['delivered'])
        self.assertEqual(figures['late'], totals['late'])
        self.assertAlmostEqual(figures['onTimePct'], round(100 * (totals['delivered'] - totals['late']) / totals['delivered'], 2))
        self.assertEqual(figures['latePromised'], totals['latePromised'])
        kept = round(100 * (totals['delivered'] - totals['latePromised']) / totals['delivered'], 2)
        self.assertAlmostEqual(figures['promisedOnTimePct'], kept)
        self.assertAlmostEqual(tile(self.tiles, 'suppliers')['value'], kept, msg='the big number: deliveries that kept the promised date')
        self.assertEqual((kept, figures['onTimePct']), (59.63, 82.84))
        bars = {b['label']: b for b in tile(self.tiles, 'suppliers')['bars']}
        for s in oracle.suppliers(ASOF):
            self.assertAlmostEqual(bars[s['name']]['value'], 100 * s['latePct'], places=3, msg=s['name'])
            self.assertEqual(bars[s['name']]['flag'], s['latePct'] >= oracle.CALL_SHARE and s['dueOrders'] > 0, s['name'])

    def test_stock(self):
        bands, _ = oracle.stock_bands(ASOF)
        total = sum(b['units'] for b in bands.values())
        figures = tile(self.tiles, 'stock')['figures']
        self.assertEqual(figures['windowUnits'], bands['window']['units'])
        self.assertEqual(figures['expiredUnits'], bands['expired']['units'])
        self.assertEqual(figures['totalUnits'], total)
        self.assertAlmostEqual(figures['windowValue'], bands['window']['value'], places=2)
        self.assertAlmostEqual(figures['windowPct'], round(100 * bands['window']['units'] / total, 2))

    def test_orders(self):
        late = oracle.late_store_orders(ASOF)
        figures = tile(self.tiles, 'orders')['figures']
        self.assertEqual(figures['orders'], late['orders'])
        self.assertAlmostEqual(figures['value'], late['value'], places=2)
        self.assertEqual(figures['notShipped'], late['notShipped'])
        self.assertEqual(figures['etaPassed'], late['etaPassed'])
        packing = oracle.packing(ASOF)
        t = tile(self.tiles, 'orders')
        self.assertEqual(t['title'], 'Store orders due to ship by Monday')
        self.assertEqual(t['kpiLabel'], 'Parts that store orders wait for')
        self.assertIn('USD 1,975 of baskets still to ship wait', t['detail'])
        self.assertEqual(t['value'], packing['blocked'])
        self.assertEqual((figures['due'], figures['packable'], figures['blocked']), (packing['due'], packing['packable'], packing['blocked']))
        self.assertAlmostEqual(figures['blockedValue'], packing['blockedValue'], places=2)
        self.assertEqual(figures['missingUnits'], sum(part['missing'] for part in packing['parts']))
        self.assertEqual({b['label']: b['value'] for b in t['bars']},
                         {'Can be packed': packing['packable'], 'Waiting for a part': packing['blocked']})

    def test_baskets(self):
        expected = {b['name']: b for b in oracle.baskets(ASOF)}
        t = tile(self.tiles, 'baskets')
        self.assertAlmostEqual(t['figures']['revenue'], round(sum(b['revenue'] for b in expected.values()), 2), places=2)
        self.assertEqual(t['figures']['bookedUnits'], sum(b['booked'] for b in expected.values()))
        for bar in t['bars']:
            self.assertAlmostEqual(bar['value'], expected[bar['label']]['revenue'], places=2, msg=bar['label'])
            self.assertEqual(bar['flag'], expected[bar['label']]['above'], bar['label'])

    def test_humidity_tile_agrees_with_its_own_series(self):
        t = tile(self.tiles, 'humidity')
        series = t.get('series') or []
        self.assertEqual(len(series), 72, t)
        self.assertEqual(t['value'], sum(1 for p in series if p['value'] >= 85))


class KpiTest(unittest.TestCase):
    """SCO's Business KPIs (read through SCO's own Analytics API) against the oracle."""

    def test_supplier_late_pct_on_the_built_in_cube(self):
        totals = oracle.supplier_totals(ASOF)
        value = kpi('HRCTSupplierLatePct')
        self.assertEqual(value['details']['rawValue'], totals['late'])
        self.assertEqual(value['details']['baseValue'], totals['delivered'])
        self.assertEqual(value['value'], math.ceil(100 * totals['late'] / totals['delivered']), 'SCO rounds percentages up')

    def test_supplier_late_pct_against_the_promised_date(self):
        totals = oracle.supplier_totals(ASOF)
        value = kpi('HRCTSupplierLatePromisedPct')
        self.assertEqual(value['details']['rawValue'], totals['latePromised'])
        self.assertEqual(value['details']['baseValue'], totals['delivered'])
        self.assertEqual(value['value'], math.ceil(100 * totals['latePromised'] / totals['delivered']), 'SCO rounds percentages up')

    def test_expiring_units_pct(self):
        bands, _ = oracle.stock_bands(ASOF)
        total = sum(b['units'] for b in bands.values())
        value = kpi('HRCTExpiringUnitsPct')
        self.assertEqual(value['details']['rawValue'], bands['window']['units'])
        self.assertEqual(value['details']['baseValue'], total)

    def test_counts(self):
        self.assertEqual(kpi('HRCTLateStoreOrders')['value'], oracle.late_store_orders(ASOF)['orders'])
        self.assertAlmostEqual(kpi('HRCTBasketRevenue')['value'], sum(b['revenue'] for b in oracle.baskets(ASOF)), delta=1)
        self.assertEqual(kpi('HRCTSuppliersToCall')['value'], sum(1 for s in oracle.suppliers(ASOF) if s['call']))
        self.assertEqual(kpi('HRCTBasketsAbovePlan')['value'], sum(1 for b in oracle.baskets(ASOF) if b['above']))
        self.assertEqual(kpi('HRCTPartsBlocking')['value'], len(oracle.packing(ASOF)['parts']))

    def test_kpis_endpoint_lists_all_eleven(self):
        body = get('/kpis')
        names = {k['name'] for k in body['kpis']}
        self.assertEqual(len(names), 11, names)
        for k in body['kpis']:
            self.assertEqual(k['httpStatus'], 200, k)


class PackingTest(unittest.TestCase):
    """GET /packing: which store orders can be packed and which part stops the others, against the oracle."""

    def check(self, as_of, body):
        want = oracle.packing(as_of)
        self.assertEqual(body['shipDay'], want['shipDay'], as_of)
        for key in ('due', 'packable', 'blocked', 'packableWithMissing', 'stores'):
            self.assertEqual(body[key], want[key], (as_of, key))
        for key in ('packableValue', 'blockedValue'):
            self.assertAlmostEqual(body[key], want[key], places=2, msg=(as_of, key))
        self.assertEqual((body['late']['orders'], body['late']['packable']), (want['late'], want['latePackable']), as_of)
        self.assertAlmostEqual(body['late']['value'], want['lateValue'], places=2, msg=as_of)
        self.assertEqual([o['orderId'] for o in body['blockedOrders']], want['blockedOrders'], (as_of, 'the orders that wait, in the order they are served'))
        self.assertEqual([part['productId'] for part in body['parts']], [part['productId'] for part in want['parts']], as_of)
        for got, part in zip(body['parts'], want['parts']):
            where = (as_of, part['productId'])
            self.assertEqual((got['usable'], got['needed'], got['missing'], got['orders']),
                             (part['usable'], part['needed'], part['missing'], part['orders']), where)
            self.assertAlmostEqual(got['value'], part['value'], places=2, msg=where)
            self.assertEqual([(s['uid'], s['supplierId'], s['units'], s['promised'], s['eta'], s['overdue'], s['byShipDay'], s['earliest']) for s in got['shipments']],
                             [(s['uid'], s['supplierId'], s['units'], s['promised'], s['eta'], s['overdue'], s['byShipDay'], s['earliest']) for s in part['shipments']], where)
            for mine, theirs in zip(got['shipments'], part['shipments']):
                self.assertEqual(mine['km'], None if theirs['km'] is None else int(theirs['km'] + 0.5), (where, mine['uid']))
            if part['backup'] is None:
                self.assertIsNone(got['backup'], where)
            else:
                self.assertEqual((got['backup']['supplierId'], got['backup']['covers'], got['backup']['leadTimeDays'], got['backup']['inTime'], got['backup']['arrives']),
                                 (part['backup']['supplierId'], part['backup']['covers'], part['backup']['lead'], part['backup']['inTime'], part['backup']['arrives']), where)
                self.assertAlmostEqual(got['backup']['cost'], part['backup']['cost'], places=2, msg=where)
                last_day = part['backup']['orderBy']
                self.assertEqual((got['backup']['orderBy'], got['backup']['orderByName']), (last_day, day_name(last_day) if last_day else ''), (where, 'the last day to order'))

    def test_the_snapshot_day(self):
        body = get('/packing')
        self.check(ASOF, body)
        # the figures of the page's first sentence, written out
        self.assertEqual((body['due'], body['packable'], body['blocked'], body['packableWithMissing']), (140, 117, 23, 140))
        self.assertEqual((body['blockedValue'], body['late']['orders'], body['late']['packable']), (1974.58, 82, 82))
        part = body['parts'][0]
        self.assertEqual((part['productId'], part['usable'], part['needed'], part['missing']), ('PART001', 70, 120, 50))
        first = part['shipments'][0]
        self.assertEqual((first['short'], first['supplierName'], first['units'], first['promised'], first['daysOverdue'], first['km'], first['miles']),
                         ('d9882c88', 'Cocoa Ridge Chocolatiers', 440, '2026-12-09', 2, 55, 34))
        self.assertEqual((part['backup']['name'], part['backup']['covers'], part['backup']['leadTimeDays'], part['backup']['cost']),
                         ('North Pole Confections', 50, 2, 132))

    def test_other_days(self):
        for as_of in ('2026-12-09', '2026-12-10', '2026-12-12', '2026-12-14', '2026-12-18', '2026-12-20', '2026-12-25'):
            self.check(as_of, get('/packing?asOf=' + as_of))

    def test_a_monday_when_nobody_is_in_time(self):
        """On Monday, Dec 14 the ship day is Tuesday and the shortest lead time is 2 days: the answer names
        the earliest supplier and says that it is too late for that day."""
        body = get('/packing?asOf=2026-12-14')
        self.assertEqual((body['shipDayName'], body['due'], body['blocked']), ('Tuesday', 151, 28))
        part = body['parts'][0]
        self.assertEqual((part['productId'], part['missing']), ('PART001', 62))
        backup = part['backup']
        self.assertEqual((backup['name'], backup['covers'], backup['inTime'], backup['arrives'], backup['arrivesName'], backup['cost'], backup['orderBy']),
                         ('North Pole Confections', 62, False, '2026-12-16', 'Wednesday', 163.68, ''))

    def test_bad_date(self):
        status, _, _ = call('GET', API + '/packing?asOf=2026-13-01')
        self.assertEqual(status, 400)


class WhatIfTest(unittest.TestCase):
    """GET /what-if: which waiting orders ship if more units of the missing part arrive, for the next five ship
    days, against the oracle, which allocates the raw files again."""

    def check(self, as_of, query, want):
        start = time.time()
        got = get('/what-if?asOf=%s&%s' % (as_of, query))
        self.seconds.append(time.time() - start)
        where = (as_of, query)
        self.assertEqual((got['asOf'], got['productId'], got['packs']), (as_of, want['part'], want['packs']), where)
        self.assertEqual(len(got['days']), 5, where)
        for day, row in zip(got['days'], want['days']):
            for name in ('shipDay', 'due', 'blocked', 'missing', 'packs', 'stillBlocked'):
                self.assertEqual(day[name], row[name], (where, row['shipDay'], name))
            for name in ('blockedValue', 'shipsValue', 'displacedValue', 'stillBlockedValue'):
                self.assertAlmostEqual(day[name], row[name], places=2, msg=(where, row['shipDay'], name))
            for name in ('ships', 'displaced'):
                self.assertEqual([o['orderId'] for o in day[name]], row[name], (where, row['shipDay'], name, 'in the order they are served'))
            self.assertEqual([(p['productId'], p['missing']) for p in day['stillMissing']], row['stillMissing'], (where, row['shipDay']))
            self.assertEqual(day['blocked'] - len(day['ships']) + len(day['displaced']), day['stillBlocked'], where)
            self.assertEqual(day['stillBlockedWithNext'], row['stillBlockedWithNext'], (where, row['shipDay'], 'with the truck of the next shortage'))
        follow, next_shortage = got['nextShortage'], want['nextShortage']
        self.assertEqual(follow is None, next_shortage is None, where)
        if follow:
            for name in ('shipDay', 'orders', 'productId', 'missing'):
                self.assertEqual(follow[name], next_shortage[name], (where, name))
            self.assertEqual(follow['shipment'] is None, next_shortage['shipment'] is None, where)
            if follow['shipment']:
                for name in ('uid', 'supplierId', 'units', 'promised', 'eta', 'overdue', 'earliest'):
                    self.assertEqual(follow['shipment'][name], next_shortage['shipment'][name], (where, name))
                self.seen.add(as_of)
            others, want_others = follow['others'], next_shortage['others']
            self.assertEqual(others is None, want_others is None, where)
            if others:
                self.assertEqual((others['shipments'], others['units'], [o['short'] for o in others['overdue']]),
                                 (len(want_others), sum(o['units'] for o in want_others), [o['uid'][:8] for o in want_others if o['overdue']]), (where, 'the other shipments with the part'))
        return got

    def setUp(self):
        self.seconds, self.seen = [], set()

    def tearDown(self):
        if self.seconds:
            print('\n%d answers of /what-if: %.3f s on average, the slowest %.3f s' % (len(self.seconds), sum(self.seconds) / len(self.seconds), max(self.seconds)))
            self.assertLess(sum(self.seconds) / len(self.seconds), 0.5, 'a field that answers while you type')

    def test_none_one_some_all_packs_on_seven_dates(self):
        for as_of in ('2026-12-10', ASOF, '2026-12-14', '2026-12-16', '2026-12-18', '2026-12-21', '2026-12-25'):
            missing = int(oracle.what_if(as_of)['days'][0]['missing'])
            for packs in sorted({0, 1, missing // 2, missing - 1, missing, missing + 1, 440}):
                self.check(as_of, 'packs=%d' % packs, oracle.what_if(as_of, packs))
        self.assertEqual(self.seen, {'2026-12-10', ASOF, '2026-12-14', '2026-12-16', '2026-12-18', '2026-12-21', '2026-12-25'},
                         'the dates on which another part runs short next and a truck brings it')

    def test_two_calls(self):
        """With the truck of the first sentence and the one of the next shortage no order waits on any of the
        five ship days; the link of the second call leads to a call sheet that knows the truck."""
        first = oracle.packing(ASOF)['parts'][0]['shipments'][0]
        want = oracle.what_if(ASOF, shipment=first['uid'])
        got = self.check(ASOF, 'shipment=' + first['uid'], want)
        self.assertEqual([day['stillBlocked'] for day in got['days']], [0, 0, 0, 6, 12])
        self.assertEqual([day['stillBlockedWithNext'] for day in got['days']], [0, 0, 0, 0, 0])
        follow = got['nextShortage']
        self.assertEqual(follow['sentence'], 'The overdue truck from North Pole Confections with 310 is 3 km away: call them to make sure. '
                         '8 more shipments with 1,520 are promised by Thursday.')
        # the call is a safeguard: any one of the other eight alone leaves no order waiting either
        others = want['nextShortage']['others']
        self.assertEqual((len(others), sum(o['units'] for o in others)), (8, 1520))
        for truck in others:
            alone = oracle.waiting_with(ASOF, {want['part']: 440, want['nextShortage']['productId']: truck['units']}, truck['earliest'])
            self.assertEqual(alone, [0, 0, 0, 0, 0], truck['uid'])
        sheet = get('/suppliers/' + follow['shipment']['supplierId'])
        self.assertEqual((sheet['supplier']['nextShortage']['shipment']['uid'], sheet['decision']['headline']),
                         (follow['shipment']['uid'], 'Call North Pole Confections today'))
        # on Wednesday, Dec 16 the second part stops orders on the next ship day itself
        answer = get('/what-if?packs=440&asOf=2026-12-16')
        self.assertEqual((answer['days'][0]['sentence'], answer['next'], answer['nextShortage']['shipDay'], answer['nextShortage']['shipment']['uid'][:8]),
                         ('39 of the 45 waiting orders ship by Thursday, USD 3,499; 6 wait for 15 Gingerbread Cookies (10 ct).', '', '2026-12-17', 'c7ebaac4'))
        # whatever arrives first, a truck named for the next shortage has its supplier called: on the sheet as the truck of
        # the next shortage, or, when orders wait for that part today already (Dec 22), as the overdue truck that holds them up
        for as_of in ('2026-12-10', ASOF, '2026-12-16', '2026-12-22'):
            sheets = {s: get('/suppliers/%s?asOf=%s' % (s, as_of)) for s in ('SUP-0001', 'SUP-0002', 'SUP-0003', 'SUP-0004', 'SUP-0005', 'SUP-0006')}
            self.assertEqual({s: sheet['decision']['call'] for s, sheet in sheets.items()}, {s['id']: s['call'] for s in oracle.suppliers(as_of)}, as_of)
            named = {s: sheet['supplier']['nextShortage']['shipment']['uid'] for s, sheet in sheets.items() if sheet['supplier']['nextShortage']}
            held = {s: [h['uid'] for h in sheet['supplier']['blocking']] for s, sheet in sheets.items()}
            wanted = {}
            for packs in (50, 100, 300, 440, 999999):
                follow = oracle.what_if(as_of, packs)['nextShortage']
                if follow and follow['shipment']:
                    wanted[follow['shipment']['supplierId']] = follow['shipment']['uid']
            self.assertTrue(wanted, as_of)
            for supplier, uid in wanted.items():
                self.assertTrue(named.get(supplier) == uid or uid in held[supplier], (as_of, supplier, uid))
                self.assertFalse(named.get(supplier) == uid and uid in held[supplier], 'one truck, one step')

    def test_every_truck_with_the_part(self):
        """The units of a truck count from the first ship day on which it can be here."""
        for as_of in (ASOF, '2026-12-14', '2026-12-18'):
            for truck in oracle.packing(as_of)['parts'][0]['shipments']:
                got = self.check(as_of, 'shipment=' + truck['uid'], oracle.what_if(as_of, shipment=truck['uid']))
                self.assertEqual((got['shipment']['uid'], got['shipment']['units'], got['shipment']['earliest']), (truck['uid'], truck['units'], truck['earliest']))
                for day in got['days']:
                    self.assertEqual(day['packs'], truck['units'] if truck['earliest'] <= day['shipDay'] else 0, (as_of, truck['uid'], day['shipDay']))

    def test_the_first_day_is_the_answer_of_packing(self):
        """Without more units the first day is GET /packing; with the missing ones every order that waits ships."""
        for as_of in (ASOF, '2026-12-14'):
            packing, none = get('/packing?asOf=' + as_of), get('/what-if?packs=0&asOf=' + as_of)
            day, part = none['days'][0], packing['parts'][0]
            self.assertEqual((day['shipDay'], day['due'], day['blocked'], day['blockedValue'], day['missing'], none['name']),
                             (packing['shipDay'], packing['due'], packing['blocked'], packing['blockedValue'], part['missing'], part['name']))
            every = get('/what-if?packs=%d&asOf=%s' % (part['missing'], as_of))['days'][0]
            self.assertEqual([o['orderId'] for o in every['ships']], [o['orderId'] for o in packing['blockedOrders']])
            self.assertEqual((every['shipsValue'], every['stillBlocked']), (packing['blockedValue'], 0))

    def test_what_the_page_says(self):
        """The sentences for Friday, Dec 11, written out."""
        def says(query):
            answer = get('/what-if?' + query)
            return answer['days'][0]['sentence'], answer['next'], [day['stillBlocked'] for day in answer['days']]
        cookies = 'Next shortage if nothing else arrives: by Thursday 6 orders wait for 15 Gingerbread Cookies (10 ct).'
        self.assertEqual(says('packs=0'), ('23 orders due by Monday wait, USD 1,975.', '', [23, 28, 32, 45, 51]))
        self.assertEqual(says('packs=1'), ('1 of the 23 waiting orders ships by Monday, USD 35; 23 wait for 49 Candy Canes (12 ct), 1 of them because an order '
                                           'ahead of it now ships.', '', [23, 28, 32, 45, 51]))
        self.assertEqual(says('packs=20'), ('10 of the 23 waiting orders ship by Monday, USD 545; 13 wait for 30 Candy Canes (12 ct).', '', [13, 18, 22, 35, 41]))
        self.assertEqual(says('packs=50'), ('All 23 waiting orders ship by Monday, USD 1,975.',
                                            'Next shortage if nothing else arrives: by Tuesday 5 orders wait for 12 Candy Canes (12 ct).', [0, 5, 9, 22, 28]))
        truck = oracle.packing(ASOF)['parts'][0]['shipments'][0]['uid']
        self.assertEqual(says('shipment=' + truck), ('All 23 waiting orders ship by Monday, USD 1,975.', cookies, [0, 0, 0, 6, 12]))
        friday = get('/what-if?shipment=' + truck[:8])['days'][4]
        self.assertEqual(friday['sentence'], '41 of the 51 waiting orders ship by Friday, USD 3,899; 12 wait for 28 Gingerbread Cookies (10 ct), 2 of them '
                         'because orders ahead of them now ship.')
        self.assertEqual(len(friday['displaced']), 2, 'the orders that wait instead are listed')
        self.assertEqual(says('shipment=cbe56f78'), ('Shipment cbe56f78 cannot be here before Dec 16; 23 orders due by Monday wait, USD 1,975.', '', [23, 28, 0, 6, 12]))

    def test_the_options_of_the_first_sentence(self):
        """The page offers what its first sentence names: the two trucks and the supplier that is in time."""
        trucks, backup = oracle.packing(ASOF)['parts'][0]['shipments'][:2], oracle.packing(ASOF)['parts'][0]['backup']
        options = get('/today')['packing']['options']
        self.assertEqual([(o['shipment'], o['supplierName'], o['units']) for o in options],
                         [(trucks[0]['uid'], 'Cocoa Ridge Chocolatiers', 440), (trucks[1]['uid'], 'Golden Oven Bakery', 430), (None, 'North Pole Confections', 50)])
        self.assertEqual((options[2]['supplierId'], options[2]['units']), (backup['supplierId'], backup['covers']))

    def test_bad_input(self):
        for query, code in (('packs=-1', 400), ('packs=1.5', 400), ('packs=many', 400), ('packs=1&days=6', 400), ('packs=1&asOf=2026-13-01', 400),
                            ('shipment=no-such-truck', 404), ('packs=1&part=PART002', 404), ('packs=1&asOf=2026-12-09', 404)):
            status, _, body = call('GET', API + '/what-if?' + query)
            self.assertEqual(status, code, (query, body))


class TodayTest(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.today = get('/today')

    def test_lines_match_the_oracle(self):
        expected = [line for line in oracle.today(ASOF) if line[0] != 'humidity']
        got = [(line['kind'], line['objectId'], line['money']) for line in self.today['lines'] if line['kind'] != 'humidity']
        self.assertEqual([(k, o) for k, o, _ in got], [(k, o) for k, o, _ in expected])
        for (_, _, money), (_, _, want) in zip(got, expected):
            self.assertAlmostEqual(money, want, places=2)

    def test_what_stops_shipping_comes_first(self):
        lines = self.today['lines']
        self.assertEqual([line['rank'] for line in lines], list(range(1, len(lines) + 1)))
        groups = [line['group'] for line in lines]
        self.assertEqual(groups, sorted(groups), 'cannot be packed, late orders, suppliers, damp air, stock, plan')
        self.assertEqual(lines[0]['kind'], 'blocked')
        for line in lines:
            self.assertTrue(line['moneyLabel'], line['title'])

    def test_headline_and_the_line_behind_it(self):
        packing = oracle.packing(ASOF)
        part = packing['parts'][0]
        name = oracle.products()[part['productId']]['Name']
        self.assertEqual(self.today['headline'], '%d of the %d store orders due to ship by Monday cannot be packed: %d %s are missing.'
                         % (packing['blocked'], packing['due'], part['missing'], name))
        self.assertEqual(self.today['headline'], '23 of the 140 store orders due to ship by Monday cannot be packed: 50 Candy Canes (12 ct) are missing.')
        self.assertEqual(self.today['headlineDetail'], 'Shipment d9882c88 from Cocoa Ridge Chocolatiers carries 440 and was promised for Dec 9: '
                         'call them first. Shipment a4d7b9fc from Golden Oven Bakery carries 430 and is promised for today (carrier\'s ETA Dec 13). '
                         'Last resort, if neither will be here by Monday: North Pole Confections can deliver 50 in 2 days for USD 132; order by Saturday.')
        self.assertEqual(self.today['packing']['shipDay'], '2026-12-14')
        line = self.today['lines'][0]
        self.assertEqual(line['title'], '23 store orders wait for 50 Candy Canes (12 ct)')
        self.assertEqual(line['text'], '140 store orders are due to ship by Monday, Dec 14; stock covers 117. 23 cannot be packed: the orders due need '
                         '120 Candy Canes (12 ct), 70 can ship, 50 are missing. Overdue: shipment d9882c88 from Cocoa Ridge Chocolatiers with 440, '
                         'promised for Dec 9, carrier\'s ETA Dec 8, 55 km (34 miles) away: call them first. Next: shipment a4d7b9fc from Golden Oven '
                         'Bakery with 430, promised for today, carrier\'s ETA Dec 13, 98 km (61 miles) away. 4 more shipments with 747 are promised '
                         'by Monday.')
        self.assertEqual(line['backup'], 'Last resort, if neither will be here by Monday: North Pole Confections can deliver 50 in 2 days for USD 132; order by Saturday.')
        self.assertEqual(line['moneyLabel'], 'baskets still to ship in the store orders that wait')
        # every truck that carries the part was looked at: the two that are named, four more by Monday, four later
        trucks = oracle.packing(ASOF)['parts'][0]['shipments']
        self.assertEqual((len(trucks), sum(1 for s in trucks if s['byShipDay']), sum(s['units'] for s in trucks[2:] if s['byShipDay'])), (10, 6, 747))
        self.assertEqual([s['uid'][:8] for s in trucks[:2]], ['d9882c88', 'a4d7b9fc'])
        self.assertEqual(line['callSupplier'], 'SUP-0003')
        self.assertAlmostEqual(line['money'], packing['blockedValue'], places=2)

    def test_late_orders_line(self):
        packing, late = oracle.packing(ASOF), oracle.late_store_orders(ASOF)
        line = next(line for line in self.today['lines'] if line['kind'] == 'orders')
        self.assertEqual(line['title'], 'Pack the %d late store orders today; chase %d that are on trucks' % (packing['latePackable'], late['inTransit']))
        self.assertEqual(line['title'], 'Pack the 82 late store orders today; chase 87 that are on trucks')
        self.assertIn('82 store orders are past the committed ship date with goods still to pack (USD 4,909); stock covers all 82: pack them today.', line['text'])

    def test_stock_line(self):
        """Three of the five ship-first lots have their last day today: on Monday no store takes them."""
        lots = oracle.ship_today(ASOF)
        self.assertEqual((lots['lots'], lots['units'], lots['value']), (3, 3457, 19700.5))
        line = next(line for line in self.today['lines'] if line['kind'] == 'stock')
        self.assertEqual(line['title'], 'Ship 3 lots today and 2 more by Tuesday; pull 8 expired lots')
        self.assertAlmostEqual(line['money'], lots['value'], places=2)
        self.assertTrue(line['text'].startswith('Ship these 3 lots today; on Monday no store takes them (USD 19,701 at purchase value): '
                                                'Peppermint Bark (8 oz) 1,560, Roasted Cinnamon Almonds (8 oz) 1,804, Gingerbread Cookies (10 ct) 93. '
                                                'Ship 2 more by Tuesday, before they leave the 21-day window: Mixed Holiday Nuts (16 oz) 810 by Monday; '
                                                'Honey Roasted Cashews (8 oz) 190 by Tuesday. 8 lots'), line['text'])
        check_last_days(self, ASOF, line)
        self.assertTrue(line['text'].endswith('USD 369,162 of stock, at purchase value, can no longer go to stores.'), line['text'])

    def test_golden_oven_truck(self):
        """The Golden Oven line names its truck that can bring the missing part by Monday."""
        line = next(line for line in self.today['lines'] if line['objectId'] == 'SUP-0002')
        self.assertTrue(line['text'].startswith('Its shipment a4d7b9fc with 430 Candy Canes (12 ct) is promised for today (carrier\'s ETA Dec 13); '
                                                '23 store orders wait for the part: ask about it. 106 of 292'), line['text'])

    def test_cocoa_ridge_line(self):
        """The supplier whose overdue truck carries the missing part gets a call, whatever its record."""
        line = next(line for line in self.today['lines'] if line['objectId'] == 'SUP-0003')
        self.assertEqual(line['title'], 'Call Cocoa Ridge Chocolatiers')
        self.assertTrue(line['text'].startswith('Shipment d9882c88 with 440 Candy Canes (12 ct) was promised for Dec 9 and has not arrived; '
                                                '23 store orders wait for the part. Its shipment 313fe7b5 with 160 more is promised for Dec 14. 29 of 276 deliveries'), line['text'])
        suppliers = [line['objectId'] for line in self.today['lines'] if line['kind'] == 'supplier']
        self.assertEqual(suppliers, ['SUP-0003', 'SUP-0002', 'SUP-0005', 'SUP-0001'],
                         'the truck that stops Monday first, then the larger amount first')

    def test_north_pole_line(self):
        """On time with 94 percent of its deliveries, but its overdue truck brings the part that runs short next if nothing
        else arrives. A line like the others, with its SCO issue and without a place of its own."""
        line = next(line for line in self.today['lines'] if line['objectId'] == 'SUP-0001')
        self.assertEqual((line['title'], line['callSupplier'], line['kpi']), ('Call North Pole Confections', 'SUP-0001', 'HRCTSuppliersToCall'))
        self.assertTrue(line['text'].startswith('Shipment c7ebaac4 with 310 Gingerbread Cookies (10 ct) was promised for Dec 8 and has not arrived; it is 3 km '
                                                'away. With enough Candy Canes (12 ct) here, this part runs short next: if nothing else arrives, by '
                                                'Thursday 6 store orders wait for 15. 8 more shipments with 1,520 are promised by Thursday; a call about this one '
                                                'makes sure. 17 of 304 deliveries arrived more than 8 h after the requested time (5.6 percent). 13 open '
                                                'purchase orders are due Dec 12-18, including '), line['text'])
        self.assertIsNotNone(line['issue'])

    def test_golden_oven_line_reads_as_planned(self):
        line = next(line for line in self.today['lines'] if line['objectId'] == 'SUP-0002')
        self.assertEqual(line['title'], 'Call Golden Oven Bakery')
        for text in ('106 of 292', '36.3 percent', '18 open purchase orders', 'Dec 12-18',
                     '1,200 Gingerbread Cookies (10 ct)', '940 Gingerbread House Kit'):
            self.assertIn(text, line['text'])

    def test_every_line_is_an_open_sco_issue(self):
        for line in self.today['lines']:
            self.assertIsNotNone(line['issue'], line['title'])
            issues = [i for i in sco_issues(line['kpi']) if i.get('uid') == line['issue']['uid']]
            self.assertEqual(len(issues), 1, line['title'])
            self.assertNotEqual(issues[0].get('status'), 'closed', line['title'])
            self.assertEqual(issues[0].get('impactedObjectId'), line['objectId'])

    def test_supplier_lines_name_their_backups(self):
        for supplier in ('SUP-0002', 'SUP-0005'):
            line = next(line for line in self.today['lines'] if line['objectId'] == supplier)
            expected = backup_calls(supplier)
            got = [(c['supplierId'], c['units'], c['parts']) for c in line['facts']['backupCalls']]
            self.assertEqual(got, expected, supplier)
            names = {s['id']: s['name'] for s in oracle.suppliers(ASOF)}
            first, second = expected[0], expected[1]
            self.assertEqual(line['backup'], 'If they cannot confirm: %s can cover %s units of %d parts within 2 days, %s %s units of %d parts.'
                             % (names[first[0]], '{:,}'.format(int(first[1])), first[2], names[second[0]], '{:,}'.format(int(second[1])), second[2]))

    def test_part_issue_raised_by_the_kpi(self):
        open_issues = [i for i in sco_issues('HRCTPartsBlocking') if i.get('status') != 'closed']
        self.assertEqual([i['impactedObjectId'] for i in open_issues], ['PART001'])
        self.assertEqual(open_issues[0].get('triggerType'), 'KPI')
        self.assertEqual(open_issues[0].get('impactedObjectType'), 'Product')

    def test_supplier_issues_raised_by_the_kpi(self):
        open_issues = [i for i in sco_issues('HRCTSuppliersToCall') if i.get('status') != 'closed']
        self.assertEqual(sorted(i['impactedObjectId'] for i in open_issues), sorted(s['id'] for s in oracle.suppliers(ASOF) if s['call']))
        self.assertEqual(sorted(i['impactedObjectId'] for i in open_issues), ['SUP-0001', 'SUP-0002', 'SUP-0003', 'SUP-0005'])
        for issue in open_issues:
            self.assertEqual(issue.get('triggerType'), 'KPI')
            self.assertEqual(issue.get('impactedObjectType'), 'Supplier')


def backup_calls(supplier):
    """The oracle's backups of one supplier's parts, per backup supplier: [(id, units, parts)], most units first."""
    units, parts = {}, {}
    for (s, _), backup in oracle.backups(ASOF).items():
        if s == supplier and backup:
            units[backup['supplierId']] = units.get(backup['supplierId'], 0) + backup['covers']
            parts[backup['supplierId']] = parts.get(backup['supplierId'], 0) + 1
    return sorted(((b, units[b], parts[b]) for b in units), key=lambda x: (-x[1], x[0]))


class SupplierCallSheetTest(unittest.TestCase):
    """GET /suppliers/{id}: the call sheet behind the Streamlit supplier call page."""

    def test_golden_oven_bakery(self):
        sheet = get('/suppliers/SUP-0002')
        self.assertEqual(sheet['asOf'], ASOF)
        self.assertTrue(sheet['decision']['call'])
        backups = oracle.backups(ASOF)
        for item in sheet['supplier']['items']:
            expected = backups[('SUP-0002', item['productId'])]
            got = item['backup']
            if expected is None:
                self.assertIsNone(got, item)
                continue
            self.assertEqual((got['supplierId'], got['covers'], got['leadTimeDays']),
                             (expected['supplierId'], expected['covers'], expected['lead']), item['productId'])
            self.assertAlmostEqual(got['unitCost'], expected['cost'], places=2)
        self.assertEqual([(c['supplierId'], c['units'], c['parts']) for c in sheet['supplier']['backupCalls']], backup_calls('SUP-0002'))
        steps = sheet['decision']['steps']
        self.assertTrue(steps[0].startswith('Call Golden Oven Bakery now: confirm the 18 open purchase orders due Dec 12-18'), steps[0])
        self.assertEqual(steps[1], 'Ask about shipment a4d7b9fc too: 430 Candy Canes (12 ct), promised for today, carrier\'s ETA Dec 13, '
                         '98 km (61 miles) from the warehouse. 23 store orders due to ship by Monday wait for 50 Candy Canes (12 ct); '
                         'this shipment would cover them.')
        self.assertEqual(len(steps), 2 + len(sheet['supplier']['backupCalls']) + (1 if sheet['supplier']['noBackup'] else 0))
        self.assertIsNotNone(sheet['line'], 'the supplier line has its SCO issue')

    def test_cocoa_ridge_chocolatiers(self):
        """Late on 10.5 percent of its deliveries, under the threshold, but its overdue truck carries the
        candy canes that 23 store orders wait for: call today."""
        sheet = get('/suppliers/SUP-0003')
        self.assertTrue(sheet['decision']['call'])
        self.assertFalse(sheet['supplier']['callLate'])
        self.assertEqual(sheet['decision']['headline'], 'Call Cocoa Ridge Chocolatiers today')
        steps = sheet['decision']['steps']
        self.assertEqual(steps[0], 'Call Cocoa Ridge Chocolatiers now about shipment d9882c88: 440 Candy Canes (12 ct), promised for Dec 9, '
                         '2 days overdue, last position 55 km (34 miles) from the warehouse. 23 store orders due to ship by Monday wait for 50 Candy Canes (12 ct).')
        self.assertTrue(steps[1].startswith('Ask about shipment 313fe7b5 too: 160 Candy Canes (12 ct), promised for Dec 14, carrier\'s ETA Dec 12, 337 km'), steps[1])
        self.assertEqual(steps[2], 'Last resort, if no shipment with Candy Canes (12 ct) will be here by Monday, call North Pole Confections (on time for 94 percent of the dates asked, '
                         '56 percent of its own promises): it can deliver 50 in 2 days for USD 132; order by Saturday.')
        self.assertTrue(steps[3].startswith('Also confirm the 14 open purchase orders due Dec 12-18 (USD 39,985'), steps[3])
        self.assertEqual(len(steps), 4)
        self.assertEqual([(b['uid'][:8], b['productId']) for b in sheet['supplier']['blocking']], [('d9882c88', 'PART001')])
        self.assertIsNotNone(sheet['line'], 'the supplier line has its SCO issue')

    def test_north_pole_confections(self):
        """The call about the next shortage: the truck first, then the orders due; with its SCO issue."""
        sheet = get('/suppliers/SUP-0001')
        self.assertTrue(sheet['decision']['call'])
        self.assertFalse(sheet['supplier']['callLate'])
        self.assertEqual(sheet['supplier']['blocking'], [], 'no order due by Monday waits for its truck')
        self.assertEqual(sheet['decision']['headline'], 'Call North Pole Confections today')
        self.assertEqual(sheet['decision']['steps'], [
            'Call North Pole Confections now about shipment c7ebaac4: 310 Gingerbread Cookies (10 ct), promised for Dec 8, 3 days overdue, last position '
            '3 km (2 miles) from the warehouse. With enough Candy Canes (12 ct) here, this part runs short next: if nothing else arrives, by Thursday 6 '
            'store orders wait for 15. 8 more shipments with 1,520 are promised by Thursday; a call about this one makes sure.',
            'Also confirm the 13 open purchase orders due Dec 12-18 (USD 36,543, 6,230 units). 17 of 304 deliveries arrived more than 8 h after the '
            'requested time (5.6 percent).'])
        self.assertIsNotNone(sheet['line'], 'the supplier line has its SCO issue')

    def test_only_a_truck_that_can_be_here_covers_the_missing_units(self):
        """Harvest Hollow's shipment is promised for today, but 3,443 km away: it covers nothing, and the sheet
        says when it can be here at the earliest. The same for every shipment on the way on other days."""
        steps = get('/suppliers/SUP-0004')['decision']['steps']
        self.assertEqual(steps[1], 'On the way, shipment cbe56f78: 210 Candy Canes (12 ct), promised for today, carrier\'s ETA Dec 8, '
                         '3,443 km (2,139 miles) from the warehouse. 23 store orders due to ship by Monday wait for 50 Candy Canes (12 ct); '
                         'at 800 km of road a day this shipment cannot be here before Dec 16.')
        seen = collections.Counter()
        for as_of in ('2026-12-10', '2026-12-11', '2026-12-13', '2026-12-14', '2026-12-15', '2026-12-16'):
            packing = oracle.packing(as_of)
            for part in packing['parts']:
                for truck in part['shipments']:
                    if truck['overdue'] or not truck['byShipDay']:
                        continue
                    steps = get('/suppliers/%s?asOf=%s' % (truck['supplierId'], as_of))['decision']['steps']
                    step = next(s for s in steps if truck['uid'][:8] in s)
                    too_far = truck['earliest'] > packing['shipDay']
                    covers = not too_far and truck['units'] >= part['missing'] and truck['eta'] <= packing['shipDay']
                    self.assertEqual(('cannot be here before' in step, 'would cover them' in step), (too_far, covers), (as_of, step))
                    seen['too far' if too_far else 'covers' if covers else 'neither'] += 1
        self.assertEqual(seen, {'too far': 4, 'covers': 12, 'neither': 1})

    def test_the_last_day_to_order(self):
        """The step about another supplier names the last day to order it: the ship day minus the lead time,
        today when that is today, and no day when it is too late for the ship day."""
        endings = {}
        for as_of in ('2026-12-11', '2026-12-12', '2026-12-14', '2026-12-18', '2026-12-19', '2026-12-25'):
            for part in oracle.packing(as_of)['parts']:
                name = oracle.products()[part['productId']]['Name']
                steps = get('/suppliers/%s?asOf=%s' % (part['shipments'][0]['supplierId'], as_of))['decision']['steps']
                if part['backup'] and part['backup']['inTime']:
                    step = next(s for s in steps if s.startswith('Last resort, if no shipment with %s will be here by ' % name))
                    self.assertTrue(step.endswith(order_by(as_of, part['backup'])), (as_of, step))
                    endings[as_of] = step.rsplit('; ', 1)[1]
                else:
                    step = next(s for s in steps if s.startswith('No other supplier ') and name in s)
                    self.assertNotIn('; order', step, as_of)
        self.assertEqual(endings, {'2026-12-11': 'order by Saturday.', '2026-12-12': 'order today.', '2026-12-18': 'order by Saturday.',
                                   '2026-12-19': 'order today.', '2026-12-25': 'order by Saturday.'})

    def test_both_dates(self):
        """On time against the date asked and against the supplier's own promise, for every supplier."""
        want = {'SUP-0001': (94.41, 55.59), 'SUP-0002': (63.7, 56.51), 'SUP-0003': (89.49, 67.03),
                'SUP-0004': (92.66, 61.78), 'SUP-0005': (59.55, 57.3), 'SUP-0006': (97.4, 60.22)}
        for s in oracle.suppliers(ASOF):
            got = get('/suppliers/' + s['id'])['supplier']
            asked = round(100 * (s['delivered'] - s['late']) / s['delivered'], 2)
            promised = round(100 * (s['delivered'] - s['latePromised']) / s['delivered'], 2)
            self.assertEqual((got['onTimePct'], got['promisedOnTimePct']), (asked, promised), s['name'])
            self.assertEqual((asked, promised), want[s['id']], s['name'])

    def test_every_supplier(self):
        calls = {s['id']: s['call'] for s in oracle.suppliers(ASOF)}
        for supplier, call in calls.items():
            sheet = get('/suppliers/' + supplier)
            self.assertEqual(sheet['decision']['call'], call, supplier)
            for item in sheet['supplier']['items']:
                backup = item['backup']
                if backup:
                    self.assertNotEqual(backup['supplierId'], supplier)
                    self.assertLessEqual(backup['leadTimeDays'], 7)
                    self.assertLess(backup['latePct'], 20, 'a supplier late on 20 percent or more is never a backup')

    def test_unknown_supplier(self):
        status, _, _ = call('GET', API + '/suppliers/NO-SUCH-SUPPLIER')
        self.assertEqual(status, 404)


class WeatherRecordedTest(unittest.TestCase):
    """Switches the stored forecast to the recorded one, which the weather container replays over
    HTTP, so the humidity numbers are known."""

    def test_recorded_forecast(self):
        status, _, body = call('POST', API + '/weather/refresh?source=recorded')
        self.assertEqual(status, 200, body)
        start, hours = oracle.fixture_hours(ASOF)
        window = oracle.humidity_window(start, hours)
        self.assertEqual((window['humidHours'], window['maxRH'], window['firstHumid']), (19, 97, '2026-12-14 06:00:00'))
        self.assertEqual(body['start'], start, 'the window starts on the evening of the as-of date')
        self.assertEqual(body['firstHumid'], window['firstHumid'], 'the start of the damp spell')
        self.assertEqual(body['firstHumidLocal'], 'Mon Dec 14, 01:00 EST')
        self.assertEqual(body['source'], 'recorded', body.get('attempts'))
        self.assertIn('replayed by the weather container', body['sourceLabel'])
        self.assertEqual(body['humidHours'], window['humidHours'])
        self.assertEqual(body['maxRH'], window['maxRH'])
        self.assertEqual(len(body['hours']), 72)
        self.assertTrue(body['alert'])
        self.assertEqual(kpi('HRCTHumidHours72h')['value'], window['humidHours'])
        today = get('/today')
        line = next(line for line in today['lines'] if line['kind'] == 'humidity')
        _, sensitive = oracle.stock_bands(ASOF)
        self.assertAlmostEqual(line['money'], sensitive['value'], places=2)
        self.assertEqual(line['issue']['uid'], 'HRCT-HUMID-2026-12-14')
        expected = oracle.today(ASOF, humid_hours=window['humidHours'])
        self.assertEqual([(l['kind'], l['objectId']) for l in today['lines']], [(k, o) for k, o, _ in expected])

    def test_earlier_source_name(self):
        status, _, body = call('POST', API + '/weather/refresh?source=fixture')
        self.assertEqual(status, 200, body)
        self.assertEqual(body['source'], 'recorded')


class ZCloseLineTest(unittest.TestCase):
    """Closes a line with a note through the application and checks SCO's side."""

    def test_close_the_blocked_line(self):
        """The line of the missing part closes like every other: the SCO issue is closed with the note, SCO's
        issue task does not raise it again today, and the supplier's own line stays open."""
        line = get('/today')['lines'][0]
        self.assertEqual((line['kind'], line['objectId']), ('blocked', 'PART001'))
        uid = line['issue']['uid']
        note = 'Cocoa Ridge: the truck arrives Saturday 10:00. No order with North Pole Confections.'
        self.assertEqual(kpi('HRCTPartsBlocking')['value'], 1)      # also puts the value into IRIS BI's result cache
        status, _, body = call('POST', f'{API}/actions/{uid}/close', {'note': note})
        self.assertEqual(status, 200, body)
        self.assertEqual(kpi('HRCTPartsBlocking')['value'] or 0, 0, 'SCO still counts the closed line (cube or cache not refreshed)')
        status, _, issue = call('GET', f'{SCO}/scdata/v1/issues/{uid}')
        self.assertEqual((status, issue['status']), (200, 'closed'), issue)
        status, _, raised = call('POST', f'{SCO}/scbi/v1/kpiissues', {'kpi': 'HRCTPartsBlocking'})
        self.assertIn(status, (200, 201), raised)
        self.assertEqual([i for i in sco_issues('HRCTPartsBlocking') if i.get('status') != 'closed'], [])
        after = get('/today')
        self.assertNotIn('blocked', [l['kind'] for l in after['lines']])
        handled = [h for h in after['handled'] if h['kind'] == 'blocked']
        self.assertEqual([h['handled']['note'] for h in handled], [note])
        self.assertIn('SUP-0003', [l['objectId'] for l in after['lines']], 'the call to the supplier is a line of its own')
        self.assertTrue(after['headline'].startswith('23 of the 140 store orders'), 'the orders still wait until the part is in the building')

    def test_close_with_a_note(self):
        today = get('/today')
        line = next(line for line in today['lines'] if line['kind'] == 'plan')
        uid = line['issue']['uid']
        note = 'Planner raised the Fireside Snack Box plan to 120 units for the next 4 weeks.'
        before = kpi('HRCTBasketsAbovePlan')['value']
        status, _, body = call('POST', f'{API}/actions/{uid}/close', {'note': note})
        self.assertEqual(status, 200, body)
        self.assertEqual(kpi('HRCTBasketsAbovePlan')['value'] or 0, before - 1, 'SCO still counts the closed line')
        status, _, issue = call('GET', f'{SCO}/scdata/v1/issues/{uid}')
        self.assertEqual(status, 200, issue)
        self.assertEqual(issue['status'], 'closed')
        print('\nSCO issue after closing with a note:', json.dumps(issue, sort_keys=True))
        # SCO's issue task (what runs every minute) must not raise it again today
        status, _, raised = call('POST', f'{SCO}/scbi/v1/kpiissues', {'kpi': 'HRCTBasketsAbovePlan'})
        self.assertIn(status, (200, 201), raised)
        print('kpiissues after the close:', raised)
        open_again = [i for i in sco_issues('HRCTBasketsAbovePlan') if i.get('status') != 'closed']
        self.assertEqual(open_again, [])
        after = get('/today')
        self.assertNotIn('plan', [l['kind'] for l in after['lines']])
        handled = [h for h in after['handled'] if h['kind'] == 'plan']
        self.assertEqual(len(handled), 1)
        self.assertEqual(handled[0]['handled']['note'], note)
        status, _, _ = call('POST', f'{API}/actions/{uid}/close', {'note': 'again'})
        self.assertEqual(status, 409)

    def test_note_is_required(self):
        today = get('/today')
        uid = today['lines'][0]['issue']['uid']
        status, _, _ = call('POST', f'{API}/actions/{uid}/close', {'note': '  '})
        self.assertEqual(status, 400)

    def test_closed_in_sco_itself(self):
        """Someone closes the Golden Oven issue in SCO, not on Sam's page: the line counts as handled,
        with SCO's resolution note. Also shows that SCO's issue task does not raise it again."""
        line = next(l for l in get('/today')['lines'] if l['objectId'] == 'SUP-0002')
        uid = line['issue']['uid']
        status, _, body = call('POST', f'{SCO}/scbi/v1/closeissue/{uid}', {'comment': 'Called Golden Oven: two trucks on Dec 14.'})
        self.assertEqual(status, 200, body)
        status, _, raised = call('POST', f'{SCO}/scbi/v1/kpiissues', {'kpi': 'HRCTSuppliersToCall'})
        print('\nkpiissues after closing in SCO (the supplier still qualifies):', raised)
        after = get('/today')
        self.assertNotIn('SUP-0002', [l['objectId'] for l in after['lines']])
        handled = next(h for h in after['handled'] if h['objectId'] == 'SUP-0002')
        self.assertEqual(handled['handled']['note'], 'Called Golden Oven: two trucks on Dec 14.')
        self.assertEqual(handled['handled']['closedBy'], 'SCO')


class ZZChangeAsOfTest(unittest.TestCase):
    """Changes the as-of setting through the API and puts it back. Runs last."""

    def setUp(self):
        self.original = get('/as-of')['setting']

    def tearDown(self):
        call('PUT', API + '/as-of', {'value': self.original})

    def test_tiles_kpis_and_lines_follow_the_as_of_date(self):
        status, _, body = call('PUT', API + '/as-of', {'value': '2026-12-20'})
        self.assertEqual(status, 200, body)
        self.assertEqual(body['date'], '2026-12-20')
        self.assertIn('HRCTStoreOrderRisk', body['rebuiltCubes'])
        late = oracle.late_store_orders('2026-12-20')
        self.assertEqual(kpi('HRCTLateStoreOrders')['value'], late['orders'])
        self.assertEqual(tile(get('/tiles'), 'orders')['figures']['orders'], late['orders'])
        expected = [(k, o) for k, o, _ in oracle.today('2026-12-20') if k != 'humidity']
        lines = get('/today')['lines']
        self.assertEqual([(l['kind'], l['objectId']) for l in lines if l['kind'] != 'humidity'], expected)
        for line in lines:
            self.assertIsNotNone(line['issue'], ('2026-12-20', line['title']))
        check_last_days(self, '2026-12-20', next(line for line in lines if line['kind'] == 'stock'))
        humidity = [line for line in lines if line['kind'] == 'humidity']
        if humidity:
            # the recorded forecast moved with the as-of date: the damp spell is 9 days later
            self.assertEqual(humidity[0]['issue']['uid'], 'HRCT-HUMID-2026-12-23')
        status, _, body = call('PUT', API + '/as-of', {'value': self.original})
        self.assertEqual(status, 200, body)
        self.assertEqual(kpi('HRCTLateStoreOrders')['value'], oracle.late_store_orders(body['date'])['orders'])

    def test_a_monday_with_overdue_trucks(self):
        """On Monday, Dec 14 five trucks with the missing part are overdue. Line 1 names them: they are not
        "promised by Tuesday" any more. The stock line and the last resort follow the date too."""
        as_of = '2026-12-14'
        status, _, body = call('PUT', API + '/as-of', {'value': as_of})
        self.assertEqual(status, 200, body)
        lines = {line['kind']: line for line in reversed(get('/today')['lines'])}
        trucks = oracle.packing(as_of)['parts'][0]['shipments']
        overdue = [s for s in trucks if s['overdue']]
        self.assertEqual((len(overdue), sum(s['byShipDay'] for s in trucks), sum(s['units'] for s in overdue[1:])), (5, 7, 1017))
        for truck in overdue:
            self.assertIn(truck['uid'][:8], lines['blocked']['text'], 'an overdue truck that line 1 does not name')
        self.assertTrue(lines['blocked']['text'].endswith(
            ' miles) away. 5 more shipments with 1,168: 4 of them overdue (a4d7b9fc from Golden Oven Bakery with 430, cbe56f78 from Harvest '
            'Hollow Nut Co. with 210, 81b8b7b9 from Prairie Crunch Snacks with 260, a91f55ee from Prairie Crunch Snacks with 117), '
            '1 promised by Tuesday.'), lines['blocked']['text'])
        self.assertEqual(lines['blocked']['backup'], 'No other supplier can deliver by Tuesday. The earliest is North Pole Confections: '
                         '62 on Wednesday, Dec 16, for USD 163.68.')
        self.assertEqual(lines['stock']['title'], 'Ship 1 lot today and 13 more by Friday; pull 14 expired lots')
        check_last_days(self, as_of, lines['stock'])

    def test_recurring_conditions_get_follow_up_issues(self):
        """SCO raises an issue KPI's issue once per record. A supplier that stops qualifying (its issue
        is closed as no longer valid) and qualifies again gets a follow-up issue, which SCO's issue
        task closes again when it stops qualifying."""
        other = '2026-12-08'
        calls_other = {s['id'] for s in oracle.suppliers(other) if s['call']}
        calls_dec_11 = {s['id'] for s in oracle.suppliers(ASOF) if s['call']}
        returning = sorted(calls_dec_11 - calls_other)
        self.assertTrue(returning, 'a supplier that qualifies on Dec 11 but not on Dec 8')
        supplier = returning[0]
        for date in (other, ASOF, other, ASOF):
            status, _, body = call('PUT', API + '/as-of', {'value': date})
            self.assertEqual(status, 200, body)
            issues = {i['uid']: i for i in sco_issues('HRCTSuppliersToCall') if i['impactedObjectId'] == supplier}
            print('\n', date, supplier, sorted((u, i['status'], i.get('resolutionType')) for u, i in issues.items()))
            if date == ASOF:
                line = next(l for l in get('/today')['lines'] if l['objectId'] == supplier)
                self.assertIsNotNone(line['issue'])
                self.assertEqual(line['issue']['uid'], f'HRCT-HRCTSuppliersToCall-{supplier}-{ASOF}')
            else:
                status, _, raised = call('POST', f'{SCO}/scbi/v1/kpiissues', {'kpi': 'HRCTSuppliersToCall'})
                issues = [i for i in sco_issues('HRCTSuppliersToCall') if i['impactedObjectId'] == supplier and i['status'] != 'closed']
                self.assertEqual(issues, [], (date, raised))


if __name__ == '__main__':
    unittest.main()
