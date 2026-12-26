// GymMane on the phone, without a server.
//
// The web app talks to a small HTTP API (see server/lib/src/server.dart). Here
// that API is answered on the phone itself, with everything in IndexedDB, and
// the app's own files are kept in a cache so it opens without a connection.
// scripts/build_web.mjs fills in the two constants below.
const BUILD = 'dev';
const FILES = {}; // path -> hash
const CORE = []; // needed for the first start

const CACHE = 'gm-app-' + BUILD;
const FONTS = 'gm-fonts';
const scope = new URL(self.registration.scope);

// ---------------------------------------------------------------- storage

let opening;
function database() {
  opening ??= new Promise((ok, fail) => {
    const r = indexedDB.open('gymmane', 1);
    r.onupgradeneeded = () => {
      r.result.createObjectStore('state');
      r.result.createObjectStore('media');
    };
    r.onsuccess = () => {
      const db = r.result;
      db.onclose = db.onversionchange = () => {
        opening = undefined;
        try { db.close(); } catch (_) {}
      };
      ok(db);
    };
    r.onerror = () => {
      opening = undefined;
      fail(r.error);
    };
  });
  return opening;
}

async function run(store, mode, job) {
  const db = await database();
  return new Promise((ok, fail) => {
    const tx = db.transaction(store, mode);
    let value;
    job(tx.objectStore(store), (v) => { value = v; }, tx);
    tx.oncomplete = () => ok(value);
    tx.onabort = tx.onerror = () => fail(tx.error);
  });
}

const read = (store, key) => run(store, 'readonly', (s, done) => {
  const r = s.get(key);
  r.onsuccess = () => done(r.result);
});

// ---------------------------------------------------------------- API

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json; charset=utf-8' } });

const TYPES = {
  png: 'image/png', jpg: 'image/jpeg', jpeg: 'image/jpeg', webp: 'image/webp', gif: 'image/gif', heic: 'image/heic',
  mp4: 'video/mp4', m4v: 'video/mp4', mov: 'video/quicktime', webm: 'video/webm',
  mp3: 'audio/mpeg', wav: 'audio/wav', m4a: 'audio/mp4',
};

function writeState(text, base) {
  // Compare and write in one transaction, so two open windows can't overwrite
  // each other.
  return run('state', 'readwrite', (s, done) => {
    const r = s.get('now');
    r.onsuccess = () => {
      const rev = r.result?.rev ?? 0;
      if (Number.isInteger(base) && base !== rev) return done({ conflict: true, rev });
      s.put({ rev: rev + 1, text, savedAt: new Date().toISOString() }, 'now');
      done({ rev: rev + 1 });
    };
  });
}

async function api(req, route) {
  const method = req.method;
  if (route === 'health') return json({ ok: true });
  if (route === 'info') {
    const now = await read('state', 'now');
    return json({ app: 'gymmane', rev: now?.rev ?? 0, savedAt: now?.savedAt, auth: false, sync: { enabled: false } });
  }
  if (route === 'rev') return json({ rev: (await read('state', 'now'))?.rev ?? 0 });
  if (route === 'state' && method === 'GET') {
    const now = await read('state', 'now');
    const headers = { 'x-gymmane-rev': String(now?.rev ?? 0), 'x-gymmane-source': 'web' };
    if (!now) return new Response(null, { status: 204, headers });
    return new Response(now.text, { headers: { ...headers, 'content-type': 'application/json; charset=utf-8' } });
  }
  if (route === 'state' && method === 'PUT') {
    const text = await req.text();
    try {
      const v = JSON.parse(text);
      if (v === null || typeof v !== 'object' || Array.isArray(v)) throw 0;
    } catch (_) {
      return json({ error: 'invalid' }, 400);
    }
    const header = req.headers.get('x-gymmane-base-rev');
    const r = await writeState(text, header === null ? undefined : parseInt(header, 10));
    return json({ rev: r.rev }, r.conflict ? 409 : 200);
  }
  if (route.startsWith('media/')) {
    const name = decodeURIComponent(route.slice(6));
    if (!/^[A-Za-z0-9][A-Za-z0-9._-]{0,160}$/.test(name) || name.includes('..')) return json({ error: 'name' }, 400);
    if (method === 'GET' || method === 'HEAD') return media(req, name);
    if (method === 'PUT') {
      const bytes = await req.arrayBuffer();
      await run('media', 'readwrite', (s) => { s.put(bytes, name); });
      return json({ ok: true });
    }
    if (method === 'DELETE') {
      await run('media', 'readwrite', (s) => { s.delete(name); });
      return json({ ok: true });
    }
  }
  return json({ error: 'not found' }, 404);
}

