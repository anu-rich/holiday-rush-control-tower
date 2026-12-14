"""What the README, the documents and the pages say: the same thing in every file, the figures of the opening
from the contest files, and no dead link. No IRIS needed."""
import glob
import html
import json
import os
import re
import unittest
import urllib.parse
import xml.etree.ElementTree as ET

import oracle

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')


def read(*path):
    with open(os.path.join(ROOT, *path), encoding='utf-8') as f:
        return f.read()


class SameTextTest(unittest.TestCase):

    def test_the_opening_sentence(self):
        """The README and the cover picture tell the same story under the first sentence."""
        cover = html.unescape(re.search(r'<p>(One call can save Monday: .*?)</p>', read('.github', 'scripts', 'screenshots.py')).group(1))
        self.assertIn('\n' + cover + '\n', read('README.md'))

    def test_the_figures_of_the_opening(self):
        """What the first truck brings, what runs short next, under which condition, and how many trucks are due with it:
        counted again from the contest files."""
        packing = oracle.packing('2026-12-11')
        first = packing['parts'][0]['shipments'][0]
        answer = oracle.what_if('2026-12-11', shipment=first['uid'])
        follow = answer['nextShortage']
        self.assertEqual((first['overdue'], answer['days'][0]['stillBlocked'], follow['shipment']['overdue'], follow['shipDay'],
                          oracle.products()[follow['productId']]['Name']), (True, 0, True, '2026-12-17', 'Gingerbread Cookies (10 ct)'))
        self.assertEqual(len(follow['others']), 8)
        opening = ' '.join(read('README.md').split('\n')[2:4])
        for text in ('%d of the %d store orders due to ship by Monday cannot be packed' % (packing['blocked'], packing['due']),
                     '%d packs of candy canes are missing' % packing['parts'][0]['missing'],
                     'One call can save Monday: an overdue truck with %d packs is %d km away, and with it all %d orders ship.'
                     % (first['units'], round(first['km']), len(answer['days'][0]['ships'])),
                     'if nothing else arrives, by Thursday %d orders wait for gingerbread cookies.' % follow['orders'],
                     'Eight trucks with them are promised by then, and an overdue one is %d km away.' % round(follow['shipment']['km'])):
            self.assertIn(text, opening)

    def test_no_text_promises_more_than_the_data(self):
        """The five zeros hold if nothing else arrives; two calls do not save the week, and nobody is said to be the first."""
        for name in ('README.md', 'docs/TOUR.md', 'docs/INSTALL.md', 'docs/ARCHITECTURE.md', 'docs/REFERENCE.md', 'module.xml', 'web/how.html',
                     'powerbi/README.md', '.github/scripts/screenshots.py', '.github/scripts/video.py'):
            for words in ('save the week', 'saves the week', 'two calls that', 'first entry', 'the only entry'):
                self.assertNotIn(words, read(*name.split('/')), name)

    def test_how_sure_thursday_is(self):
        """docs/TOUR.md: eight more trucks, what each of them does alone, and their suppliers' record."""
        follow = oracle.what_if('2026-12-11', packs=440)['nextShortage']
        early = [t for t in follow['others'] if t['promised'] <= '2026-12-14']
        record = [round(100 * oracle.on_time_by('2026-12-11', t, follow['shipDay'])) for t in early]
        self.assertFalse(any(t['overdue'] for t in follow['others']))
        tour = ' '.join(read('docs', 'TOUR.md').split())
        for text in ('%d more shipments with %s of them are promised by then.' % (len(follow['others']), '{:,.0f}'.format(sum(t['units'] for t in follow['others']))),
                     'Any one of the %d alone gives the five zeros of the last row' % len(follow['others']),
                     'the %d that are promised by Dec 14 come in time in %d to %d %% of cases' % (len(early), min(record), max(record)),
                     'shipment `%s` from North Pole Confections with %d.' % (follow['shipment']['uid'][:8], follow['shipment']['units'])):
            self.assertIn(text, tour)
        for truck in follow['others']:  # alone, beside the 440 candy canes
            alone = oracle.waiting_with('2026-12-11', {'PART001': 440, follow['productId']: truck['units']}, truck['earliest'])
            self.assertEqual(alone, [0, 0, 0, 0, 0], truck['uid'])

    def test_the_figures_of_the_what_if(self):
        """Step 2 of the README and the table in docs/TOUR.md: what ships and what waits for every way out."""
        def of(packs):
            days = oracle.what_if('2026-12-11', packs=packs)['days']
            return len(days[0]['ships']), '{:,.0f}'.format(days[0]['shipsValue']), [day['stillBlocked'] for day in days], days[0]['blocked']
        rows = re.findall(r'^ *\| (none|\d+)[^|]*\| ([^|]+) \| ([\d, ]+) \|$', read('docs', 'TOUR.md'), re.M)
        self.assertEqual([row[0] for row in rows], ['none', '20', '50', '440', '440'])
        both = oracle.what_if('2026-12-11', packs=440)
        self.assertEqual(rows.pop()[2], ', '.join(str(day['stillBlockedWithNext']) for day in both['days']), 'with both trucks')
        self.assertIn('and the truck with %d Gingerbread Cookies' % both['nextShortage']['shipment']['units'], read('docs', 'TOUR.md'))
        follow = both['nextShortage']
        self.assertIn('if nothing else arrives, by Thursday %d orders wait for %d Gingerbread Cookies.' % (follow['orders'], follow['missing']), read('README.md'))
        self.assertIn('%d more shipments with %s are promised by then, and an overdue truck with %d, from %s, is %d km away. With that one too the last row reads 0, 0, 0, 0, 0.' % (
            len(follow['others']), '{:,.0f}'.format(sum(t['units'] for t in follow['others'])), follow['shipment']['units'],
            next(s['Name'] for s in oracle.rows('suppliers.csv') if s['ID'] == follow['shipment']['supplierId']), round(follow['shipment']['km'])), read('README.md'))
        for packs, ships, waiting in rows:
            count, value, still, blocked = of(0 if packs == 'none' else int(packs))
            self.assertEqual([int(n) for n in waiting.split(', ')], still, packs)
            self.assertEqual(ships, 'none of the %d' % blocked if not count else
                             'all %d, USD %s' % (count, value) if count == blocked else '%d of the %d, USD %s' % (count, blocked, value), packs)
        count, value, still, blocked = of(20)
        self.assertIn('Type **20** into the field: %d of the %d ship, USD %s, and %d wait.' % (count, blocked, value, still[0]), read('README.md'))
        count, value, still, blocked = of(50)
        self.assertEqual((count, still[0]), (blocked, 0))
        self.assertIn('Monday is saved, but by Tuesday %d orders wait again.' % still[1], read('README.md'))
        day = oracle.what_if('2026-12-11', packs=10)['days'][0]
        self.assertIn('with 10 packs, %d orders ship and %d that could ship before now waits' % (len(day['ships']), len(day['displaced'])),
                      ' '.join(read('docs', 'TOUR.md').split()))

    def test_the_amount_of_the_first_line(self):
        """Line 1 counts the baskets still to ship, not the whole orders: on Sam's page and on the how page."""
        self.assertIn('"moneyLabel":"baskets still to ship in the store orders that wait"', read('src', 'HRCT', 'Actions.cls'))
        first = re.search(r'<tr><td>1</td>.*?</tr>', read('web', 'how.html')).group(0)
        self.assertTrue(first.endswith('<td>value of the baskets still to ship in the orders that wait for it</td></tr>'), first)

    def test_the_version(self):
        """module.xml (IPM), HRCT.Setup (/health) and the names under which the programs call other servers."""
        version = re.search(r'<Version>(.*?)</Version>', read('module.xml')).group(1)
        self.assertIn('Parameter VERSION = "%s";' % version, read('src', 'HRCT', 'Setup.cls'))
        short = version.rsplit('.', 1)[0]
        for path in (('src', 'HRCT', 'Weather', 'Forecast.cls'), ('python', 'hrct_fetch.py'), ('docker', 'weather', 'server.py')):
            self.assertEqual(re.findall(r"(?:holiday-rush-control-tower|hrct-weather)/([\d.]+)", read(*path)), [short], path[-1])

    def test_the_weather_note_of_the_dashboard(self):
        """The dashboard in dfi/ is the export of what HRCT.BI creates: both say that the weather is a recording."""
        created = json.loads('"%s"' % re.search(r'"note":"((?:[^"\\]|\\.)*)"', read('src', 'HRCT', 'BI.cls')).group(1))
        board = ET.parse(os.path.join(ROOT, 'dfi', 'HRCT-Control_Tower.dashboard.xml'))
        notes = [widget.get('sidebarContent') for widget in board.iter('{http://www.intersystems.com/deepsee/library}widget')
                 if widget.get('showSidebar') == 'true']
        self.assertEqual(notes, [created])
        self.assertTrue(created.startswith('The values are a recording: '), created)
        self.assertIn('>Open-Meteo.com</a>, licensed under <a ', created)


