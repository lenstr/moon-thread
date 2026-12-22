// A touchscreen on a laptop can coexist with a mouse. The desktop path
// keeps its full-resolution framebuffer and follows the monitor's cadence.
const handheld = navigator.userAgentData?.mobile || /Android/.test(navigator.userAgent) ||
    matchMedia("(pointer: coarse) and (hover: none)").matches;
const modes = ["auto", "smooth", "quality", "battery"];

export class Graphics {
    constructor(checking) {
        this.phone = handheld;
        this.key = checking ? "moon-thread:check:graphics" : "moon-thread:graphics";
        let saved;
        try {
            saved = localStorage.getItem(this.key);
        } catch {
            // Private browsing can deny storage. All modes still work.
        }
        this.select(modes.includes(saved) ? saved : "auto");
    }

    select(mode) {
        if (!modes.includes(mode)) {
            throw new RangeError("Неизвестный режим графики.");
        }
        this.mode = mode;
        this.adaptive = mode === "auto" && handheld;
        this.light = this.adaptive || mode === "smooth" || mode === "battery";
        this.cap = mode === "battery" ? 30 : (this.light ? 60 : 0);
        this.density = this.adaptive ? 2 : 1.5;
        this.restart();
    }

    save() {
        try {
            localStorage.setItem(this.key, this.mode);
            return true;
        } catch {
            return false;
        }
    }

    scale(width, height, touch) {
        // A single factor preserves the aspect ratio, including during rotation.
        let area = touch ? 1536 * 1024 : 3840 * 2160;
        let density = touch ? 2 : devicePixelRatio;
        if (this.light) {
            density = this.density;
            area = Math.min(area, 1536 * 1024 * (density / 2) ** 2);
        }
        return Math.min(devicePixelRatio, density, Math.sqrt(area / (width * height)),
            8192 / Math.max(width, height));
    }

    restart() {
        this.next = 0;
        this.elapsed = 0;
        this.frames = 0;
    }

    due(time) {
        if (!this.cap) {
            return true;
        }
        // Keep the fractional deadline on 90/120 Hz panels. Reset after a
        // stall instead of submitting a burst of catch-up frames.
        if (time < this.next - 1) {
            return false;
        }
        const step = 1000 / this.cap;
        this.next = (this.next && time - this.next < step ? this.next : time) + step;
        return true;
    }

    adapt(elapsed) {
        if (!this.adaptive || elapsed <= 0 || elapsed > 150) {
            return false;
        }
        // Lower the internal resolution only after sustained missed frames.
        // Require much longer stable delivery to move up. Never change the
        // CSS viewport or interrupt a finger gesture when the tier changes.
        this.elapsed += elapsed;
        this.frames++;
        if (this.elapsed < 3000) {
            return false;
        }
        const rate = this.frames * 1000 / this.elapsed;
        if (rate < 51 && this.density > 1.25) {
            this.density -= .25;
        } else if (rate >= 58 && this.density < 2) {
            if (this.elapsed < 18000) {
                return false;
            }
            this.density += .25;
        } else {
            this.elapsed = 0;
            this.frames = 0;
            return false;
        }
        this.elapsed = 0;
        this.frames = 0;
        return true;
    }
}
