// PRIV-01: the analytics counter must not receive tokens, emails or record
// ids. Run: node --test tool/analytics_url.test.mjs
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import test from 'node:test';
import vm from 'node:vm';

const require = createRequire(import.meta.url);
const { pkAnalyticsUrl, pkAnalyticsParams } = require('../web/analytics-url.js');

const origin = 'https://app.example.invalid';
const markers = [
  'MARKER-TOKEN-7f3a',
  'marker.email@example.invalid',
  '0b9d6c1e-3a52-4f7b-9c1d-5e2f8a7b6c4d',
  'MARKER-ACCESS-91c2',
  'marker_tag',
  'MARKER-REFRESH-55aa',
];
const id = markers[2];

const cases = {
  [`/p/${id}?t=${markers[0]}`]: '/p/:id',
  [`/s/${id}?access=${markers[3]}`]: '/s/:id',
  [`/verify-email?email=${encodeURIComponent(markers[1])}`]: '/verify-email',
  [`/@${markers[4]}`]: '/@:tag',
  [`/u/${id}`]: '/u/:id',
  [`/post/${id}`]: '/post/:id',
  [`/chat/${id}/media/${id}`]: '/chat/:id/media/:id',
  [`/model/${id}/photos/3`]: '/model/:id/photos/:id',
  [`/admin_selection_project/${id}?from=admin_selections_table`]:
    '/admin_selection_project/:id',
  [`/castings?casting=${id}&profile=${id}`]: '/castings',
  [`/login#access_token=${markers[0]}&refresh_token=${markers[5]}`]: '/login',
  '/castings/reference': '/castings/reference',
  '/me/publications': '/me/publications',
  '/': '/',
};

test('every route is reported without the values in it', () => {
  for (const [path, expected] of Object.entries(cases)) {
    const sent = pkAnalyticsUrl(origin + path);
    assert.equal(sent, origin + expected, path);
    for (const marker of markers) {
      assert.ok(!sent.includes(marker), `${marker} leaked from ${path}`);
    }
  }
  assert.equal(pkAnalyticsUrl('not a url'), '');
});

test('goal parameters keep plain values and drop identifiers', () => {
  assert.deepEqual(
    pkAnalyticsParams({ casting_id: id, kind: 'casting', photos: 3, id, nested: { id } }),
    { kind: 'casting', photos: 3 },
  );
  assert.deepEqual(pkAnalyticsParams({ note: id }), {});
  assert.deepEqual(pkAnalyticsParams(null), {});
});

// The page script itself: every call it makes to the counter is recorded and
// searched for the markers, across the first view, navigation and goals.
test('index.html sends no marker to the counter', () => {
  const html = readFileSync(new URL('../web/index.html', import.meta.url), 'utf8');
  const start = html.indexOf('<script src="analytics-url.js"></script>');
  const script = html.slice(html.indexOf('<script>', start) + 8, html.indexOf('</script>', html.indexOf('<script>', start)));
  const calls = [];
  const location = { href: '', origin };
  const go = (path) => { location.href = origin + path; };
  go(`/p/${id}?t=${markers[0]}#access_token=${markers[5]}`);
  const listeners = {};
  const self = {
    pkAnalytics: { metrikaId: 1 },
    pkAnalyticsUrl,
    pkAnalyticsParams,
  };
  const history = {
    pushState(_, __, path) { go(path); },
    replaceState(_, __, path) { go(path); },
  };
  const window = {
    history,
    addEventListener: (name, fn) => { listeners[name] = fn; },
    ym: (...args) => calls.push(args),
  };
  window.ym.a = [];
  const document = {
    referrer: `${origin}/s/${id}?access=${markers[3]}`,
    createElement: () => ({}),
    getElementsByTagName: () => [{ parentNode: { insertBefore() {} } }],
  };
  vm.runInNewContext(script, {
    self, window, document, location, history, URL, Date,
    ym: window.ym,
  });
  history.pushState(null, '', `/verify-email?email=${encodeURIComponent(markers[1])}`);
  history.replaceState(null, '', `/@${markers[4]}`);
  go(`/chat/${id}`);
  listeners.popstate();
  window.pkReachGoal('feed_casting_open', { casting_id: id, kind: 'casting' });

  const sent = JSON.stringify(calls);
  for (const marker of markers) {
    assert.ok(!sent.includes(marker), `${marker} reached the counter`);
    assert.ok(!sent.includes(encodeURIComponent(marker)), `${marker} reached the counter`);
  }
  const hits = calls.filter((c) => c[1] === 'hit').map((c) => [c[2], c[3].referer]);
  assert.deepEqual(hits, [
    [`${origin}/p/:id`, `${origin}/s/:id`],
    [`${origin}/verify-email`, `${origin}/p/:id`],
    [`${origin}/@:tag`, `${origin}/verify-email`],
    [`${origin}/chat/:id`, `${origin}/@:tag`],
  ]);
  assert.deepEqual(calls.at(-1).slice(1), ['reachGoal', 'feed_casting_open', { kind: 'casting' }]);
  // Features that read the page or its links on their own stay off.
  const init = calls.find((c) => c[1] === 'init')[2];
  assert.equal(init.webvisor, false);
  assert.equal(init.clickmap, false);
  assert.equal(init.trackLinks, false);
  assert.equal(init.defer, true);
});

test('without the cleaner nothing is sent', () => {
  const html = readFileSync(new URL('../web/index.html', import.meta.url), 'utf8');
  const start = html.indexOf('<script src="analytics-url.js"></script>');
  const script = html.slice(html.indexOf('<script>', start) + 8, html.indexOf('</script>', html.indexOf('<script>', start)));
  const calls = [];
  const window = { ym: (...args) => calls.push(args) };
  vm.runInNewContext(script, {
    self: { pkAnalytics: { metrikaId: 1 } },
    window,
    document: {},
    location: { href: `${origin}/p/${id}?t=${markers[0]}`, origin },
    history: {},
    URL,
    Date,
  });
  assert.equal(calls.length, 0);
  assert.equal(window.pkReachGoal, undefined);
});
