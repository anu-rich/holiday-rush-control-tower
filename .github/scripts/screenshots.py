"""Screenshots of the running application for docs/ and for checking layouts.

    python3 .github/scripts/screenshots.py OUTPUT_DIR

Needs Playwright with Chromium. Sam's page uses Basic authentication; the IRIS BI pages use the
portal's login form, which is filled in once; the Streamlit app needs no login. The stored forecast
is first switched to the recorded one, so the pictures match the numbers in the README.
"""
import base64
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


def main(out):
    os.makedirs(out, exist_ok=True)
    use_recorded_forecast()
    credentials = {'username': USER, 'password': PASSWORD}
    with sync_playwright() as p:
        browser = p.chromium.launch()
        desktop = browser.new_context(viewport={'width': 1440, 'height': 900}, http_credentials=credentials)
        page = desktop.new_page()
        page.goto(BASE + '/hrct/ui/', wait_until='networkidle')
        page.wait_for_timeout(4000)
        shot(page, out, 'control-tower.png')
        page.goto(BASE + '/hrct/ui/how.html', wait_until='networkidle')
        shot(page, out, 'how.png')
        page.goto(DASHBOARD, wait_until='networkidle')
        portal_login(page)
        page.goto(DASHBOARD, wait_until='networkidle')
        page.wait_for_timeout(10000)
        shot(page, out, 'bi-dashboard.png', full=False)
        # Streamlit scrolls inside the page, so a tall window shows each page whole
        streamlit = browser.new_context(viewport={'width': 1440, 'height': 2300})
        page = streamlit.new_page()
        page.goto(STREAMLIT + '/?supplier=SUP-0002', wait_until='networkidle')
        page.get_by_text('Whom to call').first.wait_for(timeout=120000)
        page.wait_for_timeout(3000)
        shot(page, out, 'streamlit-supplier-call.png')
        page.goto(STREAMLIT + '/dashboards', wait_until='networkidle')
        page.get_by_text('Humidity in the next 48 hours').first.wait_for(timeout=120000)
        page.wait_for_timeout(4000)
        shot(page, out, 'streamlit-dashboard.png')
        phone = browser.new_context(viewport={'width': 390, 'height': 844}, http_credentials=credentials,
                                    device_scale_factor=2, is_mobile=True)
        page = phone.new_page()
        page.goto(BASE + '/hrct/ui/', wait_until='networkidle')
        page.wait_for_timeout(4000)
        shot(page, out, 'control-tower-phone.png')
        browser.close()


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'shots')
