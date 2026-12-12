// Sam's page: reads the application's REST API (same web application, same login) and renders the
// headline, the five tiles and the action list. Closing a line posts the note; the server closes the SCO issue.
'use strict';

const API = '../api/v1/';
const fmt = new Intl.NumberFormat('en-US');
const fmt1 = new Intl.NumberFormat('en-US', { minimumFractionDigits: 1, maximumFractionDigits: 1 });
const usd = new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD', maximumFractionDigits: 0 });

function api(path, options) {
  const init = Object.assign({ credentials: 'same-origin', headers: { Accept: 'application/json' } }, options || {});
  return fetch(API + path, init).then((r) => r.text().then((text) => {
    let body = null;
    try { body = text ? JSON.parse(text) : null; } catch (e) { body = { error: { message: text } }; }
    if (!r.ok) throw new Error((body && body.error && body.error.message) || (r.status + ' ' + r.statusText));
    return body;
  }));
}

function el(tag, attrs, children) {
  const node = document.createElement(tag);
  Object.entries(attrs || {}).forEach(([k, v]) => {
    if (k === 'class') node.className = v;
    else if (k === 'text') node.textContent = v;
    else node.setAttribute(k, v);
  });
  (children || []).forEach((c) => node.append(c));
  return node;
}

function showError(e) {
  const p = document.getElementById('error');
  p.textContent = String((e && e.message) || e);
  p.hidden = false;
}

const STATUS_TEXT = { act: 'Act', watch: 'Watch', ok: 'OK' };

function tileValue(t) {
  if (t.value === '' || t.value === null || t.value === undefined) return '–';
  if (t.unit === 'USD') return usd.format(t.value);
  if (t.unit === '%') return fmt1.format(t.value);
  return fmt.format(t.value);
}

function bars(t) {
  const max = Math.max(1, ...t.bars.map((b) => Number(b.value) || 0));
  const box = el('div', { class: 'bars', role: 'img', 'aria-label': t.barsLabel || '' });
  t.bars.forEach((b) => {
    const v = Number(b.value) || 0;
    const fill = el('div', { class: 'fill' + (b.flag ? ' flag' : ''), title: b.note || '' });
    fill.style.width = Math.max(1.5, (100 * v) / max) + '%';
    const unit = t.barsUnit || t.unit;
    const shown = unit === '%' ? fmt1.format(v) : (unit === 'USD' ? usd.format(v) : fmt.format(v));
    box.append(el('span', { class: 'name', title: b.label, text: b.label }), el('div', { class: 'track' }, [fill]),
      el('span', { class: 'num', title: b.note || '', text: shown }));
  });
  return box;
}

function sparkline(t) {
  const points = t.series || [];
  const ns = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(ns, 'svg');
  svg.setAttribute('class', 'spark');
  svg.setAttribute('viewBox', '0 0 200 70');
  svg.setAttribute('preserveAspectRatio', 'none');
  svg.setAttribute('role', 'img');
  svg.setAttribute('aria-label', (t.seriesLabel || 'Relative humidity') + ': ' + (points.length ? 'from ' + points[0].t + ' to ' + points[points.length - 1].t : 'no data'));
  if (!points.length) return svg;
  const x = (i) => (points.length === 1 ? 0 : (200 * i) / (points.length - 1));
  const y = (v) => 66 - (62 * Math.max(0, Math.min(100, v))) / 100;
  const path = points.map((p, i) => x(i).toFixed(1) + ',' + y(p.value).toFixed(1)).join(' ');
  const area = document.createElementNS(ns, 'polygon');
  area.setAttribute('class', 'area');
  area.setAttribute('points', '0,66 ' + path + ' 200,66');
  const line = document.createElementNS(ns, 'polyline');
  line.setAttribute('class', 'line');
  line.setAttribute('points', path);
  const limit = document.createElementNS(ns, 'line');
  limit.setAttribute('class', 'limit');
  limit.setAttribute('x1', '0'); limit.setAttribute('x2', '200');
  limit.setAttribute('y1', y(t.threshold || 85)); limit.setAttribute('y2', y(t.threshold || 85));
  const label = document.createElementNS(ns, 'text');
  label.setAttribute('x', '2'); label.setAttribute('y', y(t.threshold || 85) - 2);
  label.textContent = (t.threshold || 85) + '%';
  svg.append(area, line, limit, label);
  return svg;
}

