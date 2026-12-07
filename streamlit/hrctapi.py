"""Connection settings and the two other REST APIs the Streamlit pages use, next to IRIS BI:

  - the Control Tower's own API (/hrct/api/v1): the as-of date, a supplier's call sheet, and closing
    the supplier's SCO issue with Sam's note;
  - SCO's Data API (/api/SC/scdata/v1): the suppliers' ids and names.

Settings (environment): IRIS_URL (default http://webgateway, the Web Gateway inside Docker Compose),
IRIS_NAMESPACE (SC), IRIS_USER and IRIS_PASSWORD (superuser / SYS, the Community Edition default),
PAGE_URL (the address of Sam's page in the browser, for links; default http://localhost:52773).
Standard library only.
"""
import base64
import json
import os
import urllib.error
import urllib.parse
import urllib.request

from irisbi import IrisBI

IRIS_URL = os.environ.get('IRIS_URL', 'http://webgateway').rstrip('/')
NAMESPACE = os.environ.get('IRIS_NAMESPACE', 'SC')
USER = os.environ.get('IRIS_USER', 'superuser')
PASSWORD = os.environ.get('IRIS_PASSWORD', 'SYS')
PAGE_URL = os.environ.get('PAGE_URL', 'http://localhost:52773').rstrip('/')


class APIError(Exception):
    pass


def bi():
    return IrisBI('%s/api/deepsee/v3/%s' % (IRIS_URL, NAMESPACE), USER, PASSWORD)


def _call(method, url, body=None):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(url, data=data, method=method)
    token = base64.b64encode(('%s:%s' % (USER, PASSWORD)).encode()).decode()
    request.add_header('Authorization', 'Basic ' + token)
    if data is not None:
        request.add_header('Content-Type', 'application/json')
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            text = response.read().decode('utf-8', 'replace')
    except urllib.error.HTTPError as error:
        text = error.read().decode('utf-8', 'replace')
        try:
            message = json.loads(text)['error']['message']
        except (ValueError, KeyError, TypeError):
            message = text[:300]
        raise APIError('HTTP %s: %s' % (error.code, message))
    except (urllib.error.URLError, OSError) as error:
        raise APIError(str(error))
    return json.loads(text) if text else None


def app(path, method='GET', body=None):
    """The Control Tower's REST API, e.g. app('as-of')."""
    return _call(method, '%s/hrct/api/v1/%s' % (IRIS_URL, path.lstrip('/')), body)


def call_sheet(supplier_id):
    return app('suppliers/' + urllib.parse.quote(supplier_id, safe=''))


def close_issue(uid, note):
    return app('actions/%s/close' % urllib.parse.quote(uid, safe=''), 'POST', {'note': note})


def suppliers():
    """SCO's Data API: [{uid, name, ...}] of every supplier."""
    answer = _call('GET', '%s/api/%s/scdata/v1/suppliers?pageSize=1000' % (IRIS_URL, NAMESPACE))
    return sorted(answer or [], key=lambda s: s.get('uid', ''))


def carriers():
    """SCO's Data API: [{uid, name, ...}] of every carrier."""
    return _call('GET', '%s/api/%s/scdata/v1/carriers?pageSize=1000' % (IRIS_URL, NAMESPACE)) or []


def products():
    """SCO's Data API: [{uid, name, ...}] of every product and part."""
    return _call('GET', '%s/api/%s/scdata/v1/products?pageSize=1000' % (IRIS_URL, NAMESPACE)) or []