class LinkTest(unittest.TestCase):
    """The README is short and points to docs/: its links, and those of the documents, lead somewhere. Open Exchange shows a copy of
    the README and puts the address of the repository before every relative link, as plain text, wherever the same words stand:
    the README has only full links; they are checked here against the files of this copy."""

    OURS = re.compile(r'https://github\.com/anu-rich/holiday-rush-control-tower/(?:blob|raw)/main/')

    FILES = ['README.md', 'powerbi/README.md', 'data/capacity/README.md', 'data/contest/README.md'] + sorted(
        'docs/' + os.path.basename(path) for path in glob.glob(os.path.join(ROOT, 'docs', '*.md')))

    @staticmethod
    def anchors(name):
        """The anchors GitHub gives the headings of a document."""
        text = re.sub(r'```.*?```', '', read(*name.split('/')), flags=re.S)
        headings = re.findall(r'^#+ +(.*?) *$', text, re.M)
        return {re.sub(r'[^\w\- ]', '', re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', h).lower()).replace(' ', '-') for h in headings}

    def test_relative_links(self):
        checked = 0
        for name in self.FILES:
            text = re.sub(r'```.*?```', '', read(*name.split('/')), flags=re.S)
            for link in re.findall(r'\]\(([^)\s]+)\)', text):
                if name == 'README.md':
                    self.assertRegex(link, r'^(https?://|#)', 'README.md: write it in full, or Open Exchange breaks it')
                ours = self.OURS.match(link)
                if re.match(r'[a-z]+:', link) and not ours:
                    continue
                path, _, anchor = urllib.parse.unquote(self.OURS.sub('', link)).partition('#')
                target = os.path.normpath(os.path.join('' if ours else os.path.dirname(name), path)).replace(os.sep, '/') if path else name
                self.assertTrue(os.path.exists(os.path.join(ROOT, target)), '%s: no file %s' % (name, link))
                if anchor:
                    self.assertIn(anchor, self.anchors(target), '%s: no heading %s' % (name, link))
                checked += 1
        self.assertGreater(checked, 40)

    def test_every_address_is_in_the_table_that_ci_asks(self):
        """CI asks the addresses of the tables in README.md and docs/INSTALL.md (readme-steps.sh); the README's
        are a part of the whole list, and no document names a page that is not in it."""
        def asked(name):
            table = re.search(r'<!-- ci:urls -->(.*?)<!-- /ci:urls -->', read(*name.split('/')), re.S).group(1)
            return set(re.findall(r'http://localhost:[^\s|)<>`]*', table))
        every = asked('docs/INSTALL.md')
        self.assertEqual(len(every), 18)
        self.assertLessEqual(asked('README.md'), every)
        variants = {'http://localhost:8501/?supplier=SUP-0003', 'http://localhost:52773/hrct/api/v1', 'http://localhost:52773'}
        for name in self.FILES:
            for address in re.findall(r'http://localhost:[^\s|)<>`]*', read(*name.split('/'))):
                self.assertIn(address.rstrip('.,;'), every | variants, name)


if __name__ == '__main__':
    unittest.main()
