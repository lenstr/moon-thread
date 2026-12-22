// Sample inside the tab. CDP and adb latency must stay outside the measured interval.
async seconds => {
    moonCheck.armPause();
    const first = moonCheck.state();
    const intervals = new Float64Array(240 * seconds);
    const start = performance.now();
    let last = start;
    let count = 0;
    let stalls = 0;
    while (last - start < seconds * 1000) {
        await new Promise(requestAnimationFrame);
        const now = performance.now();
        const duration = now - last;
        last = now;
        intervals[count++] = duration;
        if (duration > 50) {
            stalls++;
        }
        if (document.hidden || !document.querySelector("#menu").hidden) {
            const reason = document.querySelector("#message").textContent;
            throw new Error(reason || "The game stopped during the measurement.");
        }
    }
    const final = moonCheck.state();
    const frames = final.submitted - first.submitted;
    const series = intervals.subarray(0, count).sort();
    const percentile = fraction => series[Math.ceil(series.length * fraction) - 1];
    if (!first.replay || !final.replay || frames <= 0 || count > intervals.length) {
        throw new Error("Invalid Android replay interval.");
    }
    return {
        width: final.width,
        height: final.height,
        first_tick: first.tick,
        tick: final.tick,
        frames,
        wall_ms: last - start,
        fps: frames * 1000 / (last - start),
        p50_ms: percentile(.5),
        p95_ms: percentile(.95),
        p99_ms: percentile(.99),
        stalls,
        wasm_bytes: moonCheck.memory(),
        arena_bytes: final.frame_arena_peak,
    };
}
