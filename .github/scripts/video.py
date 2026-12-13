"""Records Sam's Monday morning in the running application as a captioned demo video.

    python3 .github/scripts/video.py OUTPUT_DIR

Needs Playwright with Chromium and ffmpeg. One browser tab walks through Sam's page with its "what if",
the two supplier calls in Streamlit, each closed as an SCO issue with a note, and the IRIS BI dashboard in
Streamlit. Captions are drawn over the page while it is recorded. Playwright's
recording is then encoded as H.264 MP4, 1280x720, no audio, low frame rate; the script fails if the
video is longer than 5 minutes or larger than 9 MB.
"""
import base64
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.request

from playwright.sync_api import sync_playwright

BASE = os.environ.get('BASE_URL', 'http://localhost:52773').rstrip('/')
STREAMLIT = os.environ.get('STREAMLIT_URL', 'http://localhost:8501').rstrip('/')
USER = os.environ.get('IRIS_USER', 'superuser')
PASSWORD = os.environ.get('IRIS_PASSWORD', 'SYS')
SIZE = {'width': 1280, 'height': 720}
MAX_BYTES = 9 * 1024 * 1024
MAX_SECONDS = 300
NAME = 'holiday-rush-control-tower-demo.mp4'

CAPTION_JS = """(text) => {
  let box = document.getElementById('demo-caption');
  if (!box) {
    box = document.createElement('div');
    box.id = 'demo-caption';
    box.setAttribute('aria-hidden', 'true');
    box.style.cssText = 'position:fixed;left:50%;bottom:22px;transform:translateX(-50%);max-width:1120px;' +
      'background:rgba(17,24,39,0.90);color:#fff;font:600 21px/1.38 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;' +
      'padding:12px 22px;border-radius:10px;z-index:2147483647;text-align:center;pointer-events:none;' +
      'box-shadow:0 4px 18px rgba(0,0,0,0.25)';
    document.body.appendChild(box);
  }
  box.textContent = text;
  box.style.display = text ? 'block' : 'none';
}"""


def api(method, path, body=None):
    request = urllib.request.Request(BASE + path, data=json.dumps(body).encode() if body is not None else b'' if method == 'POST' else None,
                                     method=method)
    request.add_header('Authorization', 'Basic ' + base64.b64encode(f'{USER}:{PASSWORD}'.encode()).decode())
    request.add_header('Content-Type', 'application/json')
    with urllib.request.urlopen(request, timeout=180) as response:
        return json.loads(response.read().decode())


class Film:
    """The recorded tab, with captions and pauses."""

    def __init__(self, page):
        self.page = page
        self.start = time.monotonic()

    def caption(self, text, seconds=0.0):
        self.page.evaluate(CAPTION_JS, text)
        print('%6.1f s  %s' % (time.monotonic() - self.start, text), flush=True)
        if seconds:
            self.wait(seconds)

    def wait(self, seconds):
        self.page.wait_for_timeout(int(seconds * 1000))

    def scroll_to(self, locator, block='start'):
        locator.first.evaluate("(el, block) => el.scrollIntoView({behavior: 'smooth', block: block})", block)
        self.wait(1.2)

    def show(self, locator, text, seconds, block='start'):
        """Caption first, then scroll to what it is about, then let it be read."""
        self.caption(text)
        self.scroll_to(locator, block)
        self.wait(seconds)

    def close_issue(self, text, addition):
        """Sam adds to the note of the call sheet and closes the SCO issue with it."""
        note = self.page.locator('textarea').first
        self.show(note, text, 1, 'center')
        note.click()
        self.page.keyboard.press('End')
        self.page.keyboard.type(' ' + addition, delay=35)
        self.page.keyboard.press('Control+Enter')
        self.wait(2)
        self.page.get_by_role('button', name='Close the SCO issue with this note').click()
        self.page.get_by_text('is closed with your note').first.wait_for(timeout=120000)

    def goto(self, url, ready):
        self.page.goto(url, wait_until='domcontentloaded')
        ready.first.wait_for(timeout=180000)
        self.wait(1.0)


