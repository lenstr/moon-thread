import { loadSounds } from "./audio.js";
import { connectControls } from "./controls.js";
import { loadEngine } from "./engine.js";

const canvas = document.querySelector("#ocean");
const menu = document.querySelector("#menu");
const loading = document.querySelector("#loading");
const progress = document.querySelector("#progress");
const stage = document.querySelector("#stage");
const choices = document.querySelector("#choices");
const play = document.querySelector("#play");
const guide = document.querySelector("#guide");
const notice = document.querySelector("#notice");
const soundButton = document.querySelector("#sound");
const checking = new URLSearchParams(location.search).has("verify");

let engine;
let sound;
let phase = "loading";
let frameRequest = 0;
let lastFrame = 0;
let capture = false;
let clearInput;
let messageTimer;
let width;
let height;

function resize() {
    if (canvas.classList.contains("benchmark")) {
        // CSS fits the fixed benchmark resolution to the new window.
        redraw();
        return;
    }
    // Limit the render area on scaled Retina desktops. Preserve the aspect
    // ratio and physical pixels for ordinary windows up to one 4K frame.
    const viewWidth = Math.max(1, canvas.clientWidth);
    const viewHeight = Math.max(1, canvas.clientHeight);
    const scale = Math.min(
        devicePixelRatio,
        Math.sqrt((3840 * 2160) / (viewWidth * viewHeight)),
        8192 / Math.max(viewWidth, viewHeight),
    );
    width = Math.max(1, Math.round(viewWidth * scale));
    height = Math.max(1, Math.round(viewHeight * scale));
    redraw();
}

function showNotice(message) {
    clearTimeout(messageTimer);
    notice.textContent = message;
    notice.hidden = false;
    messageTimer = setTimeout(() => {
        notice.hidden = true;
    }, 3000);
}

function fail(error) {
    if (phase === "failed") {
        return;
    }
    console.error(error);
    phase = "failed";
    stopFrames();
    guide.close();
    menu.hidden = false;
    menu.className = "failed";
    soundButton.hidden = true;
    loading.hidden = true;
    choices.hidden = true;
    document.querySelector("#problem").hidden = false;
    const message = error?.message ?? "";
    document.querySelector("#message").textContent = /[а-яё]/i.test(message)
        ? message
        : "Не удалось открыть океан. Проверьте загрузку ресурсов и поддержку WebGPU в браузере.";
}

function updateLoading(fraction) {
    progress.value = fraction;
    stage.textContent = fraction < .6 ? "Собираем риф…" : "Зажигаем звёзды…";
}

function savePicture() {
    canvas.toBlob((blob) => {
        if (!blob) {
            showNotice("Не удалось сохранить снимок");
            return;
        }
        const link = document.createElement("a");
        link.href = URL.createObjectURL(blob);
        link.download = "Лунная нить.png";
        link.click();
        setTimeout(() => URL.revokeObjectURL(link.href), 30000);
    });
}

// Estimate the animation rate available to this tab, including ProMotion.
// Use the mean around the first quartile to reject missed refreshes without
// biasing the estimate toward the shortest callbacks. Small fluctuations
// must not clear the F4 history or toggle motion interpolation.
const intervals = new Float64Array(48);
let count = 0;
let period = 0;

function cadence(elapsed) {
    if (elapsed <= 0 || elapsed > 100) {
        return;
    }
    intervals[count++] = elapsed;
    if (count < intervals.length) {
        return;
    }
    count = 0;
    intervals.sort();
    const base = intervals[intervals.length / 4];
    let sum = 0;
    let samples = 0;
    for (const interval of intervals) {
        if (Math.abs(interval - base) < base * .25) {
            sum += interval;
            samples++;
        }
    }
    const estimate = sum / samples;
    if (Math.abs(estimate - period) < period * .05) {
        return;
    }
    let hz = Math.round(1000 / estimate);
    if (Math.abs(hz - 60) <= 1) {
        hz = 60;
    } else if (Math.abs(hz - 120) <= 2) {
        hz = 120;
    }
    period = 1000 / hz;
}

function stopFrames() {
    sound?.pause();
    cancelAnimationFrame(frameRequest);
    frameRequest = 0;
    lastFrame = 0;
    count = 0;
    clearInput?.();
}

function redraw() {
    if (engine && !document.hidden && !frameRequest && (phase === "playing" || phase === "title")) {
        frameRequest = requestAnimationFrame(frame);
    }
}

function frame(time) {
    frameRequest = 0;
    if (document.hidden || phase === "failed") {
        return;
    }
    const { game } = engine;
    try {
        if (phase === "title") {
            if (!game.moon_title(width, height)) {
                throw new Error("Не удалось открыть сцену у раковины.");
            }
            return;
        }
        if (phase !== "playing") {
            return;
        }
        const elapsed = lastFrame ? time - lastFrame : 0;
        cadence(elapsed);
        const events = game.moon_update(elapsed, period);
        if (events) {
            sound?.events(events);
        }
        if (!game.moon_render(width, height)) {
            throw new Error("Не удалось отрисовать океан. Обновите страницу.");
        }
        if (capture) {
            capture = false;
            savePicture();
        }
        const atlas = Boolean(game.moon_map_open());
        if (canvas.classList.contains("atlas") !== atlas) {
            canvas.classList.toggle("atlas", atlas);
        }
        lastFrame = atlas ? 0 : time;
        if (!atlas) {
            redraw();
        }
    } catch (error) {
        fail(error);
    }
}

