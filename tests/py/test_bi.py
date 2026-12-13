"""IRIS BI through its REST API, as the Streamlit app reads it (streamlit/irisbi.py), against the
oracle computed from the CSV files. Also checks that the Streamlit service answers.

Settings: BASE_URL, IRIS_USER, IRIS_PASSWORD as for test_api.py; STREAMLIT_URL (default
http://localhost:8501).
"""
import os
import sys
import unittest
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'streamlit'))
from irisbi import IrisBI, member  # noqa: E402
import oracle  # noqa: E402

BASE = os.environ.get('BASE_URL', 'http://localhost:52773').rstrip('/')
USER = os.environ.get('IRIS_USER', 'superuser')
PASSWORD = os.environ.get('IRIS_PASSWORD', 'SYS')
STREAMLIT = os.environ.get('STREAMLIT_URL', 'http://localhost:8501').rstrip('/')
BI = IrisBI(BASE + '/api/deepsee/v3/SC', USER, PASSWORD)
ASOF = '2026-12-11'
SUPPLIER = '[Supplier].[H1].[Name]'


class DashboardTest(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.board = BI.dashboard('HRCT/Control Tower')

    def widget(self, title):
        return next(w for w in self.board.widgets if w.title == title)

    def test_definition_from_get_dashboard(self):
        self.assertEqual(self.board.source, 'Data/GetDashboard', self.board.note)
        self.assertEqual(self.board.title, 'Holiday Rush Control Tower')
        self.assertEqual(len(self.board.widgets), 6)
        self.assertEqual([len(row) for row in self.board.rows()], [3, 3], 'two rows of three widgets')
        carrier = self.widget('Late store orders by store and carrier')
        self.assertEqual([(c.label, c.target_property) for c in carrier.controls], [('Carrier', '[Carrier].[H1].[Name]')])
        note = self.widget('Humidity in the next 72 hours').sidebar
        self.assertTrue(note.startswith('The values are a recording: Open-Meteo data for 9 to 16 December 2026'), note)
        self.assertTrue(note.endswith('Weather data by [Open-Meteo.com](https://open-meteo.com/), licensed under '
                                      '[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).'), note)

    def test_every_widget_runs(self):
        for w in self.board.widgets:
            table = BI.run_widget(w)
            self.assertFalse(table.empty, w.title)

    def test_units_by_days_left(self):
        table = BI.run_widget(self.widget('Units by days left'))
        bands, _ = oracle.stock_bands(ASOF)
        self.assertEqual(table.cell('expired', 'Quantity'), bands['expired']['units'])
        self.assertEqual(table.cell('1 to 21 days', 'Quantity'), bands['window']['units'])

    def test_carrier_filter(self):
        widget = self.widget('Late store orders by store and carrier')
        members = dict(BI.filter_members('HRCTStoreOrderRisk', '[Carrier].[H1].[Name]'))
        self.assertEqual(members['Not shipped'], '&[<null>]')
        table = BI.run_widget(widget, ['[Carrier].[H1].[Name].' + members['UPS']])
        self.assertEqual(table.columns, ['UPS'], 'the filter leaves one carrier')
        late = oracle.late_store_orders(ASOF)
        self.assertEqual(sum(v[0] or 0 for v in table.values), late['byCarrier']['UPS'])

    def test_fallback_to_the_pivot_tables(self):
        board = BI._dashboard_from_pivots('HRCT/Control Tower', 'test')
        self.assertEqual(board.source, 'Info/Pivots')
        self.assertEqual(len(board.widgets), 6)
        for w in board.widgets:
            self.assertFalse(BI.run_widget(w).empty, w.title)


class KpiWidgetTest(unittest.TestCase):
    """IRIS's own Ens/Analytics/ActivityVolumeAndDuration dashboard: one of its widgets is fed by a KPI,
    which runs through Data/KPIExecute."""

    @classmethod
    def setUpClass(cls):
        cls.board = BI.dashboard('Ens/Analytics/ActivityVolumeAndDuration')

    def test_the_dashboard_has_a_kpi_widget(self):
        self.assertEqual(self.board.source, 'Data/GetDashboard', self.board.note)
        kinds = [(w.title, w.kind, w.data_source) for w in self.board.widgets]
        self.assertIn('kpi', [kind for _, kind, _ in kinds], kinds)

    def test_every_widget_runs(self):
        for w in self.board.widgets:
            if w.kind == 'other':
                continue
            for filters in ([], [(c.target_property, c.default) for c in w.controls if c.default]):
                table = BI.run_widget(w, filters)
                self.assertIsInstance(table.columns, list, (w.title, filters))
                self.assertEqual(len(table.rows), len(table.values), (w.title, filters))

    def test_kpi_execute_and_its_filter_members(self):
        widget = next(w for w in self.board.widgets if w.kind == 'kpi')
        period = next(c for c in widget.controls if c.target_property == 'Period')
        members = BI.filter_members(widget.filter_source, 'Period')
        self.assertIn(period.default, [value for _, value in members], members)
        table = BI.kpi(widget.source_name, [('Period', period.default)])
        self.assertEqual(table.cube, widget.source_name)
        self.assertTrue(table.columns)


class SupplierCallCubesTest(unittest.TestCase):
    """The cubes of the Streamlit supplier call page."""

    def test_deliveries_by_day(self):
        for name in ('Golden Oven Bakery', 'Ribbon & Box Packaging'):
            table = BI.mdx('SELECT NON EMPTY [Delivery].[H1].[Status].Members ON 0, NON EMPTY [ArrivalDay].[H1].[Day].Members ON 1 '
                           'FROM [HRCTSupplierDelivery]', filters=[member(SUPPLIER, name)])
            got = {(row[0], status): value for row, values in zip(table.rows, table.values)
                   for status, value in zip(table.columns, values) if value and status != 'In transit'}
            self.assertEqual(got, oracle.deliveries_by_day(ASOF, name), name)

    def test_late_deliveries_drill_through(self):
        rows = BI.drillthrough('DRILLTHROUGH SELECT FROM [HRCTSupplierDelivery] WHERE (%s,[Delivery].[H1].[Status].&[Late])'
                               % member(SUPPLIER, 'Golden Oven Bakery'), fields='uid,requestedTimeOfArrival,actualTimeOfArrival')
        golden = next(s for s in oracle.suppliers(ASOF) if s['id'] == 'SUP-0002')
        self.assertEqual(len(rows), golden['late'])
        self.assertTrue(all(r['actualTimeOfArrival'][:10] <= ASOF for r in rows))

    def test_orders_due_by_part(self):
        names = {p: r['Name'] for p, r in oracle.products().items()}
        for supplier in oracle.suppliers(ASOF):
            table = BI.mdx('SELECT {[Measures].[Units],[Measures].[Value]} ON 0, NON EMPTY [Product].[H1].[Name].Members ON 1 '
                           'FROM [HRCTPurchaseOrderRisk]',
                           filters=[member(SUPPLIER, supplier['name']), member('[Due].[H1].[Window]', 'Due in 7 days')])
            got = {row[0]: (values[0], round(values[1], 2)) for row, values in zip(table.rows, table.values)}
            expected = {names[p]: (units, value) for p, (units, value) in oracle.due_by_product(ASOF, supplier['id']).items()}
            self.assertEqual(got, expected, supplier['name'])

    def test_capacity_cube_is_the_own_dataset(self):
        parts = {p: r['Name'] for p, r in oracle.products().items()}
        suppliers = {s['id']: s for s in oracle.suppliers(ASOF)}
        offers = oracle.capacity()
        for measure, field in (('SpareUnits', 'spare'), ('LeadTimeDays', 'lead'), ('UnitCost', 'cost')):
            table = BI.mdx('SELECT NON EMPTY [Supplier].[H1].[Name].Members ON 0, NON EMPTY [Product].[H1].[Name].Members ON 1 '
                           'FROM [HRCTSupplierCapacity] WHERE [Measures].[%s]' % measure)
            got = {(row[0], supplier): round(value, 2) for row, values in zip(table.rows, table.values)
                   for supplier, value in zip(table.columns, values) if value is not None}
            expected = {(parts[p], suppliers[s]['name']): round(o[field], 2) for (s, p), o in offers.items()}
            self.assertEqual(got, expected, measure)
        late = BI.mdx('SELECT [Measures].[SupplierLatePct] ON 0, NON EMPTY [Supplier].[H1].[Name].Members ON 1 FROM [HRCTSupplierCapacity]')
        self.assertEqual({row[0]: round(values[0], 2) for row, values in zip(late.rows, late.values)},
                         {s['name']: round(100 * s['latePct'], 2) for s in suppliers.values()
                          if any(sid == s['id'] for sid, _ in offers)})

    def test_capacity_drill_through(self):
        rows = BI.drillthrough('DRILLTHROUGH SELECT FROM [HRCTSupplierCapacity]', fields='uid,bandwidth')
        self.assertEqual(sorted(r['uid'] for r in rows), sorted(o['uid'] for o in oracle.capacity().values()))


class StreamlitServiceTest(unittest.TestCase):

    def test_streamlit_answers(self):
        with urllib.request.urlopen(STREAMLIT + '/_stcore/health', timeout=30) as response:
            self.assertEqual(response.read().decode().strip(), 'ok')


if __name__ == '__main__':
    unittest.main()
