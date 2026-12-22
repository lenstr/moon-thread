import { Graphics } from "./quality.js";
import { prepareTouch, touchEnabled } from "./touch.js";
import { connectControls } from "./controls.js";
import { loadEngine } from "./engine.js";
import { connectMenus, showPause, showSound } from "./menus.js";

const canvas = document.querySelector("#ocean");
const menu = document.querySelector("#menu");
const loading = document.querySelector("#loading");
const progress = document.querySelector("#progress");
const stage = document.querySelector("#stage");
const choices = document.querySelector("#choices");
const percent = document.querySelector("#percent");
const notice = document.querySelector("#notice");
const tools = document.querySelector("#tools");
const checking = new URLSearchParams(location.search).has("verify");

const graphics = new Graphics(checking);

let engine;
let sound;
let phase = "loading";
let recovery;
let lastRestoredAt = -Infinity;
let frameRequest = 0;
let lastFrame = 0;
let capture = false;
let controls;
let messageTimer;
let width;
let height;

function resize() {
    controls?.viewport();
    if (canvas.classList.contains("benchmark")) {
        // CSS fits the fixed benchmark resolution to the new window.
        redraw(true);
        return;
    }
    measureCanvas();
    redraw(true);
}

function measureCanvas() {
    const viewWidth = Math.max(1, canvas.clientWidth);
    const viewHeight = Math.max(1, canvas.clientHeight);
    const scale = graphics.scale(viewWidth, viewHeight, touchEnabled());
    width = Math.max(1, Math.round(viewWidth * scale));
    height = Math.max(1, Math.round(viewHeight * scale));
}

function changeQuality(mode) {
    graphics.select(mode);
    measureCanvas();
    try {
        if (!engine.game.moon_quality(graphics.light, width, height)) {
            throw new Error("Не удалось переключить графику. Обновите страницу для повтора.");
        }
        if (!graphics.save()) {
            showNotice("Настройка действует до закрытия страницы");
        }
        redraw(true);
    } catch (error) {
        fail(error);
    }
}

function showNotice(message) {
    clearTimeout(messageTimer);
    notice.textContent = message;
    notice.hidden = false;
    messageTimer = setTimeout(() => {
        notice.hidden = true;
    }, 3000);
}

function deviceLost() {
    if (!controls || phase === "restoring") {
        fail(new Error("Связь с WebGPU прервалась при загрузке. Попробуйте ещё раз."));
        return;
    }
    // Never loop on a driver that repeatedly returns a lost device.
    recovery = phase === "title" ? "title" : "paused";
    if (performance.now() - lastRestoredAt < 30000) {
        fail(new Error("Браузер снова прервал работу WebGPU. Игра на паузе. " +
            "Попробуйте восстановить графику через несколько секунд."));
        return;
    }
    restoreGraphics();
}

async function restoreGraphics() {
    phase = "restoring";
    stopFrames();
    document.querySelector("dialog[open]")?.close();
    menu.hidden = false;
    menu.className = "restoring";
    tools.hidden = true;
    choices.hidden = true;
    notice.hidden = true;
    document.querySelector("#problem").hidden = true;
    document.querySelector("#message").textContent = "";
    loading.hidden = false;
    progress.value = 0;
    stage.textContent = "Восстанавливаем графику…";
    percent.textContent = "";
    if (document.hidden) {
        await new Promise(resolve => {
            document.addEventListener("visibilitychange", resolve, { once: true });
        });
    }

    try {
        await engine.restore(width, height, graphics.light);
        if (phase !== "restoring") {
            return;
        }
        // A slow scene download must not use up the recovery cooldown.
        lastRestoredAt = performance.now();
        loading.hidden = true;
        tools.hidden = false;
        choices.hidden = false;
        phase = recovery;
        recovery = undefined;
        if (phase === "title") {
            menu.className = "ready";
        } else {
            showPause(controls.readFlags());
            showNotice("Графика восстановлена. Погружение на паузе");
        }
        redraw(true);
    } catch (error) {
        fail(error);
    }
}

function retry() {
    if (recovery) {
        restoreGraphics();
    } else {
        location.reload();
    }
}

function fail(error) {
    if (phase === "failed") {
        return;
    }
    console.error(error);
    phase = "failed";
    stopFrames();
    document.querySelector("dialog[open]")?.close();
    menu.hidden = false;
    menu.className = "failed";
    tools.hidden = true;
    loading.hidden = true;
    choices.hidden = true;
    document.querySelector("#problem").hidden = false;
    document.querySelector("#retry").textContent = recovery
        ? "Восстановить графику" : "Попробовать снова";
    const message = error?.message ?? "";
    document.querySelector("#message").textContent = /[а-яё]/i.test(message)
        ? message
        : "Не удалось открыть океан. Проверьте загрузку ресурсов и поддержку WebGPU в браузере.";
}