function attribution(t) {
  const p = el('p', { class: 'attribution' }, ['Weather data by ',
    el('a', { href: 'https://open-meteo.com/', text: 'Open-Meteo.com' }), ', ',
    el('a', { href: 'https://creativecommons.org/licenses/by/4.0/', text: 'CC BY 4.0' })]);
  if (t.figures && t.figures.source === 'nws') {
    p.append('; this forecast: ', el('a', { href: 'https://www.weather.gov/documentation/services-web-api', text: 'US National Weather Service' }));
  }
  return p;
}

function renderTiles(data, kpis) {
  const box = document.getElementById('tiles');
  const template = document.getElementById('tile-template');
  box.textContent = '';
  data.tiles.forEach((t) => {
    const node = template.content.firstElementChild.cloneNode(true);
    node.classList.add(t.status);
    node.id = 'tile-' + t.id;
    node.querySelector('.tile-title').textContent = t.title;
    const status = node.querySelector('.status');
    status.textContent = STATUS_TEXT[t.status] || '';
    status.classList.add(t.status);
    node.querySelector('.big').textContent = tileValue(t);
    node.querySelector('.unit').textContent = t.unit === 'USD' ? '' : t.unit;
    node.querySelector('.label').textContent = t.label;
    const chart = node.querySelector('.chart');
    if (t.bars && t.bars.length) {
      // the bars can show another measure than the big number: say which
      if (t.barsLabel) chart.append(el('p', { class: 'bars-label', text: t.barsLabel }));
      chart.append(bars(t));
    }
    if (t.series) chart.append(sparkline(t));
    node.querySelector('.detail').textContent = t.detail;
    if (t.id === 'humidity') node.querySelector('.detail').after(attribution(t));
    const k = kpis[t.kpi];
    const kpi = node.querySelector('.kpi');
    kpi.textContent = 'SCO KPI: ' + (t.kpiLabel || t.kpi) + ': ' + (k === undefined ? '…' : k);
    kpi.title = 'SCO Business KPI ' + t.kpi;
    const how = node.querySelector('.how');
    how.href = t.how;
    box.append(node);
  });
  box.setAttribute('aria-busy', 'false');
}

function kpiText(entry) {
  if (!entry || entry.value === undefined || entry.value === '') return 'no value';
  const d = entry.details || {};
  if (d.rawValue !== undefined && d.baseValue !== undefined) return entry.value + ' % (' + fmt.format(d.rawValue) + ' of ' + fmt.format(d.baseValue) + ')';
  return fmt.format(entry.value);
}

function closeForm(line, item) {
  const form = el('form', { class: 'close-form' });
  const id = 'note-' + line.rank;
  const area = el('textarea', { id: id, required: 'required', maxlength: '2000', placeholder: 'What was done, by whom, what happens next' });
  const save = el('button', { type: 'submit', text: 'Close the SCO issue' });
  const cancel = el('button', { type: 'button', class: 'secondary', text: 'Cancel' });
  form.append(el('label', { for: id, class: 'visually-hidden', text: 'Note' }), area, el('div', { class: 'buttons' }, [save, cancel]));
  cancel.addEventListener('click', () => { form.remove(); item.querySelector('.open-close').hidden = false; });
  form.addEventListener('submit', (e) => {
    e.preventDefault();
    const note = area.value.trim();
    if (!note) { area.focus(); return; }
    save.disabled = true;
    api('actions/' + encodeURIComponent(line.issue.uid) + '/close', {
      method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json' }, body: JSON.stringify({ note: note }),
    }).then(() => loadToday()).catch((err) => { save.disabled = false; showError(err); });
  });
  return form;
}

let supplierCall = '';

