// This script runs inside the active browser page. Measure the live game
// between callbacks without a WebDriver round trip or queue fence per frame.
async ({ route, tick, width, height, count }) => {
    const nextFrame = () => new Promise(requestAnimationFrame);
    const ready = moonCheck.memory();
    moonCheck.replay(route, tick, width, height);
    for (let i = 0; i < 60; i++) {
        await nextFrame();
    }

    const first = moonCheck.state();
    const intervals = new Float64Array(count);
    let last = performance.now();
    const start = last;
    for (let i = 0; i < count; i++) {
        await nextFrame();
        const now = performance.now();
        intervals[i] = now - last;
        last = now;
    }
    const final = moonCheck.state();
    const box = document.querySelector("#ocean").getBoundingClientRect();
    const scale = Math.min(innerWidth / width, innerHeight / height);
    if (Math.abs(box.width - width * scale) > .1 || Math.abs(box.height - height * scale) > .1) {
        throw new Error("The browser stretched the measured frame.");
    }
    intervals.sort();
    return {
        width: final.width,
        height: final.height,
        frames: final.submitted - first.submitted,
        ticks: final.tick - first.tick,
        fps: (final.submitted - first.submitted) * 1000 / (last - start),
        wall_ms: last - start,
        p95_ms: intervals[Math.ceil(.95 * count) - 1],
        p99_ms: intervals[Math.ceil(.99 * count) - 1],
        replay: first.replay && final.replay,
        frame_bytes: final.frame_arena_peak,
        memory_growth: moonCheck.memory() - ready,
        visible: !document.hidden,
    };
}
