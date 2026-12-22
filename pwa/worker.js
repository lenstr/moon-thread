// tools/pages.py puts the content-derived RELEASE and PRECACHE above this code.
// Each worker keeps its own routes, but unchanged responses occupy one entry
// across active, waiting and partially downloaded releases of this game.
const scope = self.registration.scope;
const prefix = "moon-thread:" + scope + ":";
const cacheName = prefix + "files";
const routes = new Map();
const files = [];
const voices = new Map();

for (const [path, integrity] of Object.entries(PRECACHE)) {
    const url = new URL(path, scope);
    const route = url.href;
    const optional = path.startsWith("voices/");
    const payload = path.startsWith("assets/") || optional;
    if (!payload) {
        url.searchParams.set("sha256", integrity.slice(7));
    }
    const file = { path, route, key: url.href, integrity, payload };
    // Keep an unchanged story through an update without downloading
    // unheard animals as part of the installation.
    if (optional) {
        voices.set(file.key, integrity);
    } else {
        files.push(file);
    }
    routes.set(route, file.key);
}
routes.set(scope, routes.get(scope + "index.html"));

async function legacyVersions() {
    const names = await caches.keys();
    return names.filter(name =>
        name.startsWith(prefix) && /^[a-f0-9]{20}$/.test(name.slice(prefix.length)),
    );
}

// The first upgrade from per-release caches can still reuse the installed
// shell. Its old query parameter identified a release, not a file, so check
// the response bytes against the new manifest before migrating it.
async function migrate(previous, file) {
    for (const source of previous) {
        const response = await source.match(file.route, { ignoreSearch: !file.payload });
        if (!response) {
            continue;
        }
        if (file.payload) {
            return response;
        }
        const data = await response.clone().arrayBuffer();
        const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", data));
        if ("sha256-" + btoa(String.fromCharCode(...digest)) === file.integrity) {
            return response;
        }
    }
}

async function download(file) {
    const options = { integrity: file.integrity, redirect: "error", cache: "force-cache" };
    if (file.payload) {
        if (self.registration.active) {
            options.cache = "no-store";
        }
        return fetch(file.route, options);
    }
    if (!self.registration.active) {
        // On first install most of the shell was just fetched by the game.
        // Fetch still checks SRI on HTTP cache hits, including stale ones.
        try {
            const response = await fetch(file.route, options);
            if (response.ok) {
                return response;
            }
        } catch {
            // A stale local response can be retried under the release URL.
        }
    }
    const fresh = new URL(file.route);
    fresh.searchParams.set("release", RELEASE);
    return fetch(fresh, { ...options, cache: "no-store" });
}

async function install() {
    const cache = await caches.open(cacheName);
    const stored = new Set((await cache.keys()).map(request => request.url));
    const previous = await Promise.all((await legacyVersions()).map(name => caches.open(name)));

    async function prepare(file) {
        if (stored.has(file.key)) {
            return;
        }
        const response = await migrate(previous, file) ?? await download(file);
        if (!response.ok) {
            throw new Error("Missing file: " + file.path);
        }
        await cache.put(file.key, response);
    }

    // Reject a stale CDN document before starting a large update. An
    // interrupted attempt leaves only complete, verified files to reuse.
    await prepare(files.find(file => file.path === "index.html"));
    const next = files.filter(file => file.path !== "index.html").values();
    let failure;
    async function worker() {
        for (const file of next) {
            if (failure) {
                return;
            }
            try {
                await prepare(file);
            } catch (error) {
                failure = error;
            }
        }
    }
    await Promise.all([worker(), worker(), worker(), worker()]);
    if (failure) {
        throw failure;
    }
}

async function activate() {
    const cache = await caches.open(cacheName);
    const current = new Set(routes.values());
    await self.clients.claim();
    for (const request of await cache.keys()) {
        if (!current.has(request.url)) {
            await cache.delete(request);
        }
    }
    for (const name of await legacyVersions()) {
        await caches.delete(name);
    }
}

self.addEventListener("install", event => event.waitUntil(install()));
self.addEventListener("activate", event => event.waitUntil(activate()));

self.addEventListener("message", event => {
    if (event.data === "activate-update") {
        event.waitUntil(self.skipWaiting());
    } else if (event.data === "get-release") {
        event.source?.postMessage({ type: "moon-release", version: RELEASE });
    }
});

async function cached(key, request) {
    const cache = await caches.open(cacheName);
    const hit = await cache.match(key);
    if (hit) {
        return hit;
    }
    const integrity = voices.get(key);
    if (!integrity) {
        return fetch(request);
    }
    const response = await fetch(key, { integrity, redirect: "error" });
    if (response.ok) {
        // Full storage must not stop the child from hearing this line.
        await cache.put(key, response.clone()).catch(() => {});
    }
    return response;
}

self.addEventListener("fetch", event => {
    const { request } = event;
    if (request.method !== "GET") {
        return;
    }
    const url = new URL(request.url);
    const key = routes.get(url.origin + url.pathname);
    if (key) {
        event.respondWith(cached(key, request));
    }
});
