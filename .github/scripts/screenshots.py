"""Screenshots of the running application for docs/ and for checking layouts.

    python3 .github/scripts/screenshots.py OUTPUT_DIR

Needs Playwright with Chromium. Sam's page uses Basic authentication; the IRIS BI pages use the
portal's login form, which is filled in once; the Streamlit app needs no login. The stored forecast
is first switched to the recorded one, so the pictures match the numbers in the README. The last
picture is the cover (1280 x 640): the logo, the page's first sentence and the top of the page.
"""
import base64
import html
import json
import os
import sys
import urllib.request

from playwright.sync_api import sync_playwright

BASE = os.environ.get('BASE_URL', 'http://localhost:52773').rstrip('/')
USER = os.environ.get('IRIS_USER', 'superuser')
PASSWORD = os.environ.get('IRIS_PASSWORD', 'SYS')
DASHBOARD = BASE + '/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=HRCT/Control%20Tower.dashboard'
STREAMLIT = os.environ.get('STREAMLIT_URL', 'http://localhost:8501').rstrip('/')


def portal_login(page):
    """Fill in the IRIS login form when the portal shows it."""
    if page.locator('input[name="IRISUsername"]').count():
        page.fill('input[name="IRISUsername"]', USER)
        page.fill('input[name="IRISPassword"]', PASSWORD)
        page.press('input[name="IRISPassword"]', 'Enter')
        page.wait_for_load_state('networkidle')


def shot(page, out, name, full=True):
    path = os.path.join(out, name)
    page.screenshot(path=path, full_page=full)
    print('saved', path)


def use_recorded_forecast():
    request = urllib.request.Request(BASE + '/hrct/api/v1/weather/refresh?source=recorded', data=b'', method='POST')
    token = base64.b64encode(f'{USER}:{PASSWORD}'.encode()).decode()
    request.add_header('Authorization', 'Basic ' + token)
    with urllib.request.urlopen(request, timeout=120) as response:
        print('forecast:', response.status)


COVER = '''<!doctype html><html><head><meta charset="utf-8"><style>
body { margin: 0; width: 1280px; height: 640px; overflow: hidden; background: #f6f7f9; color: #1b2230; position: relative;
  font-family: Inter, system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; }
.left { position: absolute; left: 56px; top: 52px; width: 520px; }
.left img { width: 400px; display: block; }
h1 { font-size: 33px; line-height: 1.22; margin: 44px 0 18px; letter-spacing: -0.01em; }
p { font-size: 20px; line-height: 1.45; color: #5d6676; margin: 0; }
.shot { position: absolute; left: 632px; top: 52px; width: 960px; border: 1px solid #dfe3ea; border-radius: 10px;
  box-shadow: 0 14px 44px rgba(27, 34, 48, 0.18); }
.foot { position: absolute; left: 56px; bottom: 40px; font-size: 16px; color: #5d6676; }
</style></head><body>
<div class="left"><img alt="" src="data:image/svg+xml;base64,%(logo)s"><h1>%(headline)s</h1>
<p>One call can save Monday: an overdue truck with 440 packs is 55 km away, and with it all 23 orders ship. Control Tower also looks ahead: if nothing else arrives, by Thursday 6 orders wait for gingerbread cookies. Eight trucks with them are promised by then, and an overdue one is 3 km away.</p></div>
<img class="shot" alt="" src="data:image/png;base64,%(shot)s">
<div class="foot">An application for InterSystems Supply Chain Orchestrator</div>
</body></html>'''


def what_if(page, out, name):
    """For checking: the what-if under the first sentence as it opens (the truck it names), with no, one, some
    and all packs, the list of orders, and the last of the five ship days. The sentences go to the log. The
    number is typed as a person does, digit by digit, and must stand as typed."""
    box = page.locator('#headline-box')
    field = page.locator('#packs')

    def type_packs(packs):
        field.click()
        field.press('Control+A')
        field.press_sequentially(packs, delay=300)
        page.wait_for_timeout(1000)
        assert field.input_value() == packs, 'typed %s, the field says %s' % (packs, field.input_value())

    def picture(state):
        page.wait_for_timeout(1200)
        box.screenshot(path=os.path.join(out, 'whatif-%s-%s.png' % (name, state)))
        print('what-if %s %s: %s | %s' % (name, state, page.inner_text('#whatif-answer'), page.inner_text('#whatif-next')))
    picture('opens')
    page.get_by_role('button', name='Fri 18').click()
    page.locator('#whatif-summary').click()
    picture('opens-friday-list')
    page.locator('#whatif-summary').click()
    page.get_by_role('button', name='Mon 14').click()
    for packs in ('0', '1', '20', '50'):
        type_packs(packs)
        picture(packs)
    type_packs('20')
    assert page.inner_text('#whatif-answer').startswith('10 of the 23 waiting orders ship'), page.inner_text('#whatif-answer')
    page.locator('#whatif-summary').click()
    picture('20-list')


