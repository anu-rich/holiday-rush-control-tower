"""The Streamlit pages, run headless with Streamlit's AppTest against the running Control Tower:

    docker compose exec -T streamlit python -m unittest discover -s tests -v

Each page must render without an exception, with the figures and the decision of the contest data
as of 2026-12-11.
"""
import os
import unittest
from unittest import mock

import streamlit as st
from streamlit.testing.v1 import AppTest

import hrctapi

PAGES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'pages')


def page(name):
    return AppTest.from_file(os.path.join(PAGES, name), default_timeout=180)


def texts(at):
    return ' '.join([m.value for m in at.markdown] + [c.value for c in at.caption] + [s.value for s in at.subheader])


class SupplierCallPageTest(unittest.TestCase):

    def test_golden_oven_bakery(self):
        at = page('supplier_call.py')
        at.query_params['supplier'] = 'SUP-0002'
        at.run()
        self.assertFalse(at.exception, [e.value for e in at.exception])
        self.assertEqual(at.selectbox[0].value, 'SUP-0002')
        metrics = {m.label: m.value for m in at.metric}
        self.assertEqual(metrics['Deliveries to date'], '292')
        self.assertEqual(metrics['More than 8 h late'], '106')
        self.assertEqual(metrics['Purchase orders due Dec 12-18'], '18')
        self.assertEqual(metrics['Value due Dec 12-18'], 'USD 56,785')
        text = texts(at)
        self.assertIn('Call Golden Oven Bakery today', text)
        self.assertIn('call North Pole Confections', text)
        self.assertIn('Who can cover the parts due', text)
        self.assertTrue(at.text_area, 'a note can be written for the SCO issue')
        self.assertIn('Called Golden Oven Bakery about the 18 purchase orders due Dec 12-18.', at.text_area[0].value)
        self.assertIn('Ask about shipment a4d7b9fc too: 430 Candy Canes (12 ct), promised for today', text)
        warnings = ' '.join(w.value for w in at.warning)
        self.assertIn('On the way: shipment a4d7b9fc with 430 Candy Canes (12 ct)', warnings)
        self.assertIn('promised for Dec 11, carrier\'s ETA Dec 13, 98 km (61 miles) from the warehouse', warnings)

    def test_the_first_supplier_is_the_one_that_holds_up_store_orders(self):
        at = page('supplier_call.py')
        at.run()
        self.assertFalse(at.exception, [e.value for e in at.exception])
        self.assertEqual(at.selectbox[0].value, 'SUP-0003', 'Cocoa Ridge Chocolatiers: its overdue truck carries the missing candy canes')

    def test_cocoa_ridge_chocolatiers(self):
        """Under the 20 percent threshold, but 23 store orders wait for its overdue truck: call today."""
        at = page('supplier_call.py')
        at.query_params['supplier'] = 'SUP-0003'
        at.run()
        self.assertFalse(at.exception, [e.value for e in at.exception])
        text = texts(at)
        self.assertIn('Call today', text)
        self.assertNotIn('No call needed', text)
        self.assertIn('Call Cocoa Ridge Chocolatiers today', text)
        self.assertIn('about shipment d9882c88: 440 Candy Canes (12 ct), promised for Dec 9', text)
        self.assertIn('call North Pole Confections', text)
        errors = ' '.join(e.value for e in at.error)
        self.assertIn('Overdue: shipment d9882c88 with 440 Candy Canes (12 ct)', errors)
        self.assertIn('23 store orders due to ship by Monday wait for 50 of them', errors)
        self.assertTrue(at.text_area, 'a note can be written for the SCO issue')
        self.assertIn('Called Cocoa Ridge Chocolatiers about shipment d9882c88 (440 Candy Canes (12 ct), promised for Dec 9). '
                      'If it will not be here by Monday: order from North Pole Confections by Saturday.', at.text_area[0].value)

    def test_north_pole_confections(self):
        """The second call of the day: its overdue truck brings the part that runs short next. Sam's page links here."""
        at = page('supplier_call.py')
        at.query_params['supplier'] = 'SUP-0001'
        at.run()
        self.assertFalse(at.exception, [e.value for e in at.exception])
        text = texts(at)
        self.assertNotIn('No call needed', text)
        self.assertIn('Call today', text)
        self.assertIn('Call North Pole Confections today', text)
        self.assertIn('Call North Pole Confections now about shipment c7ebaac4: 310 Gingerbread Cookies (10 ct), promised for Dec 8, 3 days overdue, '
                      'last position 3 km (2 miles) from the warehouse.', text)
        self.assertIn('Overdue: shipment c7ebaac4 with 310 Gingerbread Cookies (10 ct)', ' '.join(w.value for w in at.warning))
        self.assertIn('This part runs short next: if nothing else arrives, by Thursday 6 store orders wait for 15 of them; '
                      '8 more shipments with 1,520 are promised by then.', ' '.join(w.value for w in at.warning))
        self.assertIn('8 more shipments with 1,520 are promised by Thursday; a call about this one makes sure.', text)
        metrics = {m.label: m.value for m in at.metric}
        self.assertEqual(metrics['Value due Dec 12-18'], 'USD 36,543', 'the same as in the step below it')
        self.assertIn('13 open purchase orders due Dec 12-18 (USD 36,543, 6,230 units)', text)
        self.assertTrue(at.text_area, 'a note can be written for the SCO issue')
        self.assertEqual(at.text_area[0].value, 'Called North Pole Confections about shipment c7ebaac4 (310 Gingerbread Cookies (10 ct), promised for Dec 8). Needed by Thursday if nothing else arrives.')
        calls = [o for o in at.selectbox[0].options if 'call today' in o]
        self.assertEqual(len(calls), 4, at.selectbox[0].options)

    def test_the_note_says_by_when_to_order(self):
        """The last day on which an order to the other supplier still arrives by the ship day: today when that
        is today, and no day when it is too late for the ship day."""
        sheet = hrctapi.call_sheet('SUP-0003')
        backup = sheet['supplier']['blocking'][0]['backup']
        self.assertEqual((backup['orderBy'], backup['orderByName']), ('2026-12-12', 'Saturday'))
        for day, day_name, when in (('2026-12-13', 'Sunday', ' by Sunday'), (sheet['asOf'], 'Friday', ' today'), ('', '', '')):
            backup.update(orderBy=day, orderByName=day_name)
            st.cache_data.clear()
            with mock.patch.object(hrctapi, 'call_sheet', return_value=sheet):
                at = page('supplier_call.py')
                at.query_params['supplier'] = 'SUP-0003'
                at.run()
            self.assertFalse(at.exception, [e.value for e in at.exception])
            note = at.text_area[0].value
            self.assertTrue(note.endswith('If it will not be here by Monday: order from North Pole Confections%s.' % when), note)
        st.cache_data.clear()

    def test_every_supplier(self):
        """Each supplier as Sam's page links to it (?supplier=...)."""
        for supplier in ('SUP-0001', 'SUP-0002', 'SUP-0003', 'SUP-0004', 'SUP-0005', 'SUP-0006'):
            at = page('supplier_call.py')
            at.query_params['supplier'] = supplier
            at.run()
            self.assertFalse(at.exception, (supplier, [e.value for e in at.exception]))
            self.assertEqual(at.selectbox[0].value, supplier)
            self.assertEqual(len(at.selectbox[0].options), 6)
            if supplier == 'SUP-0004':
                self.assertIn('this shipment cannot be here before Dec 16', texts(at), 'its truck is 3,443 km away')
                self.assertNotIn('would cover them', texts(at))
            if supplier == 'SUP-0006':
                self.assertIn('No call needed', texts(at), 'Ribbon & Box Packaging is on time')


