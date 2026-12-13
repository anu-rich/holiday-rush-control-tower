"""The own dataset (data/capacity/productionCapacity.csv) and its generator. No IRIS needed."""
import csv
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'tools'))
import generate_capacity as generator  # noqa: E402
import oracle  # noqa: E402


def committed():
    with open(generator.OUT, encoding='utf-8', newline='') as f:
        return list(csv.DictReader(f))


class GeneratorTest(unittest.TestCase):

    def test_the_committed_file_is_a_fresh_run(self):
        with open(generator.OUT, encoding='utf-8', newline='') as f:
            text = f.read()
        self.assertEqual(generator.as_csv(generator.generate(oracle.contest_folder())), text,
                         'run python3 tools/generate_capacity.py and commit the file')

    def test_header_is_sco_productioncapacity(self):
        with open(generator.OUT, encoding='utf-8', newline='') as f:
            header = next(csv.reader(f))
        self.assertEqual(header, ['uid', 'facilityId', 'productId', 'bandwidth', 'bandwidthUom', 'leadTime',
                                  'leadTimeUom', 'unitCost', 'costCurrency', 'status'])

    def test_rows_follow_the_rules(self):
        sites = {r['PrimaryLocation']: r['ID'] for r in oracle.rows('suppliers.csv')}
        parts = {p for p, r in oracle.products().items() if r['Type'] == 'Part'}
        prices = oracle.unit_costs()
        rows = committed()
        self.assertGreater(len(rows), 30)
        self.assertEqual(len({r['uid'] for r in rows}), len(rows), 'uids are unique')
        for r in rows:
            self.assertIn(r['facilityId'], sites, r['uid'])
            self.assertIn(r['productId'], parts, r['uid'])
            self.assertEqual(r['uid'], 'CAP-%s-%s' % (sites[r['facilityId']], r['productId']))
            spare = int(r['bandwidth'])
            self.assertTrue(spare >= 10 and spare % 10 == 0, r)
            self.assertTrue(2 <= int(r['leadTime']) <= 8, r)
            price = prices[r['productId']]
            self.assertTrue(price * 1.03 - 0.006 <= float(r['unitCost']) <= price * 1.12 + 0.006, r)
            self.assertEqual((r['bandwidthUom'], r['leadTimeUom'], r['costCurrency'], r['status']),
                             ('units per week', 'days', 'USD', 'Confirmed'))

    def test_lead_time_follows_the_distance(self):
        lead = {r['facilityId']: int(r['leadTime']) for r in committed()}
        self.assertEqual(lead['SUP-0001'], 2, 'Hershey, PA is next door')
        self.assertEqual(lead['SUP-0005'], 4, 'Omaha, NE')
        self.assertEqual(lead['SUP-0004'], 7, 'Fresno, CA')

    def test_the_call_sheets_use_the_same_truck_speed(self):
        """The earliest day a shipment can be here follows the rule of the lead times."""
        self.assertEqual((oracle.ROAD_FACTOR, oracle.KM_PER_TRUCK_DAY), (generator.ROAD_FACTOR, generator.KM_PER_TRUCK_DAY))

    def test_check_mode(self):
        self.assertEqual(generator.main(['--check', '--contest', oracle.contest_folder()]), 0)


if __name__ == '__main__':
    unittest.main()
