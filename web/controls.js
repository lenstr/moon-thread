import { readString } from "./engine.js";

const keyNames = {
    Enter: "RETURN",
    NumpadEnter: "RETURN",
    ShiftLeft: "LSHIFT",
    ShiftRight: "RSHIFT",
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
    let pointer = null;
    let lastX = 0;
    let lastY = 0;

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

    function clear() {
        pointer = null;
        game.moon_blur();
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
                pointer = null;
            }
            command(actions[action]);
            redraw();
        }
    }

    window.addEventListener("keydown", key);
    window.addEventListener("keyup", key);
    window.addEventListener("blur", clear);

    canvas.addEventListener("pointerdown", (event) => {
        if (!playing() || event.button !== 0 || !event.isPrimary) {
            return;
        }
        const rect = canvas.getBoundingClientRect();
        const action = game.moon_click(
            event.clientX - rect.left, event.clientY - rect.top, rect.width, rect.height,
        );
        if (action >= 0) {
            command(actions[action]);
            redraw();
            return;
        }
        pointer = event.pointerId;
        canvas.setPointerCapture(pointer);
        lastX = event.clientX;
        lastY = event.clientY;
    });
    canvas.addEventListener("pointermove", (event) => {
        if (pointer === event.pointerId) {
            game.moon_look(event.clientX - lastX, event.clientY - lastY, 0);
            lastX = event.clientX;
            lastY = event.clientY;
        }
    });
    canvas.addEventListener("lostpointercapture", (event) => {
        if (pointer === event.pointerId) {
            pointer = null;
        }
    });
    canvas.addEventListener("wheel", (event) => {
        if (!playing() || event.ctrlKey || event.metaKey) {
            return;
        }
        event.preventDefault();
        const scale = event.deltaMode === WheelEvent.DOM_DELTA_PIXEL ? .01 : .28;
        game.moon_look(0, 0, -event.deltaY * scale);
    }, { passive: false });
    return { clear, press, readFlags };
}
