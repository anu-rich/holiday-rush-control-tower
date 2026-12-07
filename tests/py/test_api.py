"""Tests against the running application, through the web server, as a client would use it.

    python3 -m unittest discover -s tests/py -v

Settings: BASE_URL (default http://localhost:52773), IRIS_USER (superuser), IRIS_PASSWORD (SYS).
Expected numbers come from tests/py/oracle.py, which reads the contest CSV files directly.
Test classes run in name order; the ones that change state (Z...) run last.
"""
import base64
import json
import math
import os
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
        for name in ('app.js', 'style.css', 'how.html'):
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
        bars = {b['label']: b for b in tile(self.tiles, 'suppliers')['bars']}
        for s in oracle.suppliers(ASOF):
            self.assertAlmostEqual(bars[s['name']]['value'], round(100 * s['latePct'], 2), msg=s['name'])
            self.assertEqual(bars[s['name']]['flag'], s['call'], s['name'])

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
        bars = {b['label']: b['value'] for b in tile(self.tiles, 'orders')['bars']}
        for carrier, count in late['byCarrier'].items():
            self.assertEqual(bars[carrier], count, carrier)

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
        self.assertEqual(len(series), 48, t)
        self.assertEqual(t['value'], sum(1 for p in series if p['value'] >= 85))


class KpiTest(unittest.TestCase):
    """SCO's Business KPIs (read through SCO's own Analytics API) against the oracle."""

    def test_supplier_late_pct_on_the_built_in_cube(self):
        totals = oracle.supplier_totals(ASOF)
        value = kpi('HRCTSupplierLatePct')
        self.assertEqual(value['details']['rawValue'], totals['late'])
        self.assertEqual(value['details']['baseValue'], totals['delivered'])
        self.assertEqual(value['value'], math.ceil(100 * totals['late'] / totals['delivered']), 'SCO rounds percentages up')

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

    def test_kpis_endpoint_lists_all_nine(self):
        body = get('/kpis')
        names = {k['name'] for k in body['kpis']}
        self.assertEqual(len(names), 9, names)
        for k in body['kpis']:
            self.assertEqual(k['httpStatus'], 200, k)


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

    def test_ranked_by_money(self):
        money = [line['money'] for line in self.today['lines']]
        self.assertEqual(money, sorted(money, reverse=True))
        self.assertEqual([line['rank'] for line in self.today['lines']], list(range(1, len(money) + 1)))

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

    def test_supplier_issues_raised_by_the_kpi(self):
        open_issues = [i for i in sco_issues('HRCTSuppliersToCall') if i.get('status') != 'closed']
        self.assertEqual(sorted(i['impactedObjectId'] for i in open_issues), ['SUP-0002', 'SUP-0005'])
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
        self.assertEqual(len(steps), 1 + len(sheet['supplier']['backupCalls']) + (1 if sheet['supplier']['noBackup'] else 0))
        self.assertIsNotNone(sheet['line'], 'the supplier line has its SCO issue')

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
        start, hours = oracle.fixture_hours()
        window = oracle.humidity_window(start, hours)
        self.assertEqual(body['source'], 'recorded', body.get('attempts'))
        self.assertIn('replayed by the weather container', body['sourceLabel'])
        self.assertEqual(body['humidHours'], window['humidHours'])
        self.assertEqual(body['maxRH'], window['maxRH'])
        self.assertEqual(len(body['hours']), 48)
        self.assertTrue(body['alert'])
        self.assertEqual(kpi('HRCTHumidHours48h')['value'], window['humidHours'])
        today = get('/today')
        line = next(line for line in today['lines'] if line['kind'] == 'humidity')
        _, sensitive = oracle.stock_bands(ASOF)
        self.assertAlmostEqual(line['money'], sensitive['value'], places=2)
        self.assertEqual(line['issue']['uid'], 'HRCT-HUMID-2026-12-01')
        expected = oracle.today(ASOF, humid_hours=window['humidHours'])
        self.assertEqual([(l['kind'], l['objectId']) for l in today['lines']], [(k, o) for k, o, _ in expected])

    def test_earlier_source_name(self):
        status, _, body = call('POST', API + '/weather/refresh?source=fixture')
        self.assertEqual(status, 200, body)
        self.assertEqual(body['source'], 'recorded')


class ZCloseLineTest(unittest.TestCase):
    """Closes a line with a note through the application and checks SCO's side."""

    def test_close_with_a_note(self):
        today = get('/today')
        line = next(line for line in today['lines'] if line['kind'] == 'plan')
        uid = line['issue']['uid']
        note = 'Planner raised the Fireside Snack Box plan to 120 units for the next 4 weeks.'
        status, _, body = call('POST', f'{API}/actions/{uid}/close', {'note': note})
        self.assertEqual(status, 200, body)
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
        status, _, body = call('PUT', API + '/as-of', {'value': self.original})
        self.assertEqual(status, 200, body)
        self.assertEqual(kpi('HRCTLateStoreOrders')['value'], oracle.late_store_orders(body['date'])['orders'])

    def test_recurring_conditions_get_follow_up_issues(self):
        """SCO raises an issue KPI's issue once per record. A supplier that stops qualifying (its issue
        is closed as no longer valid) and qualifies again gets a follow-up issue, which SCO's issue
        task closes again when it stops qualifying."""
        calls_dec_20 = {s['id'] for s in oracle.suppliers('2026-12-20') if s['call']}
        calls_dec_11 = {s['id'] for s in oracle.suppliers(ASOF) if s['call']}
        returning = sorted(calls_dec_11 - calls_dec_20)
        self.assertTrue(returning, 'a supplier that qualifies on Dec 11 but not on Dec 20')
        supplier = returning[0]
        for date in ('2026-12-20', ASOF, '2026-12-20', ASOF):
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