def warm_up(browser):
    """Open the Streamlit pages once outside the recording, so that the recorded visits find the
    server and its caches ready instead of showing a loading page."""
    context = browser.new_context(viewport=SIZE)
    page = context.new_page()
    for url, ready in ((STREAMLIT + '/?supplier=SUP-0003', 'Whom to call'),
                       (STREAMLIT + '/dashboards', 'Humidity in the next 72 hours')):
        page.goto(url, wait_until='domcontentloaded')
        page.get_by_text(ready).first.wait_for(timeout=180000)
        page.wait_for_timeout(3000)
    context.close()


def record(out):
    raw = os.path.join(out, 'raw')
    os.makedirs(raw, exist_ok=True)
    # the recorded forecast, so the humidity line reads as in the README
    print('forecast:', api('POST', '/hrct/api/v1/weather/refresh?source=recorded')['source'])
    with sync_playwright() as p:
        browser = p.chromium.launch()
        warm_up(browser)
        context = browser.new_context(viewport=SIZE, record_video_dir=raw, record_video_size=SIZE,
                                      http_credentials={'username': USER, 'password': PASSWORD})
        page = context.new_page()
        film = Film(page)

        # 1. Sam's page
        film.goto(BASE + '/hrct/ui/', page.locator('#lines li'))
        page.locator('#whatif').wait_for(state='visible', timeout=60000)
        film.caption('23 of the 140 store orders due to ship by Monday cannot be packed: 50 packs of candy canes are missing.', 8)
        film.caption('Sam, the warehouse manager, sees it in the first sentence, with the trucks that can still bring the missing packs and, as the last resort, another supplier.', 8)
        film.caption('What if the overdue truck arrives? All 23 orders ship by Monday. By Thursday the next part runs short: 6 orders wait for gingerbread cookies.', 9)
        film.caption('A second overdue truck brings them, 3 km away. If both trucks arrive, no order waits on any of the five ship days.', 9)
        packs = page.locator('#packs')
        packs.click()
        packs.press('Control+A')
        page.keyboard.type('20', delay=250)
        page.get_by_text('10 of the 23 waiting orders ship by Monday').first.wait_for(timeout=30000)
        film.caption('Only 20 packs? 10 of the 23 orders ship, and 13 wait. The table counts them for the next five ship days.', 9)
        page.get_by_role('button', name='North Pole Confections: 50').click()
        page.get_by_text('by Tuesday 5 orders wait').first.wait_for(timeout=30000)
        film.caption('The last resort, 50 packs from another supplier, saves Monday only: by Tuesday 5 orders wait again.', 8)
        film.show(page.locator('#tiles'), 'Five figures for Friday, Dec 11: suppliers, expiring stock, the orders due, revenue against plan, damp air.', 7)
        film.show(page.locator('#h-today'), '"Today" starts with what stops today\'s baskets. Every line is an issue in Supply Chain Orchestrator.', 7)
        blocked = page.locator('li.line').first
        film.show(blocked, 'Line 1: one truck with 440 packs is overdue and 55 km away: call them first. The next, with 430, is promised for today. Last resort: order 50 elsewhere by Saturday.', 11, 'center')

        # 2. The supplier call in Streamlit
        blocked.locator('a.call-link').click()
        page.get_by_text('Whom to call').first.wait_for(timeout=180000)
        film.wait(1.5)
        film.caption('The supplier call for Cocoa Ridge Chocolatiers: IRIS BI cubes read live through the IRIS BI REST API, in Streamlit.', 8)
        film.show(page.get_by_text('Late deliveries').first, 'Its record is good: one delivery in ten was late. Today the call is about one truck.', 8)
        film.show(page.get_by_text('Whom to call').first, 'The decision: call Cocoa Ridge about the truck now; if it will not be here by Monday, order from North Pole Confections by Saturday.', 10)
        film.close_issue('Sam writes down what was agreed and closes the SCO issue with this note.',
                         'The truck arrives Saturday at 10:00; no order with North Pole needed.')
        film.show(page.get_by_text('is closed with your note'), 'SCO keeps the note as the issue\'s resolution.', 5, 'center')

        # 3. The second call, about the part that runs short next
        film.goto(BASE + '/hrct/ui/', page.locator('#lines li'))
        page.locator('#whatif').wait_for(state='visible', timeout=60000)
        film.caption('The second call: the truck with the gingerbread cookies.', 4)
        page.locator('#whatif-next a').click()
        page.get_by_text('Call North Pole Confections today').first.wait_for(timeout=180000)
        film.wait(1.5)
        film.caption('North Pole Confections is on time with 94 percent of its deliveries. The reason to call is its overdue truck: Thursday\'s orders need the cookies.', 9)
        film.close_issue('This call is an SCO issue too, closed the same way.', 'It unloads this afternoon.')
        film.wait(2)

        # 4. Back on Sam's page
        film.goto(BASE + '/hrct/ui/', page.locator('#lines li'))
        handled = page.locator('#handled-box')
        handled.wait_for(state='visible', timeout=60000)
        handled.locator('summary').click()
        film.show(handled, 'Back on Sam\'s page, both calls have moved to "Handled today", with their notes.', 8, 'center')

        # 5. The IRIS BI dashboard in Streamlit, with its filter control
        film.goto(STREAMLIT + '/dashboards', page.get_by_text('Humidity in the next 72 hours'))
        film.wait(2)
        film.caption('The IRIS BI dashboard, drawn in Streamlit from its own definition through the same REST API.', 9)
        film.show(page.get_by_text('Late store orders by store and carrier').first,
                  'Its Carrier filter runs on the server: the late store orders that UPS still has, by store.', 1)
        box = page.locator('[data-testid="stSelectbox"]', has_text='Carrier').first
        box.locator('[data-baseweb="select"]').first.click()
        page.get_by_role('option', name='UPS', exact=True).click()
        film.wait(8)
        film.caption('Two calls about two trucks can save the week. Golden Oven Bakery and Prairie Crunch Snacks are next, about the orders due in the next 7 days.', 9)
        film.caption('Recorded automatically from the running application; captions instead of a voice.', 6)
        film.caption('', 1)
        video = page.video.path()
        context.close()
        browser.close()
    return video


