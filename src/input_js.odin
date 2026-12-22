package main

import "base:runtime"

// The names match the SDL scancodes used by the shared input handler.
// Send the enum names once so the JS host never relies on their ordinals.
Key :: enum {
	TAB, ESCAPE, UP, LEFT, DOWN, RIGHT, W, A, S, D, RETURN, E, X,
	SPACE, C, LSHIFT, RSHIFT, Q, T, V, R, F, H, M, F1, F2, F3, F4, P,
}

@(export)
moon_bindings :: proc "c" () -> cstring {
	context = runtime.default_context()
	bindings: struct {
		keys: [len(Key)]Key,
		actions: [len(Host_Action)]Host_Action,
	}
	for key in Key {
		bindings.keys[int(key)] = key
	}
	for action in Host_Action {
		bindings.actions[int(action)] = action
	}
	return browser_json(bindings)
}

@(export)
moon_key :: proc "c" (code: int, down, shift, alt: bool) -> int {
	context = runtime.default_context()
	if code < 0 || code >= len(web.keys) || web.keys[code] == down {
		return int(Host_Action.None)
	}
	web.keys[code] = down
	if !down {
		return int(Host_Action.None)
	}
	action := press_key(&web.session, Key(code), shift, alt)
	if Key(code) == .T {
		persist_discoveries()
	}
	if action == .Statistics {
		reset_metrics(&web.scratch.metrics, &web.renderer, web.scratch.metrics.period)
	}
	return int(action)
}

@(export)
moon_look :: proc "c" (dx, dy, zoom: f32) {
	if !web.game.map_open {
		web.input.look += [2]f32{-dx, dy} * .004
		web.input.zoom += zoom
	}
}

@(export)
moon_map_open :: proc "c" () -> bool {
	return web.game.map_open
}

@(export)
moon_click :: proc "c" (x, y, width, height: f32) -> int {
	context = runtime.default_context()
	handled, action := interface_click(&web.scratch.screen, &web.session, {x, y}, {width, height})
	if !handled {
		return -1
	}
	persist_discoveries()
	return int(action)
}

@(export)
moon_blur :: proc "c" () {
	web.keys = {}
	web.input = {}
	web.motion.valid = false
	web.lag_ticks = 0
	web.scratch.metrics.last_frame = 0
	web.scratch.metrics.step_ns = 0
}

@(export)
moon_update :: proc "c" (elapsed_ms, period_ms: f64) -> u32 {
	context = runtime.default_context()
	m := &web.scratch.metrics
	period := u64(period_ms * 1.0e6 + .5)
	// A browser can change its callback interval as the GPU load varies.
	// Keep the full graph, including the slow frames that changed the estimate.
	m.period = period
	smooth := period > 0 && period * TICK_HZ < 1_000_000_000
	advance_session(
		&web.session, raw_data(web.keys[:]), elapsed_ms * .001, smooth, web.was_on_map,
		m if web.options.stats else nil,
	)
	persist_discoveries()
	web.was_on_map = web.game.map_open
	events := web.game.events
	web.game.events = {}
	return u32(transmute(u16)events)
}

@(export)
moon_sounds :: proc "c" () -> cstring {
	context = runtime.default_context()
	bank: struct {
		clips: [len(Sound)]Sound_Settings,
		voices: int,
	}
	bank.voices = MAX_VOICES
	for id in Sound {
		clip := SOUNDS[id]
		clip.rate = f32(sample_step(id)) / SAMPLE_UNIT
		bank.clips[int(id)] = clip
	}
	return browser_json(bank)
}