def headline():
    request = urllib.request.Request(BASE + '/hrct/api/v1/today')
    token = base64.b64encode(f'{USER}:{PASSWORD}'.encode()).decode()
    request.add_header('Authorization', 'Basic ' + token)
    with urllib.request.urlopen(request, timeout=180) as response:
        return json.load(response)['headline']


def cover(browser, out, top):
    """docs/cover.png from the logo, the page's own first sentence and the picture of the top of the page."""
    repo = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
    with open(os.path.join(repo, 'docs', 'logo.svg'), 'rb') as f:
        logo = base64.b64encode(f.read()).decode()
    with open(top, 'rb') as f:
        picture = base64.b64encode(f.read()).decode()
    page = browser.new_context(viewport={'width': 1280, 'height': 640}).new_page()
    page.set_content(COVER % {'logo': logo, 'headline': html.escape(headline()), 'shot': picture}, wait_until='load')
    page.wait_for_timeout(500)
    shot(page, out, 'cover.png', full=False)


def main(out):
    os.makedirs(out, exist_ok=True)
    use_recorded_forecast()
    credentials = {'username': USER, 'password': PASSWORD}
    with sync_playwright() as p:
        browser = p.chromium.launch()
        desktop = browser.new_context(viewport={'width': 1440, 'height': 900}, http_credentials=credentials)
        page = desktop.new_page()
        page.goto(BASE + '/hrct/ui/', wait_until='networkidle')
        page.locator('#lines li').first.wait_for(timeout=120000)
        page.wait_for_timeout(4000)
        # the README shows the top of the page: the first sentence, the five figures, the first lines
        page.screenshot(path=os.path.join(out, 'control-tower.png'), full_page=True, clip={'x': 0, 'y': 0, 'width': 1440, 'height': 1180})
        print('saved', os.path.join(out, 'control-tower.png'))
        shot(page, out, 'control-tower-full.png')
        cover(browser, out, os.path.join(out, 'control-tower.png'))
        what_if(page, out, 'wide')
        page.goto(BASE + '/hrct/ui/how.html', wait_until='networkidle')
        shot(page, out, 'how.png')
        page.goto(DASHBOARD, wait_until='networkidle')
        portal_login(page)
        page.goto(DASHBOARD, wait_until='networkidle')
        page.wait_for_timeout(10000)
        shot(page, out, 'bi-dashboard.png', full=False)  # for checking only: not in the README
        # Streamlit scrolls inside the page, so a tall window shows each page whole
        streamlit = browser.new_context(viewport={'width': 1440, 'height': 2300})
        page = streamlit.new_page()
        page.goto(STREAMLIT + '/?supplier=SUP-0003', wait_until='networkidle')
        page.get_by_text('Whom to call').first.wait_for(timeout=120000)
        page.wait_for_timeout(3000)
        shot(page, out, 'streamlit-supplier-call.png')
        page.goto(STREAMLIT + '/?supplier=SUP-0001', wait_until='networkidle')  # the truck with the part that runs short next
        page.get_by_text('Whom to call').first.wait_for(timeout=120000)
        page.wait_for_timeout(3000)
        shot(page, out, 'streamlit-second-call.png')
        page.goto(STREAMLIT + '/dashboards', wait_until='networkidle')
        page.get_by_text('Humidity in the next 72 hours').first.wait_for(timeout=120000)
        page.wait_for_timeout(4000)
        shot(page, out, 'streamlit-dashboard.png')
        phone = browser.new_context(viewport={'width': 390, 'height': 844}, http_credentials=credentials,
                                    device_scale_factor=2, is_mobile=True)
        page = phone.new_page()
        page.goto(BASE + '/hrct/ui/', wait_until='networkidle')
        page.wait_for_timeout(4000)
        shot(page, out, 'control-tower-phone.png')
        what_if(page, out, 'phone')
        dark = browser.new_context(viewport={'width': 1024, 'height': 768}, http_credentials=credentials, color_scheme='dark')
        page = dark.new_page()
        page.goto(BASE + '/hrct/ui/', wait_until='networkidle')
        page.wait_for_timeout(4000)
        shot(page, out, 'control-tower-dark.png', full=False)
        browser.close()


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'shots')
