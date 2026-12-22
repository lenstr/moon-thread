// tools/pages.py puts the content-derived RELEASE and PRECACHE above this code.
// Games sharing the same github.io origin must never clean one another's files.
const scope = self.registration.scope;
const prefix = "moon-thread:" + scope + ":";
const cacheName = prefix + RELEASE;
const routes = new Map();
const shell = [];
const payloads = [];

for (const [path, integrity] of Object.entries(PRECACHE)) {
    const url = new URL(path, scope);
    const route = url.href;
    const payload = path.startsWith("assets/");
    if (!payload) {
        url.searchParams.set("release", RELEASE);
    }
    const request = new Request(url, {
        integrity,
        cache: payload ? "force-cache" : "no-store",
        redirect: "error",
    });
    routes.set(route, request);
    if (payload) {
        payloads.push(request);
    } else {
        shell.push(request);
    }
}
routes.set(scope, routes.get(scope + "index.html"));

async function ownVersions() {
    const names = await caches.keys();
    return names.filter(name => name.startsWith(prefix) && name !== cacheName);
}

async function install() {
    const cache = await caches.open(cacheName);
    try {
        // An older document or module during a CDN rollout must fail the
        // whole installation. The existing active cache stays untouched.
        await cache.addAll(shell);
        const versions = await ownVersions();
        const previous = await Promise.all(versions.map(name => caches.open(name)));
        for (const request of payloads) {
            // The complete SHA-256 digest is part of every immutable URL.
            // Transfer large buffers one by one to bound memory on phones.
            let response;
            for (const source of previous) {
                response = await source.match(request);
                if (response) {
                    break;
                }
            }
            if (response) {
                await cache.put(request, response);
            } else {
                await cache.add(request);
            }
        }
    } catch (error) {
        await caches.delete(cacheName);
        throw error;
    }
}

async function activate() {
    const retired = await ownVersions();
    await self.clients.claim();
    await Promise.all(retired.map(name => caches.delete(name)));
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
    return await cache.match(key) ?? fetch(request);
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