async function media(req, name) {
  const bytes = await read('media', name);
  if (!bytes) return json({ error: 'missing' }, 404);
  return ranged(req, bytes, {
    'content-type': TYPES[name.split('.').pop().toLowerCase()] ?? 'application/octet-stream',
    'cache-control': 'private, max-age=31536000, immutable',
  });
}

// Safari plays video and audio only from servers that answer range requests.
function ranged(req, bytes, headers) {
  const size = bytes.byteLength;
  const all = { ...headers, 'accept-ranges': 'bytes' };
  const m = /^bytes=(\d*)-(\d*)$/.exec(req.headers.get('range') ?? '');
  if (!m || (!m[1] && !m[2])) return new Response(bytes, { headers: { ...all, 'content-length': String(size) } });
  const start = m[1] ? Number(m[1]) : Math.max(0, size - Number(m[2]));
  const end = m[1] && m[2] ? Math.min(Number(m[2]), size - 1) : size - 1;
  if (start > end) return new Response(null, { status: 416, headers: { 'content-range': `bytes */${size}` } });
  return new Response(bytes.slice(start, end + 1), {
    status: 206,
    headers: { ...all, 'content-range': `bytes ${start}-${end}/${size}`, 'content-length': String(end - start + 1) },
  });
}

// ---------------------------------------------------------------- app files

const urlOf = (path) => new URL(path, scope).href;
const keyOf = (path) => urlOf(path) + '?h=' + FILES[path];

async function store(path) {
  const cache = await caches.open(CACHE);
  const key = keyOf(path);
  if (await cache.match(key)) return;
  // A file that did not change since the last version is not downloaded again.
  const old = await caches.match(key);
  if (old) return cache.put(key, old);
  const res = await fetch(urlOf(path), { cache: 'no-cache' });
  if (!res.ok) throw new Error(path + ' ' + res.status);
  await cache.put(key, res);
}

async function storeAll(paths, lanes) {
  const queue = [...paths];
  await Promise.all(Array.from({ length: lanes }, async () => {
    while (queue.length) await store(queue.shift());
  }));
}

self.addEventListener('install', (e) => e.waitUntil(storeAll(CORE, 4)));

self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));

self.addEventListener('message', (e) => {
  if (e.data === 'activate') self.skipWaiting();
  if (e.data === 'warm') {
    e.waitUntil((async () => {
      try {
        // Safari never asks for the Chrome renderer; Chrome's copy is kept when it does.
        await storeAll(Object.keys(FILES).filter((p) => !p.startsWith('canvaskit/chromium/')), 6);
        for (const name of await caches.keys()) {
          if (name.startsWith('gm-app-') && name !== CACHE) await caches.delete(name);
        }
        e.source?.postMessage({ gm: 'offline-ready' });
      } catch (_) {
        // Offline or out of space: the next start carries on from here.
      }
    })());
  }
});

async function file(req, path) {
  const known = path in FILES;
  if (known) {
    const hit = await caches.match(keyOf(path));
    if (hit) return req.headers.has('range') ? ranged(req, await hit.arrayBuffer(), typeHeader(hit)) : hit;
  }
  const res = await fetch(req);
  if (known && res.status === 200) {
    const copy = res.clone();
    caches.open(CACHE).then((c) => c.put(keyOf(path), copy)).catch(() => {});
  }
  return res;
}

const typeHeader = (res) => ({ 'content-type': res.headers.get('content-type') ?? 'application/octet-stream' });

async function font(req) {
  const hit = await caches.match(req.url);
  if (hit) return hit;
  const res = await fetch(req);
  if (res.status === 200) (await caches.open(FONTS)).put(req.url, res.clone());
  return res;
}

self.addEventListener('fetch', (e) => {
  const req = e.request;
  const url = new URL(req.url);
  if (url.hostname === 'fonts.gstatic.com' && req.method === 'GET') return e.respondWith(font(req));
  if (url.origin !== scope.origin || !url.pathname.startsWith(scope.pathname)) return;
  const path = decodeURIComponent(url.pathname.slice(scope.pathname.length));
  if (path.startsWith('api/')) {
    const route = url.pathname.slice(scope.pathname.length + 4);
    return e.respondWith(api(req, route).catch((err) => json({ error: String(err) }, 500)));
  }
  if (req.method !== 'GET') return;
  e.respondWith(file(req, req.mode === 'navigate' ? 'index.html' : path || 'index.html'));
});
