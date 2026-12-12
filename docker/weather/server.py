"""Weather service for offline runs and tests: replays a recorded Open-Meteo forecast over HTTP.

With a fixed as-of date the application asks this service; with the as-of setting "today" it asks
Open-Meteo, then the US National Weather Service, and falls back to this service. It answers
Open-Meteo's forecast call for the CrunchCo Distribution Center with the
values recorded in open-meteo-harrisburg.json (9 to 16 December 2026). The answer has Open-Meteo's
shape plus "recordedAt" and "asOf" (the day the recording belongs to), so the application labels it
as a recording and keeps its own clock out of it.

    GET /v1/forecast?latitude=40.26407&longitude=-76.79541&hourly=...   the recorded forecast
    GET /health                                                         {"status": "ok", ...}

Every request is logged to standard output (docker compose logs weather). Standard library only.
"""
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

HERE = os.path.dirname(os.path.abspath(__file__))
PORT = int(os.environ.get('PORT', '8080'))
with open(os.path.join(HERE, 'open-meteo-harrisburg.json'), encoding='utf-8') as f:
    RECORDING = json.load(f)
# the recorded request's coordinates: the distribution center
_query = parse_qs(urlparse(RECORDING['request']).query)
SITE = (float(_query['latitude'][0]), float(_query['longitude'][0]))


class Handler(BaseHTTPRequestHandler):
    server_version = 'hrct-weather/0.2'

    def do_GET(self):
        url = urlparse(self.path)
        if url.path == '/health':
            return self.reply(200, {'status': 'ok', 'recordedAt': RECORDING['recordedAt']})
        if url.path != '/v1/forecast':
            return self.reply(404, {'error': True, 'reason': 'Not found: use /v1/forecast or /health'})
        query = parse_qs(url.query)
        try:
            latitude, longitude = float(query['latitude'][0]), float(query['longitude'][0])
        except (KeyError, IndexError, ValueError):
            return self.reply(400, {'error': True, 'reason': 'latitude and longitude are required'})
        if abs(latitude - SITE[0]) > 0.5 or abs(longitude - SITE[1]) > 0.5:
            return self.reply(404, {'error': True, 'reason': 'Only the forecast for %.5f, %.5f is recorded' % SITE})
        body = dict(RECORDING['response'])
        body['recordedAt'] = RECORDING['recordedAt']
        body['asOf'] = RECORDING.get('asOf')
        body['attribution'] = RECORDING['licence']
        return self.reply(200, body)

    def reply(self, status, body):
        data = json.dumps(body).encode('utf-8')
        self.send_response(status)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, fmt, *args):
        sys.stdout.write('%s %s\n' % (self.address_string(), fmt % args))
        sys.stdout.flush()


if __name__ == '__main__':
    print('replaying the forecast recorded at %s on port %d' % (RECORDING['recordedAt'], PORT), flush=True)
    ThreadingHTTPServer(('', PORT), Handler).serve_forever()
