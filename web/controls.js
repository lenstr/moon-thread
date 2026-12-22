import { readString } from "./engine.js";
import { connectTouch, setViewport } from "./touch.js";

const keyNames = {
    Enter: "RETURN",
    NumpadEnter: "RETURN",
    ShiftLeft: "LSHIFT",
    ShiftRight: "RSHIFT",
    Digit1: "_1",
    Digit2: "_2",
    Digit3: "_3",
    Numpad1: "_1",
    Numpad2: "_2",
    Numpad3: "_3",
};

function keyName(code) {
    return keyNames[code] ?? code.replace(/^(Key|Arrow)/, "").toUpperCase();
}

export function connectControls(game, canvas, playing, command, redraw) {
    const { keys, actions, flags } = JSON.parse(readString(game, game.moon_bindings()));
    const codes = new Map(keys.map((name, index) => [name, index]));
    const mask = Object.fromEntries(flags.map((name, i) => [name, 1 << i]));
    const state = {};
    let previous = -1;
    const camera = [];
    const touch = connectTouch(game, press, playing);

    function readFlags() {
        const value = game.moon_flags();
        if (value !== previous) {
            for (const flag of flags) {
                state[flag] = Boolean(value & mask[flag]);
            }
            previous = value;
        }
        return state;
    }

    function press(name, shift = false, alt = false) {
        const action = game.moon_press(codes.get(name), shift, alt);
        command(actions[action]);
        redraw();
    }

    function releaseCamera() {
        for (const point of camera) {
            if (canvas.hasPointerCapture(point.id)) {
                canvas.releasePointerCapture(point.id);
            }
        }
        camera.length = 0;
    }

    function clear() {
        releaseCamera();
        touch.clear();
        game.moon_blur();
    }

    function viewport() {
        releaseCamera();
        touch.viewport();
        setViewport(game, canvas);
    }

    function update() {
        const flags = readFlags();
        if (flags.Lens && camera.length) {
            releaseCamera();
        }
        touch.update(flags);
        return flags;
    }

    function key(event) {
        const down = event.type === "keydown";
        if (event.defaultPrevented || !playing() || (down && (event.metaKey || event.ctrlKey))) {
            return;
        }
        const code = codes.get(keyName(event.code));
        if (code === undefined) {
            return;
        }
        event.preventDefault();
        if (event.repeat) {
            return;
        }
        const action = game.moon_key(code, down, event.shiftKey, event.altKey);
        if (down) {
            if (game.moon_map_open()) {
                releaseCamera();
            }
            command(actions[action]);
            redraw();
        }
    }

    window.addEventListener("keydown", key);
    window.addEventListener("keyup", key);
    window.addEventListener("blur", clear);

    function beginCamera(event) {
        if (!playing() || event.button !== 0 || camera.length >= 2) {
            return;
        }
        if (camera.length === 0) {
            const rect = canvas.getBoundingClientRect();
            const action = game.moon_click(
                event.clientX - rect.left, event.clientY - rect.top, rect.width, rect.height,
            );
            if (action >= 0) {
                command(actions[action]);
                redraw();
                return;
            }
        }
        canvas.setPointerCapture(event.pointerId);
        camera.push({ id: event.pointerId, x: event.clientX, y: event.clientY });
    }

    function separation() {
        return Math.hypot(camera[0].x - camera[1].x, camera[0].y - camera[1].y);
    }

    function moveCamera(event) {
        for (const point of camera) {
            if (point.id !== event.pointerId) {
                continue;
            }
            const previous = camera.length === 2 ? separation() : 0;
            const dx = event.clientX - point.x;
            const dy = event.clientY - point.y;
            point.x = event.clientX;
            point.y = event.clientY;
            if (camera.length === 2) {
                game.moon_look(0, 0, (separation() - previous) * .016);
            } else {
                const multiplier = event.pointerType === "touch" ? 1.65 : 1;
                game.moon_look(dx * multiplier, dy * multiplier, 0);
            }
            break;
        }
    }

    function endCamera(event) {
        const index = camera.findIndex(point => point.id === event.pointerId);
        if (index >= 0) {
            camera.splice(index, 1);
        }
    }

    canvas.addEventListener("pointerdown", beginCamera);
    canvas.addEventListener("pointermove", moveCamera);
    canvas.addEventListener("contextmenu", event => event.preventDefault());
    for (const name of ["pointerup", "pointercancel", "lostpointercapture"]) {
        canvas.addEventListener(name, endCamera);
    }
    canvas.addEventListener("wheel", (event) => {
        if (!playing() || event.ctrlKey || event.metaKey) {
            return;
        }
        event.preventDefault();
        const scale = event.deltaMode === WheelEvent.DOM_DELTA_PIXEL ? .01 : .28;
        game.moon_look(0, 0, -event.deltaY * scale);
    }, { passive: false });
    viewport();
    return { clear, press, readFlags, update, viewport };
}
