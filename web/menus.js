const menu = document.querySelector("#menu");
const play = document.querySelector("#play");
const tools = document.querySelector("#tools");
const sound = document.querySelector("#sound");
const fullscreen = document.querySelector("#fullscreen");
const hints = document.querySelector("#hints");
const home = document.querySelector("#home");
const routes = document.querySelector("#routes");
const guide = document.querySelector("#guide");
const quality = document.querySelector("#quality");

function icon(button, glyph) {
    button.querySelector("use").setAttribute("href", "#mt-" + glyph);
}

function setting(button, glyph, label, key) {
    icon(button, glyph);
    button.setAttribute("aria-label", label);
    button.title = label + " (" + key + ")";
}

export function showSound(muted) {
    const label = muted ? "Включить звук" : "Выключить звук";
    setting(sound, muted ? "muted" : "volume", label, "M");
}

function showDisplay() {
    const full = Boolean(document.fullscreenElement);
    const label = full ? "Выйти из полноэкранного режима" : "Во весь экран";
    setting(fullscreen, full ? "window" : "full", label, "F");
}

function showHints({ Hud }) {
    const label = Hud ? "Скрыть подсказки" : "Показать подсказки";
    setting(hints, Hud ? "eye" : "eye-off", label, "H");
}

export function showPause(flags) {
    menu.className = "paused";
    menu.hidden = false;
    play.querySelector("span").textContent = "Продолжить";
    home.querySelector("span").textContent = flags.Replay ? "К своей игре" : "К раковине";
    icon(home, flags.Replay ? "back" : "home");
    showHints(flags);
    play.focus({ preventScroll: true });
}

function moveFocus(root, backwards) {
    const buttons = [...root.querySelectorAll("button:not(:disabled)")].filter(
        button => button.getClientRects().length > 0,
    );
    const index = buttons.indexOf(document.activeElement);
    const next = index + (backwards ? -1 : 1);
    buttons[(next + buttons.length) % buttons.length]?.focus();
}

function connectGraphics(graphics, changeQuality) {
    const opener = document.querySelector("#graphics");
    const presets = quality.querySelectorAll("[data-quality]");
    document.querySelector("#auto-description").textContent = graphics.phone
        ? "Игра подстраивает разрешение для плавного движения"
        : "Полное качество с частотой экрана";

    function markSelection() {
        for (const choice of presets) {
            const active = graphics.mode === choice.dataset.quality;
            choice.setAttribute("aria-pressed", String(active));
            if (active) {
                opener.title = "Графика · " + choice.querySelector("span").firstChild.textContent;
            }
        }
    }

    markSelection();
    opener.addEventListener("click", () => {
        quality.showModal();
        quality.querySelector('[aria-pressed="true"]').focus();
    });
    for (const choice of presets) {
        choice.addEventListener("click", () => {
            quality.close();
            if (choice.dataset.quality !== graphics.mode) {
                changeQuality(choice.dataset.quality);
                markSelection();
            }
        });
    }
}

export function connectMenus({ start, command, controls, hasSound, phase, graphics, changeQuality }) {
    connectGraphics(graphics, changeQuality);
    tools.hidden = false;
    sound.hidden = !hasSound;
    fullscreen.hidden = !document.fullscreenEnabled;
    document.addEventListener("fullscreenchange", showDisplay);
    showDisplay();

    function playRoute(name) {
        routes.close();
        const previous = controls.readFlags().Replay;
        start();
        if (previous) {
            controls.press("P");
        }
        controls.press("P", name === "trench", name === "wander");
    }

    function resumeWith(key) {
        start();
        controls.press(key);
    }

    function toggleHints() {
        controls.press("H");
        showHints(controls.readFlags());
    }

    play.addEventListener("click", start);
    document.querySelector("#resume").addEventListener("click", start);
    document.querySelector("#atlas").addEventListener("click", () => resumeWith("TAB"));
    document.querySelector("#capture").addEventListener("click", () => resumeWith("F2"));
    document.querySelector("#help").addEventListener("click", () => guide.showModal());
    document.querySelector("#tours").addEventListener("click", () => routes.showModal());
    hints.addEventListener("click", toggleHints);
    sound.addEventListener("click", () => command("Mute"));
    fullscreen.addEventListener("click", () => command("Fullscreen"));
    home.addEventListener("click", () => resumeWith(controls.readFlags().Replay ? "P" : "R"));
    for (const button of routes.querySelectorAll("[data-route]")) {
        button.addEventListener("click", () => playRoute(button.dataset.route));
    }
    for (const close of document.querySelectorAll("[data-close]")) {
        close.addEventListener("click", () => close.closest("dialog").close());
    }

    window.addEventListener("keydown", (event) => {
        if (menu.hidden || event.repeat || event.metaKey || event.ctrlKey || event.defaultPrevented) {
            return;
        }
        const { code, shiftKey, altKey } = event;
        // A modal handles Escape and Tab itself. Physical keys still work
        // with a Russian input source selected.
        const modal = document.querySelector("dialog[open]");
        if (modal === guide || modal === quality) {
            return;
        }
        if (code === "KeyP" && (routes.open || phase() === "title")) {
            playRoute(shiftKey ? "trench" : altKey ? "wander" : "lagoon");
        } else if (altKey) {
            return;
        } else if (["ArrowDown", "ArrowRight", "KeyD", "KeyS"].includes(code)) {
            moveFocus(modal ?? menu, false);
        } else if (["ArrowUp", "ArrowLeft", "KeyA", "KeyW"].includes(code)) {
            moveFocus(modal ?? menu, true);
        } else if (code === "KeyM") {
            command("Mute");
        } else if (code === "KeyF") {
            command("Fullscreen");
        } else if (code === "KeyE") {
            (document.activeElement?.closest("button") ?? play).click();
        } else if (modal) {
            return;
        } else if (code === "KeyH" && phase() === "paused") {
            toggleHints();
        } else if (code === "Escape" && phase() === "paused") {
            start();
        } else if (event.target === document.body && (event.key === "Enter" || code === "Space")) {
            start();
        } else {
            return;
        }
        event.preventDefault();
    });
}
