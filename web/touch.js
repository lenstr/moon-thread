const pad = document.querySelector("#touch");
const stick = document.querySelector("#stick");
const knob = stick.querySelector(".stick-knob");
const rise = document.querySelector("#rise");
const dive = document.querySelector("#dive");
const lens = document.querySelector("#lens");
const ride = document.querySelector("#ride");
const yarn = document.querySelector("#yarn");
const leaveTour = document.querySelector("#leave-tour");
const pause = document.querySelector("#pause-touch");
const touch = matchMedia("(any-pointer: coarse)");

export function touchEnabled() {
    return touch.matches || (navigator.maxTouchPoints > 0 && matchMedia("(hover: none)").matches);
}

function showGuide(mode) {
    document.querySelector("#touch-guide").hidden = mode !== "touch";
    document.querySelector("#keyboard-guide").hidden = mode !== "keyboard";
    for (const button of document.querySelectorAll("[data-guide]")) {
        button.setAttribute("aria-pressed", String(button.dataset.guide === mode));
    }
}

export function prepareTouch(resize) {
    function configure() {
        const mobile = touchEnabled();
        document.documentElement.classList.toggle("touch", mobile);
        document.querySelector(".route-tip").textContent = mobile
            ? "Сдвиньте круг управления или нажмите «К своей игре»."
            : "Плывите сами или нажмите P, чтобы вернуться к игре.";
        document.querySelector("#ocean").setAttribute("aria-label", mobile
            ? "Лунная нить. Круг слева управляет плаванием. Коснитесь компаса для атласа."
            : "Лунная нить. Плывите стрелками или WASD. Tab открывает атлас, Esc ставит игру на паузу.");
        showGuide(mobile ? "touch" : "keyboard");
        resize();
    }

    for (const button of document.querySelectorAll("[data-guide]")) {
        button.addEventListener("click", () => showGuide(button.dataset.guide));
    }
    touch.addEventListener("change", configure);
    configure();
}

export function setViewport(game, canvas) {
    if (!touchEnabled() || canvas.classList.contains("benchmark")) {
        game.moon_viewport(0, 0, 0, 0, 0, 0, false);
        return;
    }
    const style = getComputedStyle(pad);
    game.moon_viewport(
        canvas.clientWidth, canvas.clientHeight,
        parseFloat(style.paddingTop), parseFloat(style.paddingRight),
        parseFloat(style.paddingBottom), parseFloat(style.paddingLeft), true,
    );
}

// Each hand owns its pointer. A second finger can change depth or cast a
// spell without taking over the stick, even when it leaves its button.
export function connectTouch(game, press, playing) {
    const active = new Map();
    const held = new Set();
    let x = 0;
    let z = 0;
    let fast = false;
    let cx = 0;
    let cy = 0;
    let radius = 0;
    let mobile = touchEnabled();

    function send() {
        const lift = Number(held.has(rise)) - Number(held.has(dive));
        game.moon_touch(x, z, lift, fast);
    }

    function moveStick(event) {
        const dx = (event.clientX - cx) / radius;
        const dz = (event.clientY - cy) / radius;
        const distance = Math.hypot(dx, dz);
        const strength = Math.max(0, Math.min(1, (distance - .12) / .77));
        const scale = strength / Math.max(distance, .001);
        x = dx * scale;
        z = dz * scale;
        fast = distance > .89;
        stick.classList.toggle("fast", fast);
        knob.style.transform = "translate(" + x * radius + "px, " + z * radius + "px)";
        send();
    }

    function down(event) {
        const control = event.target.closest("button, #stick");
        if (!control || !playing() || event.button !== 0 || held.has(control)) {
            return;
        }
        event.preventDefault();
        control.setPointerCapture(event.pointerId);
        active.set(event.pointerId, control);
        held.add(control);
        control.classList.add("down");
        if (control === stick) {
            const box = stick.getBoundingClientRect();
            cx = box.x + box.width / 2;
            cy = box.y + box.height / 2;
            radius = box.width * .35;
            moveStick(event);
        } else if (control === rise || control === dive) {
            send();
        } else {
            press(control.dataset.key);
        }
    }

    function release(pointer) {
        const control = active.get(pointer);
        if (!control) {
            return;
        }
        held.delete(control);
        active.delete(pointer);
        control.classList.remove("down");
        if (control.hasPointerCapture(pointer)) {
            control.releasePointerCapture(pointer);
        }
        if (control === stick) {
            x = z = 0;
            fast = false;
            stick.classList.remove("fast");
            knob.style.transform = "";
        }
        send();
    }

    function clear() {
        for (const pointer of active.keys()) {
            release(pointer);
        }
    }

    pad.addEventListener("pointerdown", down);
    pad.addEventListener("pointermove", (event) => {
        if (active.get(event.pointerId) === stick) {
            moveStick(event);
        }
    });
    for (const name of ["pointerup", "pointercancel", "lostpointercapture"]) {
        pad.addEventListener(name, event => release(event.pointerId));
    }
    pad.addEventListener("contextmenu", event => event.preventDefault());
    pad.addEventListener("click", (event) => {
        // Keyboard and assistive activation have no preceding pointer press.
        const button = event.target.closest("button[data-key]");
        if (event.detail === 0 && button && playing()) {
            press(button.dataset.key);
        }
    });

    function visible(element, value) {
        if (element.hidden === value) {
            element.hidden = !value;
        }
    }

    function update(flags) {
        if (!mobile || !playing() || flags.Atlas || flags.Lens || flags.Resting) {
            if (!pad.hidden) {
                clear();
                pad.hidden = true;
            }
            return;
        }
        visible(pad, true);
        visible(pause, !flags.Hud);
        visible(leaveTour, flags.Replay);
        visible(lens, !flags.Replay);
        visible(ride, !flags.Replay);
        visible(yarn, flags.Yarn && !flags.Replay);
        if (ride.getAttribute("aria-pressed") !== String(flags.Riding)) {
            ride.setAttribute("aria-pressed", String(flags.Riding));
            ride.setAttribute("aria-label", flags.Riding ? "Сойти с манты" : "Позвать ската-манту");
        }
    }

    function viewport() {
        mobile = touchEnabled();
        clear();
    }

    return { clear, update, viewport };
}
