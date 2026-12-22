const service = navigator.serviceWorker;
const release = document.querySelector('meta[name="moon-release"]').content;
const edition = document.querySelector("#edition");
const installButton = document.querySelector("#install");
const offline = document.querySelector("#offline");
const update = document.querySelector("#new-version");
const apply = document.querySelector("#update");
const later = document.querySelector("#later");
const standalone = matchMedia("(display-mode: standalone)");

let registration;
let offer;
let activeVersion;
let deferred = false;
let switching = false;
let ready = false;
let checking = false;

function refresh() {
    const newer = activeVersion && activeVersion !== release;
    const pending = registration?.waiting && registration.active;
    update.hidden = !ready || !(pending || newer);
    later.hidden = deferred;
    update.classList.toggle("deferred", deferred);
    apply.disabled = switching;
    installButton.hidden = !ready || !activeVersion || !offer || standalone.matches || !update.hidden;
    offline.hidden = !ready || !activeVersion || !update.hidden || !installButton.hidden;
    edition.hidden = update.hidden && installButton.hidden && offline.hidden;
}

window.addEventListener("beforeinstallprompt", event => {
    event.preventDefault();
    offer = event;
    refresh();
});

window.addEventListener("appinstalled", () => {
    offer = null;
    refresh();
});

standalone.addEventListener("change", refresh);
installButton.addEventListener("click", async () => {
    if (!offer) {
        return;
    }
    const prompt = offer;
    offer = null;
    refresh();
    try {
        await prompt.prompt();
    } catch (error) {
        console.warn("Не удалось открыть установку", error);
    }
});

later.addEventListener("click", () => {
    deferred = true;
    refresh();
});

apply.addEventListener("click", () => {
    if (switching) {
        return;
    }
    if (registration?.waiting) {
        switching = true;
        refresh();
        registration.waiting.postMessage("activate-update");
    } else if (activeVersion && activeVersion !== release) {
        location.reload();
    }
});

function observeInstall() {
    const worker = registration.installing;
    if (!worker) {
        return;
    }
    worker.addEventListener("statechange", () => {
        if (worker.state === "installed") {
            deferred = false;
        }
        if (worker.state === "activated") {
            service.controller?.postMessage("get-release");
        }
        refresh();
    });
}

async function check() {
    if (checking || registration?.installing) {
        return;
    }
    checking = true;
    try {
        let fresh = false;
        if (!registration) {
            const scope = new URL("./", location.href).href;
            const existing = await service.getRegistration(scope);
            if (existing?.scope === scope) {
                registration = existing;
            } else if (navigator.onLine) {
                registration = await service.register("./sw.js", {
                    scope,
                    updateViaCache: "none",
                });
                fresh = true;
            } else {
                return;
            }
            registration.addEventListener("updatefound", observeInstall);
            observeInstall();
        }
        service.controller?.postMessage("get-release");
        refresh();
        if (!fresh && navigator.onLine && !registration.installing) {
            await registration.update();
        }
    } catch (error) {
        // The game can keep running when storage is disabled or the network
        // goes away. A later online/visibility event retries registration.
        console.warn("Не удалось проверить версию игры", error);
    } finally {
        checking = false;
    }
}

function start() {
    ready = true;
    refresh();
    if (!service) {
        return;
    }
    service.addEventListener("controllerchange", () => {
        if (switching) {
            location.reload();
        } else {
            // Another tab can accept an update during this dive. Only the
            // accepting tab should reload; this one can apply it from pause.
            service.controller?.postMessage("get-release");
        }
    });
    service.addEventListener("message", event => {
        if (event.source === service.controller && event.data?.type === "moon-release") {
            activeVersion = event.data.version;
            refresh();
        }
    });
    service.controller?.postMessage("get-release");
    window.addEventListener("online", check);
    document.addEventListener("visibilitychange", () => {
        if (!document.hidden) {
            check();
        }
    });
    setInterval(check, 60 * 60 * 1000);
    check();
}

refresh();
// Let the game populate the browser HTTP cache before the first precache.
// Offline revisits already have an active worker serving the entire release.
window.addEventListener("moon-ready", start, { once: true });