class DashboardPageTest(unittest.TestCase):

    def test_control_tower_dashboard(self):
        at = page('dashboards.py')
        at.run()
        self.assertFalse(at.exception, [e.value for e in at.exception])
        self.assertEqual(at.selectbox[0].value, 'HRCT/Control Tower', "the page opens on this application's dashboard")
        self.assertEqual(at.selectbox[0].options[0], 'HRCT/Control Tower', 'listed first')
        self.assertEqual([e.value for e in at.error], [])
        text = texts(at)
        for title in ('Supplier deliveries vs requested', 'Units by days left', 'Units too close to expiry by category',
                      'Late store orders by store and carrier', 'Revenue and demand plan by basket',
                      'Humidity in the next 72 hours'):
            self.assertIn(title, text)
        self.assertIn('Read with Data/GetDashboard', text)
        self.assertIn('Open-Meteo.com', text)
        self.assertIn('The values are a recording', text, 'the note of the humidity widget')

    def test_dashboard_with_a_kpi_widget(self):
        """IRIS's own Ens/Analytics/ActivityVolumeAndDuration dashboard has a widget fed by a KPI."""
        at = page('dashboards.py')
        at.query_params['dashboard'] = 'Ens/Analytics/ActivityVolumeAndDuration'
        at.run()
        self.assertFalse(at.exception, [e.value for e in at.exception])
        self.assertEqual(at.selectbox[0].value, 'Ens/Analytics/ActivityVolumeAndDuration')
        self.assertEqual([e.value for e in at.error], [], 'every widget is drawn without an error')
        self.assertIn('run with Data/KPIExecute', texts(at))

    def test_carrier_filter(self):
        at = page('dashboards.py')
        at.run()
        carrier = next(s for s in at.selectbox if s.label == 'Carrier')
        self.assertIn('UPS', carrier.options)
        carrier.set_value('UPS').run()
        self.assertFalse(at.exception, [e.value for e in at.exception])
        self.assertIn('[Carrier].[H1].[Name].&[UPS]', texts(at))


if __name__ == '__main__':
    unittest.main()
