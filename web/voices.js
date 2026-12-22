// Only the active line occupies a decoded buffer. The service worker keeps
// heard Opus files by content hash, independently of the startup package.
export class Narration {
    constructor(tracks, report) {
        this.tracks = tracks;
        this.report = report;
        this.id = 0;
        this.number = 0;
        this.pending = null;
        this.node = null;
        this.last = null;
        this.played = 0;
        this.unavailable = false;
    }

    connect(context, master, background) {
        this.context = context;
        this.background = background;
        this.gain = context.createGain();
        this.gain.gain.value = .82;
        this.gain.connect(master);
    }

    async recording(id, signal) {
        if (this.last?.id === id) {
            return this.last.buffer;
        }
        const { url, integrity } = this.tracks[id - 1];
        if (!navigator.onLine && !await caches.match(url)) {
            throw new Error("Unheard story while offline");
        }
        const installing = url.startsWith("voices/") && !navigator.serviceWorker?.controller;
        const response = await fetch(url, { integrity, signal });
        if (!response.ok) {
            throw new Error("Missing voice recording");
        }
        // A first meeting can happen while the browser is still installing
        // the worker. Use its same scoped, content-addressed storage.
        if (installing && window.caches) {
            const scope = new URL("./", location.href).href;
            const copy = response.clone();
            caches.open("moon-thread:" + scope + ":files")
                .then(cache => cache.put(url, copy))
                .catch(() => {});
        }
        const buffer = await this.context.decodeAudioData(await response.arrayBuffer());
        signal.throwIfAborted();
        if (buffer.numberOfChannels !== 1 || buffer.duration < 1 || buffer.duration > 11) {
            throw new Error("Unexpected voice recording");
        }
        this.last = { id, buffer };
        return buffer;
    }

    select(id, number = 0) {
        if (this.id === id && this.number === number) {
            return;
        }
        this.id = id;
        this.number = number;
        this.unavailable = false;
        this.pending?.abort();
        if (this.node) {
            this.node.stop();
            this.finish(this.node);
        }
        if (!id || !this.context) {
            return;
        }
        const request = new AbortController();
        this.pending = request;
        this.play(id, request.signal).catch(() => {
            // Offline before the first encounter, or a stale response.
            // Leave the full subtitle and the close button available.
            if (!request.signal.aborted) {
                this.unavailable = true;
                this.report(id, false);
            }
        });
    }

    async play(id, signal) {
        const buffer = await this.recording(id, signal);
        signal.throwIfAborted();
        const node = this.context.createBufferSource();
        node.buffer = buffer;
        node.connect(this.gain);
        node.onended = () => this.finish(node);
        this.node = node;
        this.background.gain.setTargetAtTime(.37, this.context.currentTime, .012);
        node.start();
        this.played++;
        this.report(id, true);
    }

    finish(node) {
        node.disconnect();
        if (this.node === node) {
            this.node = null;
            this.background.gain.setTargetAtTime(1, this.context.currentTime, .10);
        }
    }
}
