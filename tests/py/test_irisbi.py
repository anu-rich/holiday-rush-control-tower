"""The IRIS BI REST client of the Streamlit app (streamlit/irisbi.py) on answers of the shapes the IRIS
2026.1 documentation shows. No IRIS needed."""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'streamlit'))
import irisbi  # noqa: E402


def cell(value):
    return {'ValueLogical': value, 'Format': '', 'ValueFormatted': str(value)}


class AnswerShapesTest(unittest.TestCase):

    def test_mdx_answer(self):
        answer = {'Info': {'Error': '', 'MDXText': 'SELECT ...', 'Cube': 'HRCTLotExpiry'},
                  'Result': {'Axes': [
                      {'Tuples': [{'Members': [{'Name': 'Quantity'}]}]},
                      {'Tuples': [{'Members': [{'Name': 'expired'}], 'MemberInfo': [{'levelName': 'Range'}]},
                                  {'Members': [{'Name': '1 to 21 days'}], 'MemberInfo': [{'levelName': 'Range'}]}]}],
                      'CellData': [cell(5091), cell('')]}}
        table = irisbi.to_table(answer)
        self.assertEqual(table.columns, ['Quantity'])
        self.assertEqual(table.rows, [('expired',), ('1 to 21 days',)])
        self.assertEqual(table.values, [[5091], [None]])
        self.assertEqual(table.row_levels, ['Range'])
        self.assertEqual(table.cell('expired', 'Quantity'), 5091)

    def test_empty_mdx_answer(self):
        answer = {'Result': {'Axes': [{'Tuples': [{'Members': []}]}, {'Tuples': [{'Members': []}]}],
                             'CellData': [cell('')]}}
        self.assertTrue(irisbi.to_table(answer).empty)

    def test_kpi_answer(self):
        answer = {'Info': {'Error': '', 'KpiName': 'DemoMDX'},
                  'Result': {'Properties': [{'name': 'AvgTestScore', 'caption': 'Average score', 'columnNo': 2},
                                            {'name': 'PatCount', 'caption': 'Patients', 'columnNo': 1}],
                             'Series': [{'PatCount': 482, 'AvgTestScore': 73.6, 'seriesName': 'Cedar Falls'},
                                        {'PatCount': 473, 'AvgTestScore': 74.5, 'seriesName': 'Centerville'}]}}
        table = irisbi.kpi_table(answer, 'DemoMDX')
        self.assertEqual(table.columns, ['Patients', 'Average score'], 'in column order')
        self.assertEqual(table.rows, [('Cedar Falls',), ('Centerville',)])
        self.assertEqual(table.values, [[482, 73.6], [473, 74.5]])
        self.assertEqual(table.mdx, 'KPI DemoMDX')
        self.assertTrue(irisbi.kpi_table({'Result': {'Properties': [], 'Series': []}}).empty)

    def test_kpi_filters(self):
        self.assertEqual(irisbi._kpi_filter('[aged].[h1].[age group].&[0 to 29]'),
                         {'name': '[aged].[h1].[age group]', 'value': '&[0 to 29]'})
        self.assertEqual(irisbi._kpi_filter(('Period', 'Minute')), {'name': 'Period', 'value': 'Minute'})
        self.assertEqual(irisbi._pairs(['[Carrier].[H1].[Name].&[UPS]', ('Period', 'Minute')]),
                         [('[Carrier].[H1].[Name]', '&[UPS]'), ('Period', 'Minute')])

    def test_error_in_info(self):
        bi = irisbi.IrisBI('http://localhost:1', 'u', 'p')
        bi.call = lambda *args, **kwargs: (_ for _ in ()).throw(irisbi.BIError('x'))
        with self.assertRaises(irisbi.BIError):
            bi.kpi('Nope')


class WidgetKindTest(unittest.TestCase):

    def widget(self, source, mdx=''):
        return irisbi.Widget(name='w', title='w', subtype='barChart', data_source=source, base_mdx=mdx)

    def test_kinds(self):
        self.assertEqual(self.widget('HRCT/Units by days left.pivot').kind, 'pivot')
        self.assertEqual(self.widget('Some Folder/Old pivot').kind, 'pivot', 'no extension: a pivot table')
        self.assertEqual(self.widget('Ens/Analytics/Volume.kpi').kind, 'kpi')
        self.assertEqual(self.widget('Sales.metric').kind, 'other')
        self.assertEqual(self.widget('').kind, 'other')

    def test_names_and_filter_sources(self):
        kpi = self.widget('Ens/Analytics/Volume.kpi')
        self.assertEqual((kpi.source_name, kpi.filter_source), ('Ens/Analytics/Volume', 'Ens/Analytics/Volume.kpi'))
        pivot = self.widget('HRCT/Late store orders by store and carrier.pivot',
                            'SELECT NON EMPTY [Carrier].[H1].[Name].Members ON 0 FROM [HRCTStoreOrderRisk] %FILTER x')
        self.assertEqual(pivot.filter_source, 'HRCTStoreOrderRisk')

    def test_other_widgets_are_not_run(self):
        with self.assertRaises(irisbi.BIError):
            irisbi.IrisBI('http://localhost:1', 'u', 'p').run_widget(self.widget('Sales.metric'))


if __name__ == '__main__':
    unittest.main()