def encode(source, target):
    for crf in (30, 33, 36):
        subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', source,
                        '-vf', 'fps=12,scale=1280:720:flags=lanczos,format=yuv420p',
                        '-c:v', 'libx264', '-preset', 'slow', '-crf', str(crf), '-an', '-movflags', '+faststart', target],
                       check=True)
        if os.path.getsize(target) <= MAX_BYTES:
            return crf
    return crf


def probe(path):
    answer = subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration:stream=codec_name,width,height,r_frame_rate',
                             '-of', 'json', path], check=True, capture_output=True, text=True).stdout
    return json.loads(answer)


def frames(video, seconds, folder):
    """Stills of the encoded video at fixed points, to check the captions without playing it."""
    os.makedirs(folder, exist_ok=True)
    for share in (0.02, 0.07, 0.14, 0.19, 0.24, 0.30, 0.39, 0.47, 0.54, 0.64, 0.68, 0.74, 0.79, 0.90):
        at = seconds * share
        subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-ss', '%.1f' % at, '-i', video, '-frames:v', '1',
                        os.path.join(folder, 'frame-%05.1fs.png' % at)], check=True)


def main(out):
    os.makedirs(out, exist_ok=True)
    raw = record(out)
    target = os.path.join(out, NAME)
    crf = encode(raw, target)
    info = probe(target)
    seconds = float(info['format']['duration'])
    frames(target, seconds, os.path.join(out, 'frames'))
    size = os.path.getsize(target)
    stream = info['streams'][0]
    summary = {'file': NAME, 'seconds': round(seconds, 1), 'bytes': size, 'crf': crf, 'codec': stream.get('codec_name'),
               'width': stream.get('width'), 'height': stream.get('height'), 'frameRate': stream.get('r_frame_rate'),
               'streams': len(info['streams'])}
    print(json.dumps(summary))
    with open(os.path.join(out, 'video.json'), 'w') as f:
        json.dump(summary, f, indent=1)
    shutil.rmtree(os.path.join(out, 'raw'), ignore_errors=True)
    problems = []
    if seconds > MAX_SECONDS:
        problems.append('longer than 5 minutes')
    if size > MAX_BYTES:
        problems.append('larger than 9 MB')
    if (stream.get('codec_name'), stream.get('width'), stream.get('height')) != ('h264', 1280, 720) or len(info['streams']) != 1:
        problems.append('not a single H.264 1280x720 video stream')
    if problems:
        sys.exit('video: ' + ', '.join(problems))


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'video')