function resumeAudio() {
    sound?.start().catch((error) => {
        console.warn(error);
        showNotice("Не удалось включить звук. Нажмите M для повтора.");
    });
}

function toggleSound() {
    if (!sound) {
        showNotice("Звук недоступен");
        return;
    }
    sound.mute(!sound.muted);
    const label = sound.muted ? "Включить звук" : "Выключить звук";
    soundButton.setAttribute("aria-label", label);
    soundButton.title = label + " (M)";
    soundButton.classList.toggle("muted", sound.muted);
    if (phase === "playing") {
        if (!sound.muted) {
            resumeAudio();
        }
        showNotice(sound.muted ? "Звук выключен" : "Звук включён");
    }
}

function start() {
    if (phase !== "title" && phase !== "paused") {
        return;
    }
    phase = "playing";
    if (!document.hidden) {
        resumeAudio();
    }
    menu.hidden = true;
    canvas.focus({ preventScroll: true });
    redraw();
}

function pause() {
    stopFrames();
    phase = "paused";
    menu.className = "paused";
    play.querySelector("span").textContent = "Продолжить";
    menu.hidden = false;
    play.focus({ preventScroll: true });
}

function command(action) {
    switch (action) {
        case "Pause":
            pause();
            break;
        case "Fullscreen": {
            const change = document.fullscreenElement
                ? document.exitFullscreen()
                : document.documentElement.requestFullscreen();
            change.catch(() => showNotice("Полный экран недоступен"));
            break;
        }
        case "Reset_Audio":
            sound?.reset();
            break;
        case "Mute":
            toggleSound();
            break;
        case "Capture":
            capture = true;
            break;
    }
}

function checkInterface() {
    // The test runner uses its own origin and storage. Hold a chosen frame
    // until the browser has actually submitted it to its GPU queue.
    document.title = "Проверка · Лунная нить";
    window.moonCheck = {
        state: engine.state,
        audio: () => sound?.sample(),
        memory: () => engine.game.memory.buffer.byteLength,
        timestamps: engine.device.features.has("timestamp-query"),
        readyMs: performance.now(),
        replay(route, tick, pixelsX, pixelsY) {
            if (phase !== "playing" || !engine.game.moon_replay(route, tick, false, true)) {
                throw new Error("Сначала начните погружение.");
            }
            width = pixelsX;
            height = pixelsY;
            canvas.style.setProperty("--frame-aspect", String(width / height));
            canvas.classList.add("benchmark");
            document.title = `Замер ${width} × ${height} · Лунная нить`;
            lastFrame = 0;
            count = 0;
            redraw();
        },
        async shot(route, tick, atlas, hud) {
            stopFrames();
            phase = "still";
            notice.hidden = true;
            menu.hidden = true;
            const { game, device } = engine;
            if (!game.moon_replay(route, tick, atlas, hud) || !game.moon_render(width, height)) {
                throw new Error("Не удалось воспроизвести сцену.");
            }
            await device.queue.onSubmittedWorkDone();
            return engine.state();
        },
    };
}

async function setup() {
    resize();
    window.addEventListener("resize", resize);
    document.addEventListener("visibilitychange", () => {
        if (document.hidden) {
            stopFrames();
        } else {
            if (phase === "playing") {
                resumeAudio();
            }
            resize();
        }
    });
    soundButton.addEventListener("click", toggleSound);
    play.addEventListener("click", start);
    document.querySelector("#retry").addEventListener("click", () => location.reload());
    document.querySelector("#help").addEventListener("click", () => guide.showModal());
    document.querySelector("#close").addEventListener("click", () => guide.close());
    window.addEventListener("keydown", (event) => {
        if (guide.open || event.repeat || event.metaKey || event.ctrlKey || event.altKey) {
            return;
        }
        if ((phase === "title" || phase === "paused") && event.code === "KeyM") {
            event.preventDefault();
            toggleSound();
        } else if (phase === "paused" && event.code === "Escape") {
            event.preventDefault();
            start();
        } else if (phase === "title" && event.key === "Enter" && event.target === document.body) {
            event.preventDefault();
            start();
        }
    });
    engine = await loadEngine(width, height, updateLoading, fail, checking);
    try {
        sound = await loadSounds(engine.game, engine.assets, checking);
    } catch (error) {
        console.warn(error);
        showNotice("Аудиозаписи недоступны. Можно играть без звука.");
    }
    if (phase === "failed") {
        return;
    }
    soundButton.hidden = !sound;
    clearInput = connectControls(engine.game, canvas, () => phase === "playing", command, redraw);
    if (checking) {
        checkInterface();
    }
    phase = "title";
    menu.className = "ready";
    loading.hidden = true;
    choices.hidden = false;
    redraw();
}

setup().catch(fail);
