package main

import "base:runtime"
import la "core:math/linalg"

// The names match the SDL scancodes used by the shared input handler.
// Send the enum names once so the JS host never relies on their ordinals.
Key :: enum {
	TAB, ESCAPE, UP, LEFT, DOWN, RIGHT, W, A, S, D, RETURN, E, X,
	SPACE, C, LSHIFT, RSHIFT, Q, T, V, R, F, H, M, F1, F2, F3, F4, P, L, _1, _2, _3, B,
}

// Publish the order once. Only the bit mask crosses the Wasm boundary
// on subsequent frames, including when a new ability becomes available.
Interface_Flag :: enum {
	Atlas, Hud, Replay, Ride, Riding, Yarn, Lens,
}

@(export)
moon_flags :: proc "c" () -> u32 {
	context = runtime.default_context()
	g := &web.game
	flags: bit_set[Interface_Flag; u32]
	if g.map_open {
		flags += {.Atlas}
	}
	if g.lens.phase != .Closed {
		flags += {.Lens}
	}
	if web.options.hud && web.options.debug == 0 {
		flags += {.Hud}
	}
	if web.options.replay {
		flags += {.Replay}
	}
	if g.manta_bond || la.length(g.player - chart.manta) < 8.5 {
		flags += {.Ride}
	}
	if g.riding {
		flags += {.Riding}
	}
	if tally(g.dyes[:]) > 0 {
		flags += {.Yarn}
	}
	return transmute(u32)flags
}

@(export)
moon_bindings :: proc "c" () -> cstring {
	context = runtime.default_context()
	bindings: struct {
		keys: [len(Key)]Key,
		actions: [len(Host_Action)]Host_Action,
		flags: [len(Interface_Flag)]Interface_Flag,
	}
	for key in Key {
		bindings.keys[int(key)] = key
	}
	for action in Host_Action {
		bindings.actions[int(action)] = action
	}
	for flag in Interface_Flag {
		bindings.flags[int(flag)] = flag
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
	return moon_press(code, shift, alt)
}

@(export)
moon_press :: proc "c" (code: int, shift, alt: bool) -> int {
	context = runtime.default_context()
	if code < 0 || code >= len(Key) {
		return int(Host_Action.None)
	}
	action := press_key(&web.session, Key(code), shift, alt)
	if Key(code) == .T || Key(code) == .B {
		persist_discoveries()
	}
	if action == .Statistics {
		reset_metrics(&web.scratch.metrics, &web.renderer, web.scratch.metrics.period)
	}
	return int(action)
}

@(export)
moon_touch :: proc "c" (x, z, lift: f32, fast: bool) {
	if !web.game.map_open && web.game.lens.phase == .Closed {
		web.touch = {move = {x, lift, z}, fast = fast}
	}
}

@(export)
moon_viewport :: proc "c" (width, height, top, right, bottom, left: f32, touch: bool) {
	web.options.viewport = {
		touch = touch,
		width = width,
		height = height,
		insets = {top, right, bottom, left},
	}
}

@(export)
moon_look :: proc "c" (dx, dy, zoom: f32) {
	if !web.game.map_open && web.game.lens.phase == .Closed {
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
	web.touch = {}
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
		m if web.options.stats else nil, web.renderer.width, web.renderer.height,
	)
	persist_discoveries()
	web.was_on_map = web.game.map_open
	events := web.game.events
	web.game.events = {}
	// Low word for the original cues, then one byte each for the
	// animal and the press that requested it. Zero means stop.
	result := u32(transmute(u16)events)
	if id := speaker(&web.game); id != 0 {
		result |= u32(id) << 16 | u32(web.game.story_number) << 24
	}
	return result
}

@(export)
moon_voice_result :: proc "c" (id: int, available: bool) {
	context = runtime.default_context()
	g := &web.game
	if id > 0 && id == speaker(g) {
		g.story.unavailable = !available
		if available {
			// Leave time for the last syllable after a slow first download.
			g.story.end = g.tick + STORY_TICKS
		}
	}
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
