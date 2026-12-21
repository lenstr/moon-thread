// Each origin owns its atlas. Never fall back to the player's key in a
// verification run, including when a browser blocks localStorage access.
export function journal(memory, checking) {
    const key = checking ? "moon-thread:check:atlas-v1" : "moon-thread:atlas-v1";
    let previous = null;
    return {
        load(pointer, capacity) {
            try {
                previous = localStorage.getItem(key);
                if (previous === null) {
                    return 0;
                }
                if (!previous.startsWith("{") || previous.length > capacity) {
                    return -1;
                }
                const data = new TextEncoder().encode(previous);
                if (data.length > capacity) {
                    return -1;
                }
                memory.loadBytes(pointer, data.length).set(data);
                return data.length;
            } catch {
                return -1;
            }
        },
        store(pointer, size) {
            try {
                if (localStorage.getItem(key) !== previous) {
                    return false;
                }
                const data = memory.loadString(pointer, size);
                localStorage.setItem(key, data);
                previous = data;
                return true;
            } catch {
                return false;
            }
        },
    };
}