function renderLine(line) {
  const item = el('li', { class: 'line', id: 'line-' + line.rank });
  const money = el('div', { class: 'money' }, [usd.format(line.money), el('small', { text: line.moneyLabel })]);
  const body = el('div', { class: 'body' }, [el('h3', { text: line.title }), el('p', { text: line.text })]);
  if (line.backup) body.append(el('p', { class: 'backup', text: line.backup }));
  const meta = el('p', { class: 'meta' });
  if (line.callSupplier && supplierCall) {
    meta.append(el('a', { href: supplierCall + '/?supplier=' + encodeURIComponent(line.callSupplier), class: 'call-link', text: 'Open the supplier call' }));
  }
  if (line.issue && line.issue.uid) {
    // the issue's number is long: it is the tooltip
    meta.append(el('span', { class: 'issue', title: 'SCO issue ' + line.issue.uid + ', raised by ' + line.kpi,
      text: 'SCO issue, ' + line.issue.status + ', severity ' + line.issue.severity }));
  } else {
    meta.append(el('span', { text: 'SCO is raising the issue; reload in a minute to close it' }));
  }
  meta.append(el('a', { href: line.how, text: 'How this is computed' }));
  body.append(meta);
  if (line.issue && line.issue.uid) {
    const open = el('button', { type: 'button', class: 'secondary open-close', text: 'Close with a note' });
    open.addEventListener('click', () => {
      open.hidden = true;
      const form = closeForm(line, item);
      body.append(form);
      form.querySelector('textarea').focus();
    });
    body.append(el('div', { class: 'buttons' }, [open]));
  }
  item.append(el('span', { class: 'rank', 'aria-label': 'Rank ' + line.rank, text: String(line.rank) }), money, body);
  return item;
}

function loadToday() {
  return api('today').then((today) => {
    supplierCall = (today.links && today.links.supplierCall) || '';
    const nav = document.getElementById('supplier-call-link');
    if (nav && supplierCall) { nav.href = supplierCall + '/'; nav.hidden = false; }
    if (today.packing && today.packing.shipDay) {
      const ship = new Date(today.packing.shipDay + 'T12:00:00Z');
      document.getElementById('shipday').textContent = ship.toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric', timeZone: 'UTC' });
      document.getElementById('shipday-part').hidden = false;
    }
    const box = document.getElementById('headline-box');
    if (today.headline) {
      document.getElementById('headline').textContent = today.headline;
      document.getElementById('headline-detail').textContent = today.headlineDetail || '';
      box.className = 'headline ' + (today.packing && today.packing.blocked ? 'act' : 'ok');
      box.hidden = false;
    }
    const list = document.getElementById('lines');
    list.textContent = '';
    today.lines.forEach((line) => list.append(renderLine(line)));
    const n = today.lines.length;
    document.getElementById('today-summary').textContent = n
      ? n + (n === 1 ? ' line' : ' lines') + ". The list starts with what stops today's baskets."
      : 'Nothing to do: every line is handled.';
    const handled = document.getElementById('handled');
    handled.textContent = '';
    today.handled.forEach((h) => {
      const note = h.handled || {};
      handled.append(el('li', { text: h.title + ' — ' + (note.note || '') + ' (' + (note.closedBy || '') + ', ' + (note.closedAt || '') + ')' }));
    });
    document.getElementById('handled-count').textContent = String(today.handled.length);
    document.getElementById('handled-box').hidden = today.handled.length === 0;
  });
}

Promise.all([api('as-of'), api('tiles')]).then(([asOf, tiles]) => {
  const d = new Date(asOf.date + 'T12:00:00Z');
  document.getElementById('asof').textContent = d.toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric', year: 'numeric', timeZone: 'UTC' })
    + (asOf.setting === 'today' ? ' (today)' : '');
  renderTiles(tiles, {});
  api('kpis').then((k) => {
    const values = {};
    k.kpis.forEach((entry) => { values[entry.name] = kpiText(entry); });
    renderTiles(tiles, values);
  }).catch(showError);
}).catch(showError);

loadToday().catch(showError);
