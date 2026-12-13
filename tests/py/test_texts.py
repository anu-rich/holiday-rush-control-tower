"""Sentences that stand in more than one file say the same thing. No IRIS needed."""
import html
import os
import re
import unittest

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')


def read(*path):
    with open(os.path.join(ROOT, *path), encoding='utf-8') as f:
        return f.read()


class SameTextTest(unittest.TestCase):

    def test_the_opening_sentence(self):
        """The README and the cover picture open with the same sentence: the trucks bring the missing packs,
        not the orders."""
        cover = html.unescape(re.search(r'<p>(Control Tower .*?)</p>', read('.github', 'scripts', 'screenshots.py')).group(1))
        self.assertIn('which trucks can still bring the missing packs', cover)
        self.assertIn('\n' + cover + '\n', read('README.md'))

    def test_the_amount_of_the_first_line(self):
        """Line 1 counts the baskets still to ship, not the whole orders: on Sam's page and on the how page."""
        self.assertIn('"moneyLabel":"baskets still to ship in the store orders that wait"', read('src', 'HRCT', 'Actions.cls'))
        first = re.search(r'<tr><td>1</td>.*?</tr>', read('web', 'how.html')).group(0)
        self.assertTrue(first.endswith('<td>value of the baskets still to ship in the orders that wait for it</td></tr>'), first)


if __name__ == '__main__':
    unittest.main()