function updateLoading(loaded, total) {
    const fraction = Math.min(1, loaded / total);
    progress.value = fraction;
    const mib = (loaded / 1048576).toFixed(1).replace(".", ",");
    const amount = loaded < 1048576 ? Math.round(loaded / 1024) + " КиБ" : mib + " МиБ";
    percent.textContent = amount + " · " + Math.floor(fraction * 100) + "%";
    if (phase === "restoring") {
        stage.textContent = "Восстанавливаем графику…";
    } else if (loaded === total) {
        stage.textContent = "Открываем океан…";
    } else {
        stage.textContent = fraction < .6 ? "Собираем риф…" : "Зажигаем звёзды…";
    }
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
    graphics.restart();
    sound?.pause();
    cancelAnimationFrame(frameRequest);
    frameRequest = 0;
    lastFrame = 0;
    count = 0;
    controls?.clear();
    document.querySelector("#touch").hidden = true;
}

function redraw(resized = false) {
    const visible = phase === "playing" || phase === "title" || (phase === "paused" && resized);
    if (engine && visible && !document.hidden && !frameRequest) {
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
        if (phase === "paused") {
            if (!game.moon_render(width, height)) {
                throw new Error("Не удалось перерисовать сцену на паузе.");
            }
            return;
        }
        if (phase !== "playing") {
            return;
        }
        const benchmark = canvas.classList.contains("benchmark");
        if (!benchmark && !graphics.due(time)) {
            redraw();
            return;
        }
        const elapsed = lastFrame ? time - lastFrame : 0;
        if (!benchmark && graphics.adapt(elapsed)) {
            measureCanvas();
        }
        cadence(elapsed);
        const events = game.moon_update(elapsed, period);
        if (events & 0xffff) {
            sound?.events(events & 0xffff);
        }
        sound?.story((events >>> 16) & 255, events >>> 24);
        if (!game.moon_render(width, height)) {
            throw new Error("Не удалось отрисовать океан. Обновите страницу.");
        }
        if (capture) {
            capture = false;
            savePicture();
        }
        const { Atlas: atlas, Lens: lens } = controls.update();
        if (canvas.classList.contains("atlas") !== atlas) {
            canvas.classList.toggle("atlas", atlas);
        }
        if (canvas.classList.contains("lens") !== lens) {
            canvas.classList.toggle("lens", lens);
        }
        lastFrame = atlas ? 0 : time;
        if (atlas) {
            graphics.restart();
        } else {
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
    showSound(sound.muted);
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
    notice.hidden = true;
    phase = "paused";
    showPause(controls.readFlags());
}

function command(action) {
    switch (action) {
        case "Pause":
            pause();
            break;
        case "Fullscreen": {
            if (!document.fullscreenEnabled) {
                showNotice("Полный экран недоступен");
                return;
            }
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
        recordings: () => sound.recordings(),
        memory: () => engine.game.memory.buffer.byteLength,
        get timestamps() {
            return engine.device?.features.has("timestamp-query") ?? false;
        },
        readyMs: performance.now(),
        replay(route, tick, pixelsX, pixelsY) {
            if (phase !== "playing" || !engine.game.moon_replay(route, tick, false, true)) {
                throw new Error("Сначала начните погружение.");
            }
            width = pixelsX;
            height = pixelsY;
            canvas.style.setProperty("--frame-aspect", String(width / height));
            canvas.classList.add("benchmark");
            controls.viewport();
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
    prepareTouch(resize);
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
    document.querySelector("#retry").addEventListener("click", retry);
    engine = await loadEngine(width, height, updateLoading, fail, deviceLost, checking, graphics.light);
    sound = engine.sound;
    if (!sound) {
        showNotice("Аудиозаписи недоступны. Можно играть без звука.");
    }
    if (phase === "failed") {
        return;
    }
    controls = connectControls(engine.game, canvas, () => phase === "playing", command, redraw);
    connectMenus({
        start, command, controls, graphics, changeQuality,
        hasSound: Boolean(sound), phase: () => phase,
    });
    if (checking) {
        checkInterface();
    }
    phase = "title";
    menu.className = "ready";
    loading.hidden = true;
    choices.hidden = false;
    window.dispatchEvent(new Event("moon-ready"));
    redraw();
}

setup().catch(fail);
